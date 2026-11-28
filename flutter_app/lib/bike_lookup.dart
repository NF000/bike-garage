import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lookup_config.dart';
import 'web_search.dart';

/// 表单里类别下拉框的固定取值，模型返回值必须收敛到这个白名单，
/// 否则 DropdownButtonFormField 的 initialValue 会断言失败。
const List<String> kLookupCategories = [
  '公路车',
  '山地车',
  '电动助力',
  '智能骑行',
  'gravel 碎石车',
  '童车',
  '其他',
];

class BikeLookupException implements Exception {
  final String message;
  const BikeLookupException(this.message);

  @override
  String toString() => message;
}

/// 一条参数的信任度：来自哪条检索来源、模型自评的可信等级。
/// 旧模型只返回字符串时，source=0、confidence='' 表示无出处。
class SpecFact {
  final String value;
  final int source;
  final String confidence;

  const SpecFact(this.value, this.source, this.confidence);

  bool get isLowConfidence =>
      confidence == 'low' || confidence == '低';

  /// 是否低可信。降级模式（无检索资料）下所有字段 source 都是 0，
  /// 不能因此全判低可信，否则「采用」后一条都填不进去。
  bool isLowFor(bool usedSearch) =>
      isLowConfidence || (usedSearch && source == 0);
}

/// 大模型返回的一条车型建议。所有字段都做容错，任何脏数据都不能让表单崩掉。
class BikeSuggestion {
  final String brand;
  final String model;
  final String category;
  final int year;
  final int price;
  final String description;
  final Map<String, String> specs;

  /// 每条参数的来源编号与置信度（键与 specs 一致）
  final Map<String, SpecFact> facts;

  /// 本次查询用到的检索来源（供 UI 展示可点击链接）
  final List<WebSource> sources;

  /// 是否走了联网检索。false 表示降级为模型凭记忆回答，UI 要提示重点核对。
  final bool usedSearch;

  /// 检索失败的原因（降级时展示给用户，便于修 key 或额度）
  final String searchError;

  /// 参数整体可信等级：high / medium / low（或中文）
  final String confidence;

  const BikeSuggestion({
    required this.brand,
    required this.model,
    required this.category,
    required this.year,
    required this.price,
    required this.description,
    required this.specs,
    this.facts = const <String, SpecFact>{},
    this.sources = const <WebSource>[],
    this.usedSearch = false,
    this.searchError = '',
    this.confidence = '',
  });

  static String _s(dynamic v) => v == null ? '' : '$v'.trim();

