import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'web_storage.dart';

/// 用户车库持久化：
/// - 车辆数据存 documents/my_bikes.json
/// - 上传的图片复制到 documents/bike_images/ 下统一管理
///
/// 读写策略（防止数据静默丢失）：
/// - 写入走临时文件 + rename，避免写一半被杀导致 JSON 残缺；
/// - 读到单条坏记录只跳过该条，不再让整个车库变成空；
/// - 整体损坏时先把原文件备份成 .corrupt-<时间戳> 再返回空，
///   否则用户下一次 add() 会直接覆盖坏文件，原始数据永久无法找回。
class BikeStore {
  static const String _fileName = 'my_bikes.json';

  /// 会话内内存缓存：避免每次 add/remove/contains 都全量读盘。
  /// null 表示「尚未加载」，空列表表示「已加载但车库为空」，二者需区分。
  static List<Bike>? _cache;

  static Future<File> _jsonFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static String _webKey(String name) => 'bike_garage:$name';

  /// 浏览器测试模式用 localStorage，原生仍走文件 + tmp 恢复。
  static Future<String?> _readRaw() async {
    if (kIsWeb) return webStorageRead(_webKey(_fileName));
    try {
      final f = await _jsonFile();
      // 上次写到一半留下 .tmp 且主文件不在时，用它恢复
      final tmp = File('${f.path}.tmp');
      if (!await f.exists() && await tmp.exists()) {
        await tmp.rename(f.path);
      }
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      try {
        await _quarantine(await _jsonFile());
      } catch (_) {}
      return null;
    }
  }

  static Future<List<Bike>> load() async {
    final cached = _cache;
    if (cached != null) return [...cached];
    final raw = await _readRaw();
    if (raw == null || raw.trim().isEmpty) {
      _cache = [];
      return [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        await _quarantineIfNative();
        _cache = [];
        return [];
      }

      final bikes = <Bike>[];
      final seen = <String>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          final bike = _migrateLegacyImage(
            Bike.fromJson(Map<String, dynamic>.from(item)),
          );
          if (bike.id.isEmpty || !seen.add(bike.id)) continue;
          bikes.add(bike);
        } catch (_) {
          // 单条记录损坏：跳过即可，其余车辆照常可用
        }
      }
      _cache = bikes;
      return [...bikes];
    } catch (_) {
      await _quarantineIfNative();
      _cache = [];
      return [];
    }
  }

  static Future<void> _quarantineIfNative() async {
    if (kIsWeb) return;
    try {
      await _quarantine(await _jsonFile());
    } catch (_) {}
  }

  /// 把解析失败的原文件另存一份，保留可人工恢复的机会
  static Future<void> _quarantine(File f) async {
    if (!await f.exists()) return;
    final backup = '${f.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}';
    await f.copy(backup);
  }

  /// 一次性迁移：旧数据里的无投影抠图换为带落地投影的版本。
  /// 用 copyWith，避免以后 Bike 新增字段时迁移逻辑静默丢字段。
  static Bike _migrateLegacyImage(Bike bike) =>
      bike.image == 'assets/bikes/vook_one_cutout.png'
          ? bike.copyWith(image: 'assets/bikes/vook_one_widget.png')
          : bike;

  static Future<void> save(List<Bike> bikes) async {
    final raw = jsonEncode(bikes.map((b) => b.toJson()).toList());
    if (kIsWeb) {
      await webStorageWrite(_webKey(_fileName), raw);
    } else {
      final f = await _jsonFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(raw);
      await tmp.rename(f.path);
    }
    _cache = [...bikes];
  }

  /// 直接写入磁盘并刷新内存缓存（供备份导入使用）。
  /// 与 save 的区别：save 会保留调用方传入的列表语义，这里额外做一次 load
  /// 校验写入结果——导入是低频高危操作，宁可多读一次也要确认落盘正确。
  static Future<List<Bike>> saveAndReload(List<Bike> bikes) async {
    await save(bikes);
    _cache = null;
    return load();
  }

  /// 清空内存缓存，强制下次 load 重新读盘（导入 / 外部改动后调用）。
  static void invalidateCache() => _cache = null;

  /// 从内置车型目录加入车库：保留全部字段，只标记为自定义，
  /// 避免各处手工 new Bike(...) 时漏掉 location / odometerKm 等新字段。
  static Future<void> addFromCatalog(Bike bike) =>
      add(bike.copyWith(isCustom: true));

  static Future<void> add(Bike bike) async {
    final bikes = await load();
    bikes.removeWhere((b) => b.id == bike.id);
    bikes.insert(0, bike);
    await save(bikes);
  }

  static Future<void> remove(String id) async {
    final bikes = await load();
    final targets = bikes.where((b) => b.id == id).toList();
    bikes.removeWhere((b) => b.id == id);
    await save(bikes);

    // 清理被删车辆上传的本地图片（且没有其他车还在引用）
    for (final b in targets) {
      final img = b.image;
      if (img != null && img.contains('bike_images')) {
        final stillUsed = bikes.any((other) => other.image == img);
        if (!stillUsed) {
          try {
            await File(img).delete();
          } catch (_) {/* 清理失败不影响主流程 */}
        }
      }
    }
  }

  static Future<bool> contains(String id) async {
    final bikes = await load();
    return bikes.any((b) => b.id == id);
  }

  /// 把相册选出的临时图片复制到应用目录，返回永久路径。
  /// 用微秒时间戳命名，避免同一毫秒内连拍/连续选图覆盖彼此。
  /// 扩展名只用于命名，解码由 Flutter 按文件内容判断；组件用的是
  /// widget_helper 重新渲染出的 PNG，不受原图格式影响。
  static Future<String> importImage(String sourcePath) async {
    // Web 测试模式：image_picker 给的是 blob: URL，没有可复制的实体文件，
    // 直接把 URL 当图片路径用（UI 侧会走 NetworkImage）。
    if (kIsWeb) return sourcePath;
    final dir = await getApplicationDocumentsDirectory();
    final imgDir = Directory('${dir.path}/bike_images');
    if (!await imgDir.exists()) await imgDir.create(recursive: true);
    final ext = sourcePath.contains('.')
        ? sourcePath.split('.').last.toLowerCase()
        : 'jpg';
    final dest = File(
      '${imgDir.path}/${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
    await File(sourcePath).copy(dest.path);
    return dest.path;
  }
}
