import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lookup_config.dart';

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

/// 大模型返回的一条车型建议。所有字段都做容错，任何脏数据都不能让表单崩掉。
class BikeSuggestion {
  final String brand;
  final String model;
  final String category;
  final int year;
  final int price;
  final String description;
  final Map<String, String> specs;

  const BikeSuggestion({
    required this.brand,
    required this.model,
    required this.category,
    required this.year,
    required this.price,
    required this.description,
    required this.specs,
  });

  static String _s(dynamic v) => v == null ? '' : '$v'.trim();

  /// 价格可能被写成 "¥3,999" / "3999 元"，只保留数字。
  static int _i(dynamic v) =>
      int.tryParse('$v'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  factory BikeSuggestion.fromJson(Map<String, dynamic> j) {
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
    final raw = j['specs'];
    if (raw is Map) {
      for (final e in raw.entries) {
        final k = _s(e.key);
        final v = _s(e.value);
        if (k.isNotEmpty && v.isNotEmpty && v != 'null' && v != '未知') {
          specs[k] = v;
        }
        if (specs.length >= 10) break;
      }
    } else if (raw is List) {
      // 兼容模型返回 [{"name":"车架","value":"碳纤维"}] 这种形状
      for (final item in raw) {
        if (item is Map) {
          final k = _s(item['name'] ?? item['key']);
          final v = _s(item['value'] ?? item['val']);
          if (k.isNotEmpty && v.isNotEmpty) specs[k] = v;
        }
        if (specs.length >= 10) break;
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
    );
  }

  bool get isEmpty =>
      specs.isEmpty && description.isEmpty && price == 0 && brand.isEmpty;
}

/// 调用任意 OpenAI 兼容的 /chat/completions，把车型参数取成结构化 JSON。
/// 只用 dart:io 的 HttpClient，不引入额外依赖；只在用户主动点「联网查参数」时才联网。
class BikeLookupService {
  static const String _systemPrompt = '''
你是自行车规格资料助手。用户给出品牌和型号，请依据公开资料返回该车的规格参数。
严格只输出一个 JSON 对象，不要 markdown 代码块、不要任何解释文字。
字段固定为：
{"brand":"品牌","model":"型号","category":"类别","year":2024,"price":3999,
 "description":"不超过 80 字的简介",
 "specs":{"车架":"","前叉":"","变速系统":"","刹车":"","轮组":"","轮胎":"","重量":""}}
规则：
1. category 只能是：公路车 / 山地车 / 电动助力 / 智能骑行 / gravel 碎石车 / 童车 / 其他。
2. price 用人民币整数；year 用四位数字。
3. 不确定的字段一律用空字符串或 0，禁止编造具体数值；specs 最多 8 项，只填有把握的。
4. 如果完全不认识这款车，返回 {"brand":"","model":"","category":"其他","year":0,"price":0,"description":"","specs":{}}。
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
    final data = await _post(config, [
      {'role': 'system', 'content': _systemPrompt},
      {
        'role': 'user',
        'content': '请查询这款自行车的规格参数。品牌：$safeBrand；型号：$safeModel',
      },
    ]);

    final content = _messageContent(data);
    final suggestion = BikeSuggestion.fromJson(_extractJson(content));
    if (suggestion.isEmpty) {
      throw const BikeLookupException(
          '模型没有给出可用参数，可能不认识这款车型；换个型号或换个模型再试');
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
    if (first is Map) {
      final message = first['message'];
      if (message is Map) {
        final value = message['content'];
        if (value is String) content = value;
      }
    }
    if (content == null || content.trim().isEmpty) {
      throw const BikeLookupException('模型没有返回内容');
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
      throw const BikeLookupException(
          '服务地址必须以 https:// 开头，明文 http 不安全，无法使用');
    }

    HttpClient? client;
    try {
      client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client.postUrl(uri);
      req.headers
          .set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.headers.set(
          HttpHeaders.authorizationHeader, 'Bearer ${config.apiKey.trim()}');
      req.add(utf8.encode(jsonEncode({
        'model': config.model.trim(),
        'messages': messages,
        'stream': false,
        'temperature': 0.1,
        'max_tokens': maxTokens,
      })));

      final resp = await req.close().timeout(const Duration(seconds: 45));
      // 拦截重定向：POST 下 dart:io 不会自动跟随 3xx，但若服务端直接返回
      // 3xx（含 Location 头），继续处理会把 Authorization 头暴露给重定向目标。
      // 显式拒绝所有 3xx，防止密钥经重定向外泄。
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        await resp.drain();
        throw const BikeLookupException(
            '服务地址返回了重定向，已阻止以保护密钥安全，请检查端点配置');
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
