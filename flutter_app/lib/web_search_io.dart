/// 原生端 Tavily HTTP POST 实现。
/// 只发往固定端点；显式拒绝 3xx 防止 Bearer key 经重定向外泄。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'web_search.dart' show WebSearchException;

Future<String> webSearchPostImpl(
  String url,
  String apiKey,
  String body,
) async {
  HttpClient? client;
  try {
    client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    final uri = Uri.parse(url);
    final req = await client.postUrl(uri);
    req.headers.set(
        HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    req.add(utf8.encode(body));

    final resp = await req.close().timeout(const Duration(seconds: 30));
    if (resp.statusCode >= 300 && resp.statusCode < 400) {
      await resp.drain();
      throw const WebSearchException('搜索服务返回重定向，已阻止以保护密钥');
    }
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) {
      throw WebSearchException(_httpError(resp.statusCode, text));
    }
    return text;
  } on WebSearchException {
    rethrow;
  } on SocketException catch (e) {
    throw WebSearchException('搜联网失败：${e.message}（检查网络）');
  } on HandshakeException {
    throw const WebSearchException('搜索服务 TLS 握手失败');
  } on TimeoutException {
    throw const WebSearchException('搜索服务超时（30 秒）');
  } catch (e) {
    throw WebSearchException('搜索失败：$e');
  } finally {
    client?.close();
  }
}

String _httpError(int code, String body) {
  String detail = '';
  try {
    final d = jsonDecode(body);
    if (d is Map) detail = '${d['error']?['message'] ?? d['message'] ?? ''}';
  } catch (_) {}
  if (detail.length > 100) detail = '${detail.substring(0, 100)}…';
  final suffix = detail.trim().isEmpty ? '' : '：$detail';
  switch (code) {
    case 401:
    case 403:
      return '搜索密钥无效或没有权限（HTTP $code）$suffix';
    case 429:
      return '搜索调用过于频繁或额度用尽（HTTP 429）$suffix';
    default:
      if (code == 432) return '搜索服务当前容量不足（HTTP 432），稍后重试$suffix';
      return '搜索服务返回 HTTP $code$suffix';
  }
}
