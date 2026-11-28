/// 联网检索层：用 Tavily Search API 拿到车型公开网页的正文片段。
///
/// 设计要点：
/// - 请求体构造是纯函数，可单测；HTTP 调用走条件导入（原生 dart:io，Web 不支持）。
/// - 端点写死 https://api.tavily.com/search，不接受用户配置，避免 SSRF 面。
/// - 只取 results[].title/url/content/score，不要 Tavily 自己生成的 answer，
///   也不拉完整 HTML（include_raw_content=false），控制喂给大模型的 token 量。
/// - 任何失败都抛 WebSearchException，由调用方决定是否降级为旧行为。
library;

import 'dart:convert';

import 'web_search_io.dart' if (dart.library.html) 'web_search_web.dart';

class WebSearchException implements Exception {
  final String message;
  const WebSearchException(this.message);

  @override
  String toString() => message;
}

/// 一条检索来源。source 编号从 1 开始，与提示词里的编号一致。
class WebSource {
  final int id;
  final String title;
  final String url;
  final String content;
  final double score;

  const WebSource({
    required this.id,
    required this.title,
    required this.url,
    required this.content,
    required this.score,
  });

  /// 单条资料喂给 LLM 的上限。basic 深度每段约 500 字 × 3 段 ≈ 1500 字，
  /// 这里留一点余量，避免个别站点返回超长内容导致提示词膨胀。
  static const int maxContentChars = 1800;

  static WebSource fromJson(Map<String, dynamic> j, int id) {
    String s(dynamic v) => v == null ? '' : '$v'.trim();
    var content = s(j['content']);
    if (content.length > maxContentChars) {
      content = '${content.substring(0, maxContentChars)}…';
    }
    return WebSource(
      id: id,
      title: s(j['title']),
      url: s(j['url']),
      content: content,
      score: (j['score'] is num) ? (j['score'] as num).toDouble() : 0.0,
    );
  }

  bool get isValid => url.isNotEmpty && content.isNotEmpty;
}

/// 全部来源拼成提示词片段。编号与 [WebSource.id] 对应，
/// 让模型能给每条参数标注 source 编号，用户可回溯核对。
///
/// [brand] / [model] 会写进分隔线，紧挨资料，强化「只提取这一款车」的约束，
/// 避免模型把资料里混入的其它代车型（如 VOOK ONE 2.0）参数混进来。
String buildSourcesPrompt(List<WebSource> sources, {String brand = '', String model = ''}) {
  final buf = StringBuffer();
  if (brand.trim().isNotEmpty || model.trim().isNotEmpty) {
    buf.writeln('【本次只查询：${brand.trim()} ${model.trim()}】');
    buf.writeln('资料里若出现其它型号（如带 2.0 / Pro / Max 等后缀）或别的品牌，全部忽略。');
  }
  buf.writeln('以下是公开网页检索到的资料，每条前面的 [编号] 对应一个来源：');
  for (final s in sources) {
    buf.writeln('[${s.id}] ${s.title.isEmpty ? s.url : s.title}');
    if (s.url.isNotEmpty) buf.writeln('    来源：${s.url}');
    buf.writeln('    正文：${s.content}');
  }
  buf.writeln('只允许依据上述资料提取参数，禁止用自身知识补全；资料里没有的字段留空。');
  return buf.toString();
}

/// 构造 Tavily /search 请求体。纯函数，可单测。
///
/// 查询词把品牌型号与原样关键词拼接：中文站（美骑/野途/公众号）和英文官网
/// 都能命中。不设 include_domains 白名单，先保证召回；低质量来源会在提示词
/// 层由模型判断，且每条参数带 source 编号可核对。
Map<String, dynamic> buildSearchRequest(String brand, String model) => {
      'query': '$brand $model 自行车 参数 配置 车架 变速 刹车 重量',
      'search_depth': 'basic',
      'chunks_per_source': 3,
      'max_results': 5,
      'topic': 'general',
      'include_answer': false,
      'include_raw_content': false,
      'language': 'zh-cn',
      'country': 'china',
    };

/// 调用 Tavily 检索。成功返回来源列表；无有效结果返回空列表（由调用方降级）。
Future<List<WebSource>> fetchSources({
  required String apiKey,
  required String brand,
  required String model,
}) async {
  final key = apiKey.trim();
  if (key.isEmpty) {
    throw const WebSearchException('尚未配置联网搜索密钥');
  }
  final body = jsonEncode(buildSearchRequest(brand, model));
  final raw = await webSearchPostImpl(
    'https://api.tavily.com/search',
    key,
    body,
  );
  Map<String, dynamic> decoded;
  try {
    final value = jsonDecode(raw);
    if (value is! Map) throw const FormatException('not a map');
    decoded = Map<String, dynamic>.from(value);
  } on FormatException {
    throw const WebSearchException('搜索服务返回的不是合法 JSON');
  }

  final results = decoded['results'];
  if (results is! List) return const <WebSource>[];

  final sources = <WebSource>[];
  var id = 1;
  for (final item in results) {
    if (item is! Map) continue;
    final source = WebSource.fromJson(Map<String, dynamic>.from(item), id);
    if (source.isValid) {
      sources.add(source);
      id++;
    }
    if (sources.length >= 5) break;
  }
  return sources;
}
