/// 车库数据备份——纯逻辑层。
///
/// 本文件只做「字节 ↔ 数据结构」的转换：打包、解包、版本校验、合并计划。
/// 不碰文件系统、不依赖插件，全部可单测。文件读写与系统分享在 backup_io.dart。
///
/// 设计要点：
/// - 导出包是 zip，内含车辆 / 骑行 / 保养 JSON + 用户上传的图片；
/// - **不含联网查询配置**（lookup_config.json 里有 API Key），
///   备份包会走系统分享，密钥绝不进包；白名单在纯函数层强制；
/// - 附 manifest.json 标注 schemaVersion 与导出时间，为导入校验 / 迁移留门；
/// - 车辆图片以相对路径 `bike_images/xxx` 记录，换机 / 换包名可用。
library;

import 'dart:convert';

import 'package:archive/archive.dart';

import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';
import 'service_log.dart';

/// 当前备份格式版本。导入时据此决定能否恢复、要不要迁移。
const int kBackupSchemaVersion = 1;

/// 导出模块要打包的文件名（都在应用 Documents 目录）。
const String kBackupBikesFile = 'my_bikes.json';
const String kBackupRidesFile = 'ride_log.json';
const String kBackupMaintenanceFile = 'maintenance.json';
const String kBackupMaintenanceItemsFile = 'maintenance_items.json';
const String kBackupServiceLogFile = 'service_log.json';
const String kBackupReportFile = 'garage_report.csv';
const String kBackupImagesDir = 'bike_images';

/// 允许进备份包的数据文件白名单。
/// lookup_config.json（含 API Key）**不在其中**——备份包会走系统分享，
/// 密钥一旦进包就可能被转发出去。白名单放在纯函数层，调用方即使误传也不会泄漏。
const Set<String> kBackupAllowedFiles = {
  kBackupBikesFile,
  kBackupRidesFile,
  kBackupMaintenanceFile,
  kBackupMaintenanceItemsFile,
  kBackupServiceLogFile,
  kBackupReportFile,
};

/// 导入包字节上限（50 MB）。超过直接拒绝，避免大包把内存吃满。
const int kMaxBackupFileBytes = 50 * 1024 * 1024;

/// 解包后内容上限（300 MB）。用户图片可能较大，但不能任由 zip bomb 撑爆设备。
const int kMaxBackupUnpackedBytes = 300 * 1024 * 1024;

/// 备份包版本不兼容 / 结构损坏，拒绝导入。
class BackupFormatException implements Exception {
  final String message;
  const BackupFormatException(this.message);
  @override
  String toString() => message;
}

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
  final List<ServiceRecord> serviceRecords; // 备份历史中本机没有的条目
  final int imagesRestored; // 计划值；实际写入数以 ImportSummary 为准

  const RestorePlan({
    required this.bikes,
    required this.rideIndexes,
    required this.maintenance,
    required this.bikesAdded,
    required this.ridesAdded,
    required this.maintenanceAdded,
    required this.imagesRestored,
    this.serviceRecords = const [],
  });
}

/// 导入结果统计，供 UI 显示「恢复了 N 辆车 / N 条骑行」。
class ImportSummary {
  final int bikesAdded;
  final int ridesAdded;
  final int maintenanceAdded;

  /// 新版保养项恢复条数（旧包为 0）。
  final int maintenanceItemsAdded;

  /// 保养历史恢复条数（旧包为 0）。
  final int serviceRecordsAdded;
  final int imagesRestored;

  const ImportSummary({
    required this.bikesAdded,
    required this.ridesAdded,
    required this.maintenanceAdded,
    required this.imagesRestored,
    this.maintenanceItemsAdded = 0,
    this.serviceRecordsAdded = 0,
  });

  @override
  String toString() => '新增 $bikesAdded 辆车 · $ridesAdded 条骑行 · '
      '$maintenanceAdded 条保养 · $maintenanceItemsAdded 条保养项 · '
      '$serviceRecordsAdded 条保养历史 · $imagesRestored 张图';
}

