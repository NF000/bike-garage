/// 原生端占位实现：WebStorage 只在 kIsWeb 分支被调用，
/// 这些空函数存在的意义只是让条件导入在 VM 编译时有对应符号。
library;

Future<String?> webStorageReadImpl(String key) async => null;

Future<void> webStorageWriteImpl(String key, String value) async {}

Future<void> webStorageDeleteImpl(String key) async {}