  /// 价格可能被写成 "¥3,999" / "3999 元"，只保留数字。
  static int _i(dynamic v) =>
      int.tryParse('$v'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  factory BikeSuggestion.fromJson(
    Map<String, dynamic> j, {
    List<WebSource> searchSources = const <WebSource>[],
    bool usedSearch = false,
    String searchError = '',
  }) {
    var category = _s(j['category']);
    if (!kLookupCategories.contains(category)) {
      final lower = category.toLowerCase();
      if (category.contains('山地') || lower.contains('mountain')) {
        category = '山地车';
      } else if (category.contains('公路') || lower.contains('road')) {
        category = '公路车';
      } else if (category.contains('电') || lower.contains('ebike')) {
        category = '电动助力';
      } else if (category.contains('碎石') || lower.contains('gravel')) {
        category = 'gravel 碎石车';
      } else if (category.contains('童') || lower.contains('kid')) {
        category = '童车';
      } else {
        category = '其他';
      }
    }

    final now = DateTime.now().year;
    var year = _i(j['year']);
    if (year < 1980 || year > now + 1) year = now;

    final specs = <String, String>{};
    final facts = <String, SpecFact>{};

    /// 模型可能返回「字符串」或「带来源的 object」两种形状，都兼容。
    void putSpec(String key, dynamic rawValue, {int? source, String? confidence}) {
      if (key.isEmpty || specs.length >= 10) return;
      var value = _s(rawValue);
      var src = source ?? 0;
      var conf = confidence ?? '';
      if (rawValue is Map) {
        value = _s(rawValue['value'] ?? rawValue['text']);
        src = _i(rawValue['source'] ?? rawValue['src']);
        conf = _s(rawValue['confidence'] ?? rawValue['conf']);
      }
      if (value.isEmpty || value == 'null' || value == '未知') return;
      specs[key] = value;
      facts[key] = SpecFact(value, src, conf);
    }

    final raw = j['specs'];
    if (raw is Map) {
      for (final e in raw.entries) {
        putSpec(_s(e.key), e.value);
      }
    } else if (raw is List) {
      // 兼容模型返回 [{"name":"车架","value":"碳纤维"}] 这种形状
      for (final item in raw) {
        if (item is Map) {
          putSpec(
            _s(item['name'] ?? item['key']),
            item['value'] ?? item['val'],
            source: _i(item['source']),
            confidence: _s(item['confidence']),
          );
        }
      }
    }

    final sources = <WebSource>[];
    final rawSources = j['sources'];
    if (rawSources is List) {
      var id = 1;
      for (final item in rawSources) {
        if (item is! Map) continue;
        final title = _s(item['title']);
        final url = _s(item['url']);
        if (url.isEmpty) continue;
        sources.add(WebSource(
          id: id,
          title: title.isEmpty ? url : title,
          url: url,
          content: '',
          score: 0,
        ));
        id++;
      }
    }

    return BikeSuggestion(
      brand: _s(j['brand']),
      model: _s(j['model']),
      category: category,
      year: year,
      price: _i(j['price']),
      description: _s(j['description']),
      specs: specs,
      facts: facts,
      // 检索到的真实来源为准，不信任模型编造的 URL
      sources: searchSources.isNotEmpty ? searchSources : sources,
      usedSearch: usedSearch,
      searchError: searchError,
      confidence: _s(j['confidence']),
    );
  }

  bool get isEmpty =>
      specs.isEmpty && description.isEmpty && price == 0 && brand.isEmpty;
}

/// 调用任意 OpenAI 兼容的 /chat/completions，把车型参数取成结构化 JSON。
/// 只用 dart:io 的 HttpClient，不引入额外依赖；只在用户主动点「联网查参数」时才联网。
class BikeLookupService {
  /// 有检索资料时的提示词：角色从「凭记忆回答」变成「带着资料做抽取」。
  static const String _systemPrompt = '''
你是自行车规格资料抽取助手。用户会给你一段从公开网页检索来的资料，以及要查询的品牌和型号。
你的任务是从资料中提取该车型的规格参数，严格只输出一个 JSON 对象，不要 markdown 代码块、不要任何解释文字。

输出格式：
{"brand":"品牌","model":"型号","category":"类别","year":2024,"price":3999,
 "description":"不超过 80 字的简介",
 "specs":{"车架":{"value":"6069铝合金","source":1,"confidence":"high"},
          "变速系统":{"value":"IPK ANSWER 13 单盘13速","source":2,"confidence":"medium"}},
 "confidence":"high"}

规则（必须严格遵守）：
1. **只能使用资料里明确写到的内容**。资料没写的字段一律省略或留空字符串，禁止用你自己的知识补全，禁止推测。
2. specs 每项是一个对象：value 是参数原文（可精简但不得改数值）；source 是资料里的 [编号] 整数；confidence 只能是 high / medium / low（资料直接写明=high；可推断=medium；含糊或多来源冲突=low）。
3. category 只能是：公路车 / 山地车 / 电动助力 / 智能骑行 / gravel 碎石车 / 童车 / 其他。
4. price 用人民币整数（资料没写价格就填 0）；year 用四位数字（没写就填 0）；confidence 是本条建议的整体可信等级。
5. specs 最多 8 项，只填资料里有明确依据的。
6. **警惕混代资料和竞品**：资料里可能混入同一系列的其它版本（例如查 VOOK ONE 却出现 VOOK ONE 2.0，重量和价格都不同），也可能混入别的品牌。只提取与用户查询的品牌+型号**完全一致**的车型参数；型号不一致的资料一律忽略，绝不能用它们补全或交叉验证。
7. 资料与该车型明显不符（例如查公路车却全是电动车参数）时，返回空对象：{"brand":"","model":"","category":"其他","year":0,"price":0,"description":"","specs":{},"confidence":"low"}。
''';

  /// 没有检索资料时的降级提示词：保留旧行为，但要求模型自评可信度，
  /// UI 会把所有字段标为「未联网核对」。
  static const String _fallbackSystemPrompt = '''
你是自行车规格资料助手。用户给出品牌和型号，请依据你所知的信息返回该车的规格参数。
严格只输出一个 JSON 对象，不要 markdown 代码块、不要任何解释文字。
字段固定为：
{"brand":"品牌","model":"型号","category":"类别","year":2024,"price":3999,
 "description":"不超过 80 字的简介",
 "specs":{"车架":"","前叉":"","变速系统":"","刹车":"","轮组":"","轮胎":"","重量":""},
 "confidence":"medium"}
规则：
1. category 只能是：公路车 / 山地车 / 电动助力 / 智能骑行 / gravel 碎石车 / 童车 / 其他。
2. price 用人民币整数；year 用四位数字；confidence 只能 high / medium / low。
3. 不确定的字段一律用空字符串或 0，禁止编造具体数值；specs 最多 8 项，只填有把握的。
4. 如果完全不认识这款车，返回 {"brand":"","model":"","category":"其他","year":0,"price":0,"description":"","specs":{},"confidence":"low"}。
''';

