/// 车库数据导出（纯本地，不联网）。
///
/// 设计要点：
/// - 导出包是一个 zip，内含全部车辆 / 骑行 / 保养数据 + 用户上传的图片；
/// - **不含联网查询配置**（lookup_config.json 里有 API Key），
///   备份包会通过系统分享出去，密钥绝不进包；
/// - zip 内附 manifest.json 标注 schemaVersion 与导出时间，
///   为将来导入校验 / 数据迁移留门；
/// - 车辆图片在 my_bikes.json 里以相对路径 `bike_images/xxx` 记录，
///   避免把本机绝对路径写死进备份包（换机 / 换包名就失效）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'bike_store.dart';
import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';

/// 当前备份格式版本。导入时据此决定能否恢复、要不要迁移。
const int kBackupSchemaVersion = 1;

/// 导出模块要打包的文件名（都在应用 Documents 目录）。
const String kBackupBikesFile = 'my_bikes.json';
const String kBackupRidesFile = 'ride_log.json';
const String kBackupMaintenanceFile = 'maintenance.json';
const String kBackupImagesDir = 'bike_images';

/// 允许进备份包的数据文件白名单。
/// lookup_config.json（含 API Key）**不在其中**——备份包会走系统分享，
/// 密钥一旦进包就可能被转发出去。白名单放在纯函数层，调用方即使误传也不会泄漏。
const Set<String> kBackupAllowedFiles = {
  kBackupBikesFile,
  kBackupRidesFile,
  kBackupMaintenanceFile,
};

/// 导出结果：zip 文件与包内文件清单，便于 UI 显示与测试断言。
class BackupResult {
  final File zipFile;
  final List<String> entries;

  const BackupResult({required this.zipFile, required this.entries});
}

/// 把 [files]（文件名 → 原始 JSON 文本）与 [images] 打包成 zip 字节。
///
/// 这是纯函数，不碰文件系统，便于单测：
/// - 每个 JSON 原样写入 zip（保留 store 自己的容错格式）；
/// - 用户图片按 [images] 里的相对名放进 bike_images/；
/// - 附 manifest.json 记录版本、时间、文件清单；
/// - 车辆 JSON 里的绝对路径改写为相对名（见 [_relativizeBikeImages]）。
List<int> buildBackupArchive({
  required Map<String, String> files,
  required Map<String, List<int>> images,
  required DateTime now,
  String appVersion = '0.1.0',
}) {
  final archive = Archive();

  // 白名单过滤：只有允许的 JSON 才进包，密钥配置即使被误传也会被挡住。
  final allowed = <String, String>{};
  for (final entry in files.entries) {
    if (kBackupAllowedFiles.contains(entry.key)) {
      allowed[entry.key] = entry.value;
    }
  }

  // 清单：导入端据此判断版本兼容、有哪些图片要还原。
  // 用过滤后的 allowed，避免清单列出包里并不存在的密钥文件。
  final manifest = <String, dynamic>{
    'schemaVersion': kBackupSchemaVersion,
    'appVersion': appVersion,
    'exportedAt': now.toIso8601String(),
    'dataFiles': allowed.keys.toList()..sort(),
    'images': images.keys.toList()..sort(),
  };
  archive.addFile(
    ArchiveFile('manifest.json', 0, utf8.encode(jsonEncode(manifest))),
  );

  for (final entry in allowed.entries) {
    final String text = entry.key == kBackupBikesFile
        ? _relativizeBikeImages(entry.value)
        : entry.value;
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }

  for (final entry in images.entries) {
    final bytes = entry.value;
    archive.addFile(
      ArchiveFile('$kBackupImagesDir/${entry.key}', bytes.length, bytes),
    );
  }

  return ZipEncoder().encode(archive) ?? <int>[];
}

/// 把车辆 JSON 里的图片绝对路径改写为相对名 `bike_images/xxx`。
/// assets/ 开头的内置图片保持原样（导入端本来就有）。
/// 任何解析异常都原样返回，绝不因为一张图让整份备份失败。
String _relativizeBikeImages(String rawJson) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! List) return rawJson;
    for (final item in decoded) {
      if (item is! Map) continue;
      final image = item['image'];
      if (image is! String || image.isEmpty || image.startsWith('assets/')) {
        continue;
      }
      final name = _safeImageName(image);
      if (name != null) item['image'] = '$kBackupImagesDir/$name';
    }
    return jsonEncode(decoded);
  } catch (_) {
    return rawJson;
  }
}

