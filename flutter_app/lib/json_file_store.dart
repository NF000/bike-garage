import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'web_storage.dart';

/// JSON 文件存储的公共落盘逻辑。
///
/// 五个 store（车库 / 骑行 / 保养 / 保养历史 / 联网配置）原来各写一份
/// 「读原始字符串 + tmp 写入 + rename + Web 分支」，行为稍有出入就容易漂移。
/// 这里收成一处：
/// - 写入走 `tmp + rename`，避免写一半被杀导致 JSON 残缺；
/// - Web 测试模式走 localStorage；
/// - 读失败一律返回 null（由各 store 决定是「空数据」还是「隔离坏文件」）。
class JsonFileStore {
  const JsonFileStore(this.fileName, {this.directory = JsonDir.documents});

  final String fileName;

  /// 落盘目录。联网配置放在 support 目录（系统备份规则里按这个路径排除），
  /// 其余业务数据放 documents。
  final JsonDir directory;

  static const String webKeyPrefix = 'bike_garage:';

  String get webKey => '$webKeyPrefix$fileName';

  Future<File> resolve() async {
    final dir = directory == JsonDir.support
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    return File('${dir.path}/$fileName');
  }

  Future<String?> readRaw() async {
    if (kIsWeb) return webStorageRead(webKey);
    try {
      final file = await resolve();
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> writeRaw(String raw) async {
    if (kIsWeb) {
      await webStorageWrite(webKey, raw);
      return;
    }
    final file = await resolve();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(raw);
    await tmp.rename(file.path);
  }
}

enum JsonDir { documents, support }
