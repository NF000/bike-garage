/// 浏览器 localStorage 实现。尽量容错：隐私模式下 localStorage 可能不可用，
/// 测试模式读不到就当空数据，绝不让页面崩掉。
library;

// 这是 web 专用适配文件，原生端通过条件导入链接到空实现。
// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

Future<String?> webStorageReadImpl(String key) async {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

Future<void> webStorageWriteImpl(String key, String value) async {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {
    // 浏览器测试模式：存不进去也只是刷新后丢数据，不影响当前会话。
  }
}

Future<void> webStorageDeleteImpl(String key) async {
  try {
    html.window.localStorage.remove(key);
  } catch (_) {}
}