/// 从图片绝对路径取出安全的文件名（防目录穿越）。
String? _safeImageName(String path) {
  final name = path.split(RegExp(r'[/\\]')).lastWhere((s) => s.isNotEmpty,
      orElse: () => '');
  if (name.isEmpty || name == '.' || name == '..') return null;
  return name;
}

/// 读取应用目录下的备份源数据，打包成 zip 文件返回。
/// 缺失的文件跳过（例如从未记过骑行就没有 ride_log.json）。
/// 密钥文件 lookup_config.json 永远不读、不进包。
Future<BackupResult> createBackupZip() async {
  final docs = await getApplicationDocumentsDirectory();
  final files = <String, String>{};
  for (final name in kBackupAllowedFiles) {
    final f = File('${docs.path}/$name');
    if (await f.exists()) {
      files[name] = await f.readAsString();
    }
  }

  final images = <String, List<int>>{};
  final imgDir = Directory('${docs.path}/$kBackupImagesDir');
  if (await imgDir.exists()) {
    await for (final entity in imgDir.list()) {
      if (entity is File) {
        final name = _safeImageName(entity.path);
        if (name != null) images[name] = await entity.readAsBytes();
      }
    }
  }

  final now = DateTime.now();
  final bytes = buildBackupArchive(files: files, images: images, now: now);
  final out = File('${docs.path}/bike_backup_${_stamp(now)}.zip');
  await out.writeAsBytes(bytes, flush: true);
  return BackupResult(zipFile: out, entries: [
    'manifest.json',
    ...files.keys,
    ...images.keys.map((n) => '$kBackupImagesDir/$n'),
  ]);
}

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
}

/// 生成备份包并交给系统分享（微信 / 网盘 / 保存到文件均可）。
/// 返回包内文件清单，供 UI 显示「已备份 N 辆车 / N 张图」。
/// 分享被取消不算错误，仍视为导出成功（ zip 已落盘）。
Future<BackupResult> shareBackup() async {
  final result = await createBackupZip();
  final name = result.zipFile.path.split(RegExp(r'[/\\]')).last;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(result.zipFile.path, name: name, mimeType: 'application/zip')],
      subject: '自行车车库备份',
      text: '车库数据备份包（不含联网查询密钥）',
    ),
  );
  return result;
}

// ============================================================================
// 导入
// ============================================================================

/// 备份包的解析结果（纯数据，不碰文件系统，便于单测）。
class BackupContents {
  final int schemaVersion;
  final Map<String, String> files; // 文件名 → JSON 文本（已过滤白名单）
  final Map<String, List<int>> images; // 文件名 → 字节（已过滤白名单）

  const BackupContents({
    required this.schemaVersion,
    required this.files,
    required this.images,
  });
}

/// 导入计划：合并后的数据与统计（纯函数产物）。
class RestorePlan {
  final List<Bike> bikes; // 合并后的完整车辆列表（含本地）
  final List<int> rideIndexes; // 备份骑行中需要补进本地的下标
  final Map<String, int> maintenance; // 备份保养中需要补进本地的条目
  final int bikesAdded;
  final int ridesAdded;
  final int maintenanceAdded;
  final int imagesRestored;

  const RestorePlan({
    required this.bikes,
    required this.rideIndexes,
    required this.maintenance,
    required this.bikesAdded,
    required this.ridesAdded,
    required this.maintenanceAdded,
    required this.imagesRestored,
  });
}

/// 备份包版本不兼容 / 结构损坏，拒绝导入。
class BackupFormatException implements Exception {
  final String message;
  const BackupFormatException(this.message);
  @override
  String toString() => message;
}