  /// 品牌/型号的最大长度，超长直接拒绝，避免超长输入浪费 token 并构成提示注入面
  static const int _maxBrandLen = 40;
  static const int _maxModelLen = 60;

  /// 清洗用户输入：去控制字符 + 限制长度，防止提示注入与超长请求
  static String _sanitizeInput(String raw, int maxLen) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'[　]'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    if (cleaned.length > maxLen) return cleaned.substring(0, maxLen);
    return cleaned;
  }

  static Future<BikeSuggestion> fetch({
    required LookupConfig config,
    required String brand,
    required String model,
  }) async {
    final safeBrand = _sanitizeInput(brand, _maxBrandLen);
    final safeModel = _sanitizeInput(model, _maxModelLen);
    if (safeBrand.isEmpty || safeModel.isEmpty) {
      throw const BikeLookupException('品牌和型号不能为空');
    }
    // 第一步：联网检索公开网页资料。失败不阻断查询，降级为模型凭记忆回答，
    // 但把失败原因带进结果，UI 会明确提示「未经联网核对」。
    List<WebSource> sources = const <WebSource>[];
    String searchError = '';
    if (config.isSearchReady) {
      try {
        sources = await fetchSources(
          apiKey: config.searchApiKey,
          brand: safeBrand,
          model: safeModel,
        );
        if (sources.isEmpty) {
          searchError = '联网搜索没有找到相关网页资料';
        }
      } on WebSearchException catch (e) {
        searchError = e.message;
      } catch (e) {
        searchError = '联网搜索失败：$e';
      }
    } else {
      searchError = '未配置联网搜索密钥';
    }

    final usedSearch = sources.isNotEmpty;
    final userPrompt = usedSearch
        ? buildSourcesPrompt(sources, brand: safeBrand, model: safeModel)
        : '请查询这款自行车的规格参数。品牌：$safeBrand；型号：$safeModel';

    final data = await _post(config, [
      {
        'role': 'system',
        'content': usedSearch ? _systemPrompt : _fallbackSystemPrompt,
      },
      {'role': 'user', 'content': userPrompt},
    ]);

    final content = _messageContent(data);
    final suggestion = BikeSuggestion.fromJson(
      _extractJson(content),
      searchSources: sources,
      usedSearch: usedSearch,
      searchError: searchError,
    );
    if (suggestion.isEmpty) {
      throw BikeLookupException(
        usedSearch
            ? '资料里没有这款车的可用参数，换个型号或换个说法再试'
            : '模型没有给出可用参数，可能不认识这款车型；配好联网搜索密钥后重试准确率更高',
      );
    }
    return suggestion;
  }

  /// 设置页的「测试连接」：只验证地址、密钥、模型名能否正常返回。
  static Future<String> testConnection(LookupConfig config) async {
    final data = await _post(
      config,
      [
        {'role': 'user', 'content': '只回复两个字：正常'},
      ],
      maxTokens: 16,
    );
    final content = _messageContent(data).trim();
    return content.isEmpty ? '连接正常' : '连接正常（模型回复：$content）';
  }

