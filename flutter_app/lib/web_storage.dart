/// Web 浏览器测试模式下的本地存储适配。
///
/// 原生端链接到空的 IO 实现（永远不会被调用，因为调用点都有 kIsWeb 判断）；
/// Web 端链接到 dart:html 的 window.localStorage，刷新页面数据仍在。
///
/// 注意：这里只服务于「在电脑浏览器里点 UI」的测试场景，
/// 不替代手机端的 JSON 文件持久化，也不参与备份格式。
library;

import 'web_storage_io.dart' if (dart.library.html) 'web_storage_web.dart';

Future<String?> webStorageRead(String key) => webStorageReadImpl(key);

Future<void> webStorageWrite(String key, String value) =>
    webStorageWriteImpl(key, value);

Future<void> webStorageDelete(String key) => webStorageDeleteImpl(key);