/// 解析备份包字节，校验版本与白名单。纯函数。
///
/// 只认 [kBackupAllowedFiles] 里的数据文件与 bike_images/ 下的图片，
/// 即使有人篡改了包塞进 lookup_config.json（密钥），这里也不会读出来。
/// 版本高于当前支持则拒绝（避免用旧 App 写坏新格式数据）。
BackupContents parseBackupArchive(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final manifestFile = archive.findFile('manifest.json');
  if (manifestFile == null) {
    throw const BackupFormatException('备份包缺少 manifest.json');
  }
  Map<String, dynamic> manifest;
  try {
    manifest = jsonDecode(
      utf8.decode(manifestFile.content as List<int>),
    ) as Map<String, dynamic>;
  } catch (_) {
    throw const BackupFormatException('备份清单损坏，无法解析');
  }
  final version = manifest['schemaVersion'];
  if (version is! int) {
    throw const BackupFormatException('备份清单缺少 schemaVersion');
  }
  if (version > kBackupSchemaVersion) {
    throw BackupFormatException(
      '备份版本 v$version 高于当前支持的 v$kBackupSchemaVersion，请升级 App 后再导入',
    );
  }

  final files = <String, String>{};
  for (final name in kBackupAllowedFiles) {
    final f = archive.findFile(name);
    if (f == null) continue;
    try {
      files[name] = utf8.decode(f.content as List<int>);
    } catch (_) {
      // 单个文件损坏就跳过，不拖垮整份备份
    }
  }

  final images = <String, List<int>>{};
  for (final file in archive.files) {
    if (!file.name.startsWith('$kBackupImagesDir/')) continue;
    final name = _safeImageName(file.name);
    if (name == null) continue;
    final content = file.content;
    if (content is List<int>) images[name] = content;
  }

  return BackupContents(
    schemaVersion: version,
    files: files,
    images: images,
  );
}

/// 计算「合并不覆盖」的恢复计划。纯函数，可单测。
///
/// - 车辆：按 id 去重，本地已有的保留本地版本（含最新里程/位置），
///   只补进本地没有的车；备份车里的相对图片路径还原为本机绝对路径。
/// - 骑行：按 (bikeId, millis, km) 去重，只补新增条目。
/// - 保养：本地已有 key 保留本地值，只补缺失条目。
/// - 图片：只还原被「实际新增车辆」引用的那几张，避免覆盖本地同名图。
RestorePlan planRestore({
  required List<Bike> localBikes,
  required List<Bike> backupBikes,
  required List<RideEntry> backupRides,
  required List<RideEntry> localRides,
  required Map<String, int> localMaintenance,
  required Map<String, int> backupMaintenance,
  required Set<String> availableImages,
  required String documentsPath,
}) {
  // 车辆：本地优先，只补 id 不存在的车；图片相对路径 → 本机绝对路径
  final bikes = <Bike>[...localBikes];
  final seenIds = localBikes.map((b) => b.id).toSet();
  final imagesToRestore = <String>{};
  var bikesAdded = 0;

  for (final bike in backupBikes) {
    if (bike.id.isEmpty || !seenIds.add(bike.id)) continue;
    var restored = bike;
    final img = bike.image;
    if (img != null && img.startsWith('$kBackupImagesDir/')) {
      final name = _safeImageName(img);
      // 只有备份包里真有这张图才引用它，否则置空走占位图，避免悬空路径
      if (name != null && availableImages.contains(name)) {
        restored = bike.copyWith(image: '$documentsPath/$kBackupImagesDir/$name');
        imagesToRestore.add(name);
      } else {
        restored = bike.copyWith(clearImage: true);
      }
    }
    bikes.add(restored);
    bikesAdded++;
  }

  // 骑行：按 (bikeId, millis, km) 去重
  final rideKeys =
      localRides.map((e) => '${e.bikeId}|${e.millis}|${e.km}').toSet();
  final rideIndexes = <int>[];
  for (var i = 0; i < backupRides.length; i++) {
    final e = backupRides[i];
    if (rideKeys.add('${e.bikeId}|${e.millis}|${e.km}')) rideIndexes.add(i);
  }

  // 保养：本地已有 key 保留本地值
  final maintenance = <String, int>{};
  var maintenanceAdded = 0;
  for (final entry in backupMaintenance.entries) {
    if (!localMaintenance.containsKey(entry.key)) {
      maintenance[entry.key] = entry.value;
      maintenanceAdded++;
    }
  }

  return RestorePlan(
    bikes: bikes,
    rideIndexes: rideIndexes,
    maintenance: maintenance,
    bikesAdded: bikesAdded,
    ridesAdded: rideIndexes.length,
    maintenanceAdded: maintenanceAdded,
    imagesRestored: imagesToRestore.length,
  );
}

/// 从 JSON 文本解出车辆列表，单条坏记录跳过（与 BikeStore.load 同策略）。
List<Bike> parseBackupBikes(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final result = <Bike>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        final bike = Bike.fromJson(Map<String, dynamic>.from(item));
        if (bike.id.isNotEmpty) result.add(bike);
      } catch (_) {}
    }
    return result;
  } catch (_) {
    return const [];
  }
}

