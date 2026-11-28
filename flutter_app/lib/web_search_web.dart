/// Web 端占位实现。联网查询本身依赖 dart:io（见 bike_lookup.dart），
/// 浏览器里不可用，这里保持与 web_storage_web.dart 同样的条件导入契约：
/// 提供同签名符号，但调用点会先被 kIsWeb 分支挡住，不会真的走到这里。
library;

import 'web_search.dart' show WebSearchException;

Future<String> webSearchPostImpl(
  String url,
  String apiKey,
  String body,
) async {
  throw const WebSearchException('浏览器模式不支持联网查询，请在手机 App 中使用');
}
