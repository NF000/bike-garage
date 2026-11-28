/// 骑行文件导入——IO / 插件层。
///
/// 与 backup.dart / backup_io.dart 同一套分层：解析逻辑全在 ride_import.dart
/// 的纯函数里，本文件只负责「选文件、读字节」。
library;

import 'package:file_picker/file_picker.dart';

import 'ride_import.dart';

/// 让用户从系统文件选择器挑一个 GPX / TCX / FIT 文件并解析。
///
/// 返回 null 表示用户取消；解析失败抛 [RideImportException]（文案可直接展示）。
/// 不做扩展名过滤：有的系统文件选择器对自定义扩展名支持很差，
/// 格式判定统一交给 [parseRideFile]（扩展名 + 内容嗅探）。
Future<ImportedRide?> pickAndParseRideFile() async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;
  final file = files.first;

  final size = await file.length();
  if (size != null && size > kMaxRideFileBytes) {
    throw const RideImportException('文件超过 32 MB，暂不支持导入');
  }
  final bytes = await file.readAsBytes();
  return parseRideFile(fileName: file.name, bytes: bytes);
}