  static String _messageContent(Map<String, dynamic> data) {
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const BikeLookupException('服务响应里没有 choices，检查端点是否兼容 OpenAI 格式');
    }
    final first = choices.first;
    String? content;
    String? reasoning;
    Map<String, dynamic>? message;
    if (first is Map) {
      final m = first['message'];
      if (m is Map) {
        message = Map<String, dynamic>.from(m);
        final value = message['content'];
        if (value is String) content = value;
        final r = message['reasoning_content'];
        if (r is String) reasoning = r;
      }
    }
    if (content == null || content.trim().isEmpty) {
      // 有些思考型模型/兼容中转把最终答案塞在 reasoning_content 里，
      // content 留空。兜底取它，总比直接判失败强。
      if (reasoning != null && reasoning.trim().isNotEmpty) {
        return reasoning;
      }
      final finish = first is Map ? first['finish_reason'] : null;
      if ('$finish' == 'length') {
        throw const BikeLookupException('模型思考耗尽了 max_tokens，没给出答案；请稍后重试或换个模型');
      }
      throw const BikeLookupException('模型没有返回内容（可试试关闭思考模式或换个模型）');
    }
    return content;
  }

  static Map<String, dynamic> _extractJson(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      s = s.replaceFirst(RegExp(r'\s*```\s*$'), '');
    }
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const BikeLookupException('模型返回的不是 JSON，换个模型或重试一次');
    }
    try {
      final decoded = jsonDecode(s.substring(start, end + 1));
      if (decoded is! Map) throw const FormatException('not a map');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const BikeLookupException('模型返回的 JSON 无法解析，重试一次');
    }
  }

  /// 构造 /chat/completions 请求体。纯函数、可单测。
  ///
  /// DeepSeek V4（deepseek-flash / deepseek-v4-pro）默认开启 thinking 模式，
  /// 思考内容走 reasoning_content，最终答案才在 content；且 thinking 模式下
  /// temperature 静默失效、max_tokens 会被思考大量消耗。本 App 只做「车型参数
  /// 结构化提取」，不需要长思考，故对 DeepSeek 显式关闭 thinking，让 max_tokens
  /// 真正作用在答案上。其它 OpenAI 兼容服务不该收到这个私有字段。
  static Map<String, dynamic> buildChatRequestBody(
    LookupConfig config,
    List<Map<String, String>> messages, {
    required Uri uri,
    int maxTokens = 900,
  }) {
    final body = <String, dynamic>{
      'model': config.model.trim(),
      'messages': messages,
      'stream': false,
      'temperature': 0.1,
      'max_tokens': maxTokens,
    };
    final host = uri.host.toLowerCase();
    final model = config.model.trim().toLowerCase();
    final isDeepSeek =
        host.contains('deepseek') || model.startsWith('deepseek');
    if (isDeepSeek) {
      body['thinking'] = {'type': 'disabled'};
    }
    return body;
  }

  static Future<Map<String, dynamic>> _post(
    LookupConfig config,
    List<Map<String, String>> messages, {
    int maxTokens = 900,
  }) async {
    if (!config.isReady) {
      throw const BikeLookupException('尚未配置大模型服务，请先到「我的 → 联网查询设置」填写');
    }
    final base = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse('$base/chat/completions');
    // 只允许 https：http 会让 Authorization 头以明文传输，可被中间人截获密钥
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      throw const BikeLookupException('服务地址必须以 https:// 开头，明文 http 不安全，无法使用');
    }

    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final req = await client.postUrl(uri);
      req.headers.set(
          HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.headers.set(
          HttpHeaders.authorizationHeader, 'Bearer ${config.apiKey.trim()}');
      req.add(utf8.encode(jsonEncode(buildChatRequestBody(
        config,
        messages,
        uri: uri,
        maxTokens: maxTokens,
      ))));

      final resp = await req.close().timeout(const Duration(seconds: 45));
      // 拦截重定向：POST 下 dart:io 不会自动跟随 3xx，但若服务端直接返回
      // 3xx（含 Location 头），继续处理会把 Authorization 头暴露给重定向目标。
      // 显式拒绝所有 3xx，防止密钥经重定向外泄。
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        await resp.drain();
        throw const BikeLookupException('服务地址返回了重定向，已阻止以保护密钥安全，请检查端点配置');
      }
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) {
        throw BikeLookupException(_httpError(resp.statusCode, body));
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const BikeLookupException('服务响应格式异常');
      }
      return Map<String, dynamic>.from(decoded);
    } on BikeLookupException {
      rethrow;
    } on SocketException catch (e) {
      throw BikeLookupException('连不上服务：${e.message}（检查网络与地址）');
    } on HandshakeException {
      throw const BikeLookupException('TLS 握手失败，检查服务地址是否支持 HTTPS');
    } on TimeoutException {
      throw const BikeLookupException('请求超时（45 秒），换个模型或稍后重试');
    } on FormatException {
      throw const BikeLookupException('服务返回的不是合法 JSON，检查端点是否兼容 OpenAI 格式');
    } catch (e) {
      throw BikeLookupException('查询失败：$e');
    } finally {
      client?.close();
    }
  }

  static String _httpError(int code, String body) {
    String detail = '';
    try {
      final d = jsonDecode(body);
      if (d is Map) detail = '${d['error']?['message'] ?? d['message'] ?? ''}';
    } catch (_) {}
    if (detail.length > 120) detail = '${detail.substring(0, 120)}…';
    final suffix = detail.trim().isEmpty ? '' : '：$detail';
    switch (code) {
      case 401:
      case 403:
        return '密钥无效或没有权限（HTTP $code）$suffix';
      case 404:
        return '接口不存在（HTTP 404），检查服务地址是否需要 /v1$suffix';
      case 429:
        return '调用过于频繁或额度不足（HTTP 429）$suffix';
      default:
        return '服务返回 HTTP $code$suffix';
    }
  }
}