/// 把 [files]（文件名 → 原始 JSON 文本）与 [images] 打包成 zip 字节。
///
/// 纯函数，不碰文件系统：
/// - 白名单过滤，密钥即使被误传也进不了包；
/// - 用户图片按 [images] 里的相对名放进 bike_images/；
/// - manifest.json 记录版本、时间、文件清单；
/// - 车辆 JSON 里的绝对路径改写为相对名（见 [_relativizeBikeImages]）。
List<int> buildBackupArchive({
  required Map<String, String> files,
  required Map<String, List<int>> images,
  required DateTime now,
  String appVersion = '0.1.0',
}) {
  final archive = Archive();

  final allowed = <String, String>{};
  for (final entry in files.entries) {
    if (kBackupAllowedFiles.contains(entry.key)) {
      allowed[entry.key] = entry.value;
    }
  }

  // 清单用过滤后的 allowed，避免列出包里并不存在的密钥文件。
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

/// 从图片路径取出安全的文件名（防目录穿越）。
String? _safeImageName(String path) {
  final name = path
      .split(RegExp(r'[/\\]'))
      .lastWhere((s) => s.isNotEmpty, orElse: () => '');
  if (name.isEmpty || name == '.' || name == '..') return null;
  return name;
}

/// 解出车辆 JSON 里实际引用的图片文件名集合（供导出端剔除孤儿图）。
/// 纯函数，不碰文件系统。
Set<String> referencedImageNames(String? rawBikesJson) {
  final names = <String>{};
  final bikes = parseBackupBikes(rawBikesJson);
  for (final bike in bikes) {
    final img = bike.image;
    if (img == null || img.isEmpty || img.startsWith('assets/')) continue;
    final name = _safeImageName(img);
    if (name != null) names.add(name);
  }
  return names;
}

/// 解析备份包字节，校验版本、白名单与体积。纯函数。
///
/// 只认 [kBackupAllowedFiles] 里的数据文件与 bike_images/ 下的图片，
/// 即使有人篡改了包塞进 lookup_config.json（密钥），这里也不会读出来。
/// 版本高于当前支持则拒绝（避免用旧 App 写坏新格式数据）。
BackupContents parseBackupArchive(List<int> bytes) {
  if (bytes.length > kMaxBackupFileBytes) {
    throw const BackupFormatException('备份包超过 50 MB，拒绝导入');
  }
  final archive = ZipDecoder().decodeBytes(bytes);

  // 二次防御：解包后总大小超过上限就拒绝写入（zip bomb 兜底）。
  final unpacked = archive.files.fold<int>(
    0,
    (sum, f) {
      final content = f.content;
      return sum + (content is List<int> ? content.length : 0);
    },
  );
  if (unpacked > kMaxBackupUnpackedBytes) {
    throw const BackupFormatException('备份包解压后超过 300 MB，拒绝导入');
  }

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
  List<ServiceRecord> localServiceRecords = const [],
  List<ServiceRecord> backupServiceRecords = const [],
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
        restored =
            bike.copyWith(image: '$documentsPath/$kBackupImagesDir/$name');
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

  // 保养历史：按 id 去重，本地已有保留，只补新增。
  final serviceKeys = localServiceRecords.map((r) => r.id).toSet();
  final serviceRecords = <ServiceRecord>[];
  for (final r in backupServiceRecords) {
    if (r.id.isNotEmpty && serviceKeys.add(r.id)) serviceRecords.add(r);
  }

  return RestorePlan(
    bikes: bikes,
    rideIndexes: rideIndexes,
    maintenance: maintenance,
    bikesAdded: bikesAdded,
    ridesAdded: rideIndexes.length,
    maintenanceAdded: maintenanceAdded,
    imagesRestored: imagesToRestore.length,
    serviceRecords: serviceRecords,
  );
}

/// 从 JSON 文本解出新版保养项列表（旧包没有该文件，返回空）。
List<MaintenanceItem> parseBackupMaintenanceItems(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final result = <MaintenanceItem>[];
    final seen = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        final parsed =
            MaintenanceItem.fromJson(Map<String, dynamic>.from(item));
        if (parsed.id.isNotEmpty && seen.add(parsed.id)) result.add(parsed);
      } catch (_) {}
    }
    return result;
  } catch (_) {
    return const [];
  }
}

String _csvCell(String text) {
  final escaped = text.replaceAll('"', '""');
  return '"$escaped"';
}

/// 从 JSON 文本解出保养历史（旧包没有该文件，返回空）。
List<ServiceRecord> parseBackupServiceLog(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final result = <ServiceRecord>[];
    final seen = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        final parsed =
            ServiceRecord.fromJson(Map<String, dynamic>.from(item));
        if (parsed.id.isNotEmpty &&
            parsed.millis > 0 &&
            seen.add(parsed.id)) {
          result.add(parsed);
        }
      } catch (_) {}
    }
    return result;
  } catch (_) {
    return const [];
  }
}

/// 人类可读的 CSV 明细：车辆 / 骑行 / 保养项 / 保养历史四类行混排，Excel 直接打开。
/// 纯函数，不碰文件系统。金额保留两位，日期用本地可读格式。
String buildGarageReportCsv({
  required List<Bike> bikes,
  required List<RideEntry> rides,
  required List<MaintenanceItem> items,
  required DateTime now,
  List<ServiceRecord> services = const [],
}) {
  final rows = <List<String>>[
    ['类型', '车辆', '名称/项目', '数值(km/元)', '里程阈值(km)', '天数阈值', '状态/备注'],
  ];
  String bikeName(String id) => bikes
      .firstWhere((b) => b.id == id,
          orElse: () => const Bike(
              id: '',
              brand: '',
              model: '',
              category: '',
              year: 0,
              price: 0,
              color: '',
              description: '',
              specs: {}))
      .displayName;

  for (final b in bikes) {
    rows.add([
      '车辆',
      b.displayName,
      b.category,
      '${b.odometerKm}',
      '',
      '${b.year} 年 · ¥${b.price} · ${b.location.isEmpty ? '未记录位置' : b.location}',
    ]);
  }
  for (final e in rides) {
    rows.add([
      '骑行',
      bikeName(e.bikeId),
      '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}-${e.date.day.toString().padLeft(2, '0')}',
      '${e.km} km',
      '',
      e.costYuan > 0 ? '花费 ¥${e.costYuan.toStringAsFixed(2)}' : '',
    ]);
  }
  for (final it in items) {
    final st = maintenanceStatus(it, now);
    rows.add([
      '保养项',
      bikeName(it.bikeId),
      it.name,
      '已跑 ${it.km} km',
      '${it.intervalKm}',
      it.intervalDays > 0 ? '${it.intervalDays}' : '',
      st.overdue ? '已到期' : (st.dueSoon ? '临近 · ${st.hint}' : st.hint),
    ]);
  }
  for (final s in services) {
    rows.add([
      '保养历史',
      bikeName(s.bikeId),
      s.itemName,
      '${s.odoKm} km',
      '',
      s.costYuan > 0 ? '花费 ¥${s.costYuan.toStringAsFixed(2)}' : '',
      '${s.date.year}-${s.date.month.toString().padLeft(2, '0')}-'
          '${s.date.day.toString().padLeft(2, '0')}'
          '${s.note.isEmpty ? '' : ' · ${s.note}'}',
    ]);
  }
  rows.add(['导出时间', '', now.toIso8601String(), '', '', '']);
  return rows.map((r) => r.map(_csvCell).join(',')).join('\r\n');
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
