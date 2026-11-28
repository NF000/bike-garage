import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'web_storage.dart';

/// 一次保养 / 换件的历史记录。
///
/// 与 MaintenanceItem 的分工：
/// - MaintenanceItem 只存「当前这一轮跑了多久」，标记完成后里程清零，
///   用于计算下次到期；
/// - ServiceRecord 是**不可变历史**，每次完成都追加一条，永不被清零覆盖，
///   记录当时里程、项目、花费、备注。部件详情据此给出时间线。
///
/// 没有照片上传入口时 [photoPath] 为空；字段保留供以后接相册凭证，
/// 读写兼容旧包。
class ServiceRecord {
  /// 形如 "<bikeId>|service_<millis>"
  final String id;
  final String bikeId;

  /// 关联的保养项 id（可为空：整车保养 / 临时换件不挂具体项）
  final String itemId;

  /// 项目名快照。即使后来保养项被删 / 改名，历史仍可读。
  final String itemName;

  /// 完成时的车辆里程快照（km），用于「第 N km 做的」
  final int odoKm;

  final double costYuan;
  final String note;
  final String? photoPath;
  final int millis;

  const ServiceRecord({
    required this.id,
    required this.bikeId,
    required this.itemId,
    required this.itemName,
    required this.odoKm,
    required this.millis,
    this.costYuan = 0,
    this.note = '',
    this.photoPath,
  });

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(millis);

  static String makeId(String bikeId, int millis) =>
      '$bikeId|service_$millis';

  Map<String, dynamic> toJson() => {
        'id': id,
        'bikeId': bikeId,
        'itemId': itemId,
        'itemName': itemName,
        'odoKm': odoKm,
        'costYuan': costYuan,
        'note': note,
        'photoPath': photoPath,
        'millis': millis,
      };

  factory ServiceRecord.fromJson(Map<String, dynamic> json) {
    final bikeId = json['bikeId'] as String? ?? '';
    final savedId = json['id'] as String? ?? '';
    final millis = int.tryParse('${json['millis']}') ?? 0;
    return ServiceRecord(
      id: savedId.isEmpty ? makeId(bikeId, millis) : savedId,
      bikeId: bikeId,
      itemId: json['itemId'] as String? ?? '',
      itemName: json['itemName'] as String? ?? '保养',
      odoKm: int.tryParse('${json['odoKm']}') ?? 0,
      costYuan: double.tryParse('${json['costYuan']}') ?? 0,
      note: json['note'] as String? ?? '',
      photoPath: json['photoPath'] as String?,
      millis: millis,
    );
  }
}

/// 保养日志持久化：独立 JSON 文件，与 BikeStore / RideStore 同构
/// （原子写、坏记录隔离、Web localStorage 兼容）。
class ServiceLogStore {
  static const String _fileName = 'service_log.json';
  static const int _maxEntries = 500;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static String get webKey => 'bike_garage:$_fileName';

  static Future<String?> _readRaw() async {
    if (kIsWeb) return webStorageRead(webKey);
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  static Future<List<ServiceRecord>> load() async {
    try {
      final raw = await _readRaw();
      if (raw == null || raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final records = <ServiceRecord>[];
      final seen = <String>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          final r = ServiceRecord.fromJson(Map<String, dynamic>.from(item));
          if (r.id.isEmpty || r.bikeId.isEmpty || r.millis <= 0) continue;
          if (!seen.add(r.id)) continue;
          records.add(r);
        } catch (_) {}
      }
      records.sort((a, b) => b.millis.compareTo(a.millis));
      return records;
    } catch (_) {
      // 日志是辅助数据，坏了不该影响车库
      return [];
    }
  }

  static Future<File> _writeFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<void> _save(List<ServiceRecord> records) async {
    final raw = jsonEncode(records.map((r) => r.toJson()).toList());
    if (kIsWeb) {
      await webStorageWrite(webKey, raw);
      return;
    }
    final f = await _writeFile();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(raw);
    await tmp.rename(f.path);
  }

  static Future<void> add(ServiceRecord record) async {
    final all = await load();
    all.insert(0, record);
    if (all.length > _maxEntries) {
      all.removeRange(_maxEntries, all.length);
    }
    await _save(all);
  }

  /// 备份导入：按 id 合并不覆盖，先按时间倒序再截断。
  static Future<int> mergeFrom(List<ServiceRecord> incoming) async {
    final all = await load();
    final seen = all.map((r) => r.id).toSet();
    var added = 0;
    for (final r in incoming) {
      if (r.id.isNotEmpty && seen.add(r.id)) {
        all.add(r);
        added++;
      }
    }
    if (added == 0) return 0;
    all.sort((a, b) => b.millis.compareTo(a.millis));
    if (all.length > _maxEntries) {
      all.removeRange(_maxEntries, all.length);
    }
    await _save(all);
    return added;
  }

  // ---- 纯统计函数 ----

  static List<ServiceRecord> forBikes(
    List<ServiceRecord> records,
    Set<String> bikeIds,
  ) =>
      records.where((r) => bikeIds.contains(r.bikeId)).toList();

  static List<ServiceRecord> forBike(
    List<ServiceRecord> records,
    String bikeId,
  ) =>
      records.where((r) => r.bikeId == bikeId).toList();

  static double totalCost(List<ServiceRecord> records, [String? bikeId]) =>
      records
          .where((r) => bikeId == null || r.bikeId == bikeId)
          .fold<double>(0, (sum, r) => sum + r.costYuan);
}
