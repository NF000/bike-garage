import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 一次骑行记录。独立于 Bike 存，避免车辆 JSON 随记录增长而变臃肿。
class RideEntry {
  final String bikeId;
  final int km;
  final int millis;

  const RideEntry({
    required this.bikeId,
    required this.km,
    required this.millis,
  });

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(millis);

  Map<String, dynamic> toJson() => {
        'bikeId': bikeId,
        'km': km,
        'millis': millis,
      };

  factory RideEntry.fromJson(Map<String, dynamic> json) => RideEntry(
        bikeId: json['bikeId'] as String? ?? '',
        km: int.tryParse('${json['km']}') ?? 0,
        millis: int.tryParse('${json['millis']}') ?? 0,
      );
}

class RideStore {
  static const String _fileName = 'ride_log.json';
  static const int _maxEntries = 500;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<List<RideEntry>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return [];
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final entries = <RideEntry>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          final e = RideEntry.fromJson(Map<String, dynamic>.from(item));
          if (e.bikeId.isEmpty || e.km <= 0 || e.millis <= 0) continue;
          entries.add(e);
        } catch (_) {}
      }
      entries.sort((a, b) => b.millis.compareTo(a.millis));
      return entries;
    } catch (_) {
      // 骑行记录是辅助数据，坏了不该影响车库
      return [];
    }
  }

  static Future<void> add(String bikeId, int km) async {
    final entries = await load();
    entries.insert(0, RideEntry(
      bikeId: bikeId,
      km: km,
      millis: DateTime.now().millisecondsSinceEpoch,
    ));
    if (entries.length > _maxEntries) {
      entries.removeRange(_maxEntries, entries.length);
    }
    await _save(entries);
  }

  static Future<void> _save(List<RideEntry> entries) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(entries.map((e) => e.toJson()).toList()));
    await tmp.rename(f.path);
  }

  /// 合并写入骑行记录（供备份导入使用）。按 (bikeId, millis, km) 去重，
  /// 已有的不重复添加。返回实际新增条数。
  static Future<int> mergeFrom(List<RideEntry> incoming) async {
    final all = await load();
    final seen = all.map((e) => '${e.bikeId}|${e.millis}|${e.km}').toSet();
    var added = 0;
    for (final e in incoming) {
      final key = '${e.bikeId}|${e.millis}|${e.km}';
      if (seen.add(key)) {
        all.add(e);
        added++;
      }
    }
    // 与 add() 共用同一条 500 条上限：导入不能把日志撑爆。
    // 先按时间倒序再截断，确保被丢弃的是最旧的记录。
    all.sort((a, b) => b.millis.compareTo(a.millis));
    if (all.length > _maxEntries) {
      all.removeRange(_maxEntries, all.length);
    }
    if (added > 0) await _save(all);
    return added;
  }

  // ---- 纯统计函数（可单测，不依赖文件系统） ----

  /// 只保留属于当前车库车辆的骑行记录（纯函数）。
  /// 删车后统计不应继续把已移除车辆的里程算进来。
  static List<RideEntry> forBikes(
    List<RideEntry> entries,
    Set<String> bikeIds,
  ) =>
      entries.where((e) => bikeIds.contains(e.bikeId)).toList();

  static int totalKm(List<RideEntry> entries, [String? bikeId]) => entries
      .where((e) => bikeId == null || e.bikeId == bikeId)
      .fold(0, (sum, e) => sum + e.km);

  static int monthKm(List<RideEntry> entries, DateTime now, [String? bikeId]) {
    // 必须同时设上界：只判断 >= 本月 1 号会把之后所有月份的记录都算进来。
    // DateTime 构造会自动把 month + 1 归一化到下一年 1 月。
    final start = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final end = DateTime(now.year, now.month + 1, 1).millisecondsSinceEpoch;
    return entries
        .where((e) =>
            e.millis >= start &&
            e.millis < end &&
            (bikeId == null || e.bikeId == bikeId))
        .fold(0, (sum, e) => sum + e.km);
  }

  static int rideCount(List<RideEntry> entries, [String? bikeId]) => entries
      .where((e) => bikeId == null || e.bikeId == bikeId)
      .length;

  static List<RideEntry> recent(List<RideEntry> entries,
          {int limit = 5, String? bikeId}) =>
      entries
          .where((e) => bikeId == null || e.bikeId == bikeId)
          .take(limit)
          .toList();
}
