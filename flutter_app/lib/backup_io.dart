/// 车库数据备份——IO / 插件层。
///
/// 负责读写真实文件、调系统分享与文件选择器。所有可判定的逻辑都在 backup.dart
/// 的纯函数里，本文件只做编排，便于用临时目录做端到端往返测试。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'backup.dart';
import 'bike_store.dart';
import 'maintenance.dart';
import 'ride_store.dart';
import 'service_log.dart';

/// 导出结果：zip 文件与包内文件清单，便于 UI 显示与测试断言。
class BackupResult {
  final File zipFile;
  final List<String> entries;

  const BackupResult({required this.zipFile, required this.entries});
}

/// 防止连点导出：同一时刻只允许生成一个备份包。
bool _exporting = false;

/// 读取应用目录下的备份源数据，打包成 zip 文件返回。
/// 缺失的文件跳过（例如从未记过骑行就没有 ride_log.json）。
/// 密钥文件 lookup_config.json 永远不读、不进包。
/// 只打包车辆 JSON 实际引用的图片，孤儿图不进包。
Future<BackupResult> createBackupZip() async {
  if (_exporting) {
    throw const BackupFormatException('正在生成备份，请稍候再试');
  }
  _exporting = true;
  try {
    final docs = await getApplicationDocumentsDirectory();
    final files = <String, String>{};
    for (final name in kBackupAllowedFiles) {
      final f = File('${docs.path}/$name');
      if (await f.exists()) {
        files[name] = await f.readAsString();
      }
    }

    // 只打包被车辆引用的图片，避免把删除车辆后残留的孤儿图一起带出去。
    final wanted = referencedImageNames(files[kBackupBikesFile]);
    final images = <String, List<int>>{};
    final imgDir = Directory('${docs.path}/$kBackupImagesDir');
    if (await imgDir.exists()) {
      await for (final entity in imgDir.list()) {
        if (entity is! File) continue;
        final name = _safeImageName(entity.path);
        if (name == null || !wanted.contains(name)) continue;
        images[name] = await entity.readAsBytes();
      }
    }

    final now = DateTime.now();
    final services = await ServiceLogStore.load();
    // 人类可读明细：同一份 zip 里多放一张 CSV，直接双击就能用表格软件看。
    // 不参与恢复判定，只作为档案 / 对账用途。
    files[kBackupReportFile] = buildGarageReportCsv(
      bikes: parseBackupBikes(files[kBackupBikesFile]),
      rides: parseBackupRides(files[kBackupRidesFile]),
      items: await MaintenanceItemStore.load(),
      services: services,
      now: now,
    );
    final bytes = buildBackupArchive(files: files, images: images, now: now);
    final out = File('${docs.path}/bike_backup_${_stamp(now)}.zip');
    await out.writeAsBytes(bytes, flush: true);
    await _pruneOldBackups(docs.path, keep: 3);

    return BackupResult(zipFile: out, entries: [
      'manifest.json',
      ...files.keys,
      ...images.keys.map((n) => '$kBackupImagesDir/$n'),
    ]);
  } finally {
    _exporting = false;
  }
}

/// 旧备份只保留最近 [keep] 份，避免每次导出都在私有目录堆积。
Future<void> _pruneOldBackups(String docsPath, {int keep = 3}) async {
  try {
    final dir = Directory(docsPath);
    final zips = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File) {
        final name = _safeImageName(entity.path) ?? '';
        if (name.startsWith('bike_backup_') && name.endsWith('.zip')) {
          zips.add(entity);
        }
      }
    }
    // 文件名含 yyyyMMdd_HHmmss，字典序即时间序；新的在前。
    zips.sort((a, b) => b.path.compareTo(a.path));
    for (final old in zips.skip(keep)) {
      try {
        await old.delete();
      } catch (_) {}
    }
  } catch (_) {
    // 清理失败不影响本次导出
  }
}

String? _safeImageName(String path) {
  final name = path.split(RegExp(r'[/\\]')).lastWhere((s) => s.isNotEmpty,
      orElse: () => '');
  if (name.isEmpty || name == '.' || name == '..') return null;
  return name;
}

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// 生成备份包并交给系统分享（微信 / 网盘 / 保存到文件均可）。
/// 分享被取消不算错误，仍视为导出成功（zip 已落盘）。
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

