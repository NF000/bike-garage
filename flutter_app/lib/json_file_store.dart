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
/// - 读失败一律返回 null（由各 store 决定是「空数据」还是「隔离坏文件」）；
/// - 会话内缓存原始字符串：Riverpod 版本号 bump 会让 8 个 provider 重算，
///   没有缓存时每次记账 / 标记保养都要重读全部 JSON 文件。缓存后写一次更新一次，
///   重算只读内存。
///
/// 缓存 key 用「解析后的完整文件路径」，因此：
/// - 测试里每个用例换临时目录时自然 miss，不会串数据；
/// - 真机上文件位置固定，命中率 100%。
/// 缓存只存字符串、不存对象——解析交给各 store，保持原有容错语义
/// （单条坏记录跳过、整体损坏隔离）完全不变。
class JsonFileStore {
  const JsonFileStore(this.fileName, {this.directory = JsonDir.documents});

  final String fileName;

  /// 落盘目录。联网配置放在 support 目录（系统备份规则里按这个路径排除），
  /// 其余业务数据放 documents。
  final JsonDir directory;

  static const String webKeyPrefix = 'bike_garage:';

  /// 原始串缓存。null = 尚未加载；『已加载但文件为空』用 map 里的 null 值表示。
  static final Map<String, String?> _rawCache = <String, String?>{};

  String get webKey => '$webKeyPrefix$fileName';

  Future<File> resolve() async {
    final dir = directory == JsonDir.support
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    return File('${dir.path}/$fileName');
  }

  /// 清掉当前目录下这份文件的缓存。供外部改动文件后强制重读。
  /// 传 null 清全部（测试隔离 / 备份导入后用）。
  static void invalidateCache([String? filePath]) {
    if (filePath == null) {
      _rawCache.clear();
    } else {
      _rawCache.remove(filePath);
    }
  }

  Future<String?> readRaw() async {
    if (kIsWeb) return webStorageRead(webKey);
    try {
      final file = await resolve();
      final key = file.path;
      // 只缓存真实读到的非空内容。「文件不存在 / 读失败」绝不缓存：
      // 测试会用同一个相对目录打桩多个用例，缓存空值会把前一个用例的状态
      // 串给后一个；真机上外部也可能随后写入文件，不缓存空值才能看到新内容。
      final cached = _rawCache[key];
      if (cached != null) {
        // 保留一次 async 让出：FutureProvider 的重算时序依赖 readRaw
        // 是真正的异步边界。同步返回会让 AsyncValue 在同一帧内完成，
        // 与首帧门禁 (isFirstLoad) 的预期不一致。
        await Future<void>.value();
        return cached;
      }

      // 上次写到一半留下 .tmp 且主文件不在时，用它恢复
      final tmp = File('${file.path}.tmp');
      if (!await file.exists() && await tmp.exists()) {
        await tmp.rename(file.path);
      }
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.isEmpty) return null;
      _rawCache[key] = raw;
      return raw;
    } catch (_) {
      // 读失败不缓存：让下次调用再试一次，避免瞬时 IO 错误变成永久空数据。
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
    // 写成功后同步缓存：后续 bump 触发的 provider 重算不再读磁盘。
    _rawCache[file.path] = raw;
  }
}

enum JsonDir { documents, support }
