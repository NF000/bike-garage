/// 骑行文件导入——IO / 插件层。
///
/// 与 backup.dart / backup_io.dart 同一套分层：解析逻辑全在 ride_import.dart
/// 的纯函数里，本文件只负责「选文件、读字节」。
library;

import 'package:file_picker/file_picker.dart';

import 'ride_import.dart';

/// 一次多选的结果：成功解析的骑行 + 无法解析的文件说明。
class RidePickResult {
  final List<ImportedRide> rides;

  /// 每条格式形如「xxx.fit：FIT 里没有找到距离数据」，可直接展示。
  final List<String> failures;

  const RidePickResult({required this.rides, this.failures = const []});
}

/// 让用户从系统文件选择器挑一个或多个 GPX / TCX / FIT 文件并解析。
///
/// 返回 null 表示用户取消；单个文件解析失败不会中断整批，
/// 失败原因收集在 [RidePickResult.failures] 里。
/// 不做扩展名过滤：有的系统选择器对自定义扩展名支持很差，
/// 格式判定统一交给 [parseRideFile]（扩展名 + 内容嗅探）。
Future<RidePickResult?> pickAndParseRideFiles() async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;

  final rides = <ImportedRide>[];
  final failures = <String>[];
  for (final file in files) {
    try {
      final size = await file.length();
      if (size != null && size > kMaxRideFileBytes) {
        failures.add('${file.name}：超过 32 MB');
        continue;
      }
      final bytes = await file.readAsBytes();
      rides.add(parseRideFile(fileName: file.name, bytes: bytes));
    } on RideImportException catch (e) {
      failures.add('${file.name}：${e.message}');
    } catch (_) {
      failures.add('${file.name}：读取失败，文件可能已被移动');
    }
  }
  return RidePickResult(rides: rides, failures: failures);
}