/// 让用户从系统文件选择器挑一个备份 zip，返回路径；取消返回 null。
Future<String?> pickBackupFile() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['zip'],
  );
  if (files.isEmpty) return null;
  return files.first.path;
}

/// 执行导入：校验体积 → 解析 → 计算合并计划 → 还原图片 → 落盘。
///
/// 全程「合并不覆盖」，绝不删本地数据、绝不覆盖已有里程。
/// 密钥文件即使被篡改塞进包里也不会被读取（parseBackupArchive 白名单保证）。
Future<ImportSummary> importBackupZip(String zipPath) async {
  final source = File(zipPath);
  if (!await source.exists()) {
    throw const BackupFormatException('备份文件不存在');
  }
  // 先查体积再读字节，避免大包直接吃满内存。
  final size = await source.length();
  if (size > kMaxBackupFileBytes) {
    throw const BackupFormatException('备份包超过 50 MB，拒绝导入');
  }

  final contents = parseBackupArchive(await source.readAsBytes());
  final docs = await getApplicationDocumentsDirectory();

  final localBikes = await BikeStore.load();
  final localRides = await RideStore.load();
  final localMaintenance = await MaintenanceStore.load();
  final localServices = await ServiceLogStore.load();
  final backupServices =
      parseBackupServiceLog(contents.files[kBackupServiceLogFile]);

  final backupRides = parseBackupRides(contents.files[kBackupRidesFile]);
  final plan = planRestore(
    localBikes: localBikes,
    backupBikes: parseBackupBikes(contents.files[kBackupBikesFile]),
    backupRides: backupRides,
    localRides: localRides,
    localMaintenance: localMaintenance,
    backupMaintenance:
        parseBackupMaintenance(contents.files[kBackupMaintenanceFile]),
    availableImages: contents.images.keys.toSet(),
    documentsPath: docs.path,
    localServiceRecords: localServices,
    backupServiceRecords: backupServices,
  );

  // 还原图片：只写计划里引用的那几张，且本地已存在同名文件就不覆盖。
  // 实际写入数才计入 ImportSummary（计划值可能因本地已有图而偏大）。
  final imgDir = Directory('${docs.path}/$kBackupImagesDir');
  final referenced = <String>{};
  for (final bike in plan.bikes) {
    final img = bike.image;
    if (img != null && img.startsWith('${docs.path}/$kBackupImagesDir/')) {
      final name = _safeImageName(img);
      if (name != null) referenced.add(name);
    }
  }
  var imagesRestored = 0;
  if (referenced.isNotEmpty) {
    if (!await imgDir.exists()) await imgDir.create(recursive: true);
    for (final name in referenced) {
      if (!contents.images.containsKey(name)) continue;
      final dest = File('${imgDir.path}/$name');
      if (await dest.exists()) continue; // 不覆盖本地已有图片
      await dest.writeAsBytes(contents.images[name]!, flush: true);
      imagesRestored++;
    }
  }

  // 落盘：车辆整表写入（含本地 + 新增），骑行/保养只补新增
  if (plan.bikesAdded > 0) {
    await BikeStore.saveAndReload(plan.bikes);
  }
  final ridesToAdd = plan.rideIndexes.map((i) => backupRides[i]).toList();
  await RideStore.mergeFrom(ridesToAdd);
  await MaintenanceStore.mergeFrom(plan.maintenance);
  // 新版保养项独立文件：旧包没有就返回空，不影响兼容。
  final itemsAdded = await MaintenanceItemStore.mergeFrom(
    parseBackupMaintenanceItems(contents.files[kBackupMaintenanceItemsFile]),
  );
  final servicesAdded = await ServiceLogStore.mergeFrom(plan.serviceRecords);

  return ImportSummary(
    bikesAdded: plan.bikesAdded,
    ridesAdded: plan.ridesAdded,
    maintenanceAdded: plan.maintenanceAdded,
    maintenanceItemsAdded: itemsAdded,
    serviceRecordsAdded: servicesAdded,
    imagesRestored: imagesRestored,
  );
}
