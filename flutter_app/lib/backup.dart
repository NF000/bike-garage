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
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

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