/// 从 JSON 文本解出骑行列表。
List<RideEntry> parseBackupRides(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final result = <RideEntry>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        final e = RideEntry.fromJson(Map<String, dynamic>.from(item));
        if (e.bikeId.isNotEmpty && e.km > 0 && e.millis > 0) result.add(e);
      } catch (_) {}
    }
    return result;
  } catch (_) {
    return const [];
  }
}

/// 从 JSON 文本解出保养记录。
Map<String, int> parseBackupMaintenance(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    return decoded.map((k, v) => MapEntry('$k', int.tryParse('$v') ?? 0));
  } catch (_) {
    return const {};
  }
}

/// 导入结果统计，供 UI 显示「恢复了 N 辆车 / N 条骑行」。
class ImportSummary {
  final int bikesAdded;
  final int ridesAdded;
  final int maintenanceAdded;
  final int imagesRestored;
  const ImportSummary({
    required this.bikesAdded,
    required this.ridesAdded,
    required this.maintenanceAdded,
    required this.imagesRestored,
  });

  @override
  String toString() =>
      '新增 $bikesAdded 辆车 · $ridesAdded 条骑行 · '
      '$maintenanceAdded 条保养 · $imagesRestored 张图';
}

/// 让用户从系统文件选择器挑一个备份 zip，返回路径；取消返回 null。
Future<String?> pickBackupFile() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['zip'],
  );
  if (files.isEmpty) return null;
  return files.first.path;
}

/// 执行导入：解析 → 计算合并计划 → 还原图片 → 落盘。
///
/// 全程「合并不覆盖」，绝不删本地数据、绝不覆盖已有里程。
/// 密钥文件即使被篡改塞进包里也不会被读取（parseBackupArchive 白名单保证）。
Future<ImportSummary> importBackupZip(String zipPath) async {
  final bytes = await File(zipPath).readAsBytes();
  final contents = parseBackupArchive(bytes);
  final docs = await getApplicationDocumentsDirectory();

  final localBikes = await BikeStore.load();
  final localRides = await RideStore.load();
  final localMaintenance = await MaintenanceStore.load();

  final plan = planRestore(
    localBikes: localBikes,
    backupBikes: parseBackupBikes(contents.files[kBackupBikesFile]),
    backupRides: parseBackupRides(contents.files[kBackupRidesFile]),
    localRides: localRides,
    localMaintenance: localMaintenance,
    backupMaintenance:
        parseBackupMaintenance(contents.files[kBackupMaintenanceFile]),
    availableImages: contents.images.keys.toSet(),
    documentsPath: docs.path,
  );

  // 还原图片：只写计划里引用的那几张，且本地已存在同名文件就不覆盖
  final imgDir = Directory('${docs.path}/$kBackupImagesDir');
  // 从合并结果反推实际新增车引用的图片名，只还原这些，不动本地已有文件
  final referenced = <String>{};
  for (final bike in plan.bikes) {
    final img = bike.image;
    if (img != null && img.startsWith('${docs.path}/$kBackupImagesDir/')) {
      referenced.add(_safeImageName(img) ?? '');
    }
  }
  if (referenced.isNotEmpty) {
    if (!await imgDir.exists()) await imgDir.create(recursive: true);
    for (final name in referenced) {
      if (name.isEmpty || !contents.images.containsKey(name)) continue;
      final dest = File('${imgDir.path}/$name');
      if (await dest.exists()) continue; // 不覆盖本地已有图片
      await dest.writeAsBytes(contents.images[name]!, flush: true);
    }
  }

  // 落盘：车辆整表写入（含本地 + 新增），骑行/保养只补新增
  if (plan.bikesAdded > 0) {
    await BikeStore.saveAndReload(plan.bikes);
  }
  final backupRides = parseBackupRides(contents.files[kBackupRidesFile]);
  final ridesToAdd = plan.rideIndexes.map((i) => backupRides[i]).toList();
  await RideStore.mergeFrom(ridesToAdd);
  await MaintenanceStore.mergeFrom(plan.maintenance);

  return ImportSummary(
    bikesAdded: plan.bikesAdded,
    ridesAdded: plan.ridesAdded,
    maintenanceAdded: plan.maintenanceAdded,
    imagesRestored: plan.imagesRestored,
  );
}
