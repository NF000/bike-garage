import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'web_storage.dart';

/// 一次骑行记录。独立于 Bike 存，避免车辆 JSON 随记录增长而变臃肿。
class RideEntry {
  final String bikeId;
  final int km;
  final int millis;

  /// 本次骑行花费（元）。旧记录没有这个字段，按 0 处理。
  final double costYuan;

  /// 记录来源：'' = 手动录入；'gpx:xxxx' / 'tcx:xxxx' / 'fit:xxxx' = 文件导入。
  /// 后缀是文件内容指纹，用来防同一条骑行被重复导入。
  final String source;

  const RideEntry({
    required this.bikeId,
    required this.km,
    required this.millis,
    this.costYuan = 0,
    this.source = '',
  });

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(millis);

  bool get isImported => source.isNotEmpty;

  String get sourceLabel {
    if (source.isEmpty) return '手动录入';
    final format = source.split(':').first.toUpperCase();
    return '$format 导入';
  }

  Map<String, dynamic> toJson() => {
        'bikeId': bikeId,
        'km': km,
        'millis': millis,
        'costYuan': costYuan,
        'source': source,
      };

  factory RideEntry.fromJson(Map<String, dynamic> json) => RideEntry(
        bikeId: json['bikeId'] as String? ?? '',
        km: int.tryParse('${json['km']}') ?? 0,
        millis: int.tryParse('${json['millis']}') ?? 0,
        costYuan: double.tryParse('${json['costYuan']}') ?? 0,
        source: json['source'] as String? ?? '',
      );
}

class RideStore {
  static const String _fileName = 'ride_log.json';
  static const int _maxEntries = 500;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static String get _webKey => 'bike_garage:$_fileName';

  static Future<String?> _readRaw() async {
    if (kIsWeb) return webStorageRead(_webKey);
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  static Future<List<RideEntry>> load() async {
    try {
      final raw = await _readRaw();
      if (raw == null || raw.trim().isEmpty) return [];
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

  static Future<void> add(
    String bikeId,
    int km, {
    double costYuan = 0,
    DateTime? at,
    String source = '',
  }) async {
    final entries = await load();
    entries.insert(
        0,
        RideEntry(
          bikeId: bikeId,
          km: km,
          millis: (at ?? DateTime.now()).millisecondsSinceEpoch,
          costYuan: costYuan,
          source: source,
        ));
    if (entries.length > _maxEntries) {
      entries.removeRange(_maxEntries, entries.length);
    }
    await _save(entries);
  }

  /// 是否已经导入过同一个文件（按内容指纹判断）。纯函数，方便单测。
  static bool hasImportedSource(List<RideEntry> entries, String source) =>
      source.isNotEmpty && entries.any((e) => e.source == source);

  static Future<void> _save(List<RideEntry> entries) async {
    final raw = jsonEncode(entries.map((e) => e.toJson()).toList());
    if (kIsWeb) {
      await webStorageWrite(_webKey, raw);
      return;
    }
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(raw);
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

  /// 本月花费（元）。与 monthKm 同一时间窗，只统计当前车库车辆时用 forBikes 先过滤。
  static double monthCost(List<RideEntry> entries, DateTime now) {
    final start = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final end = DateTime(now.year, now.month + 1, 1).millisecondsSinceEpoch;
    return entries
        .where((e) => e.millis >= start && e.millis < end)
        .fold<double>(0, (sum, e) => sum + e.costYuan);
  }

  static int rideCount(List<RideEntry> entries, [String? bikeId]) =>
      entries.where((e) => bikeId == null || e.bikeId == bikeId).length;

  /// 最近 [months] 个月每月的骑行里程（纯函数，供图表使用）。
  /// 返回按时间升序的 (年月, 里程) 列表；跨年用 DateTime 归一化处理。
  /// 只统计 [bikeIds] 内的车辆，与 totalKm/monthKm 口径一致。
  static List<({DateTime month, int km})> monthlyKm(
    List<RideEntry> entries,
    DateTime now, {
    int months = 6,
    Set<String>? bikeIds,
  }) {
    final current = DateTime(now.year, now.month, 1);
    final result = <({DateTime month, int km})>[];
    for (var i = months - 1; i >= 0; i--) {
      final month = DateTime(current.year, current.month - i, 1);
      final start = month.millisecondsSinceEpoch;
      final end =
          DateTime(month.year, month.month + 1, 1).millisecondsSinceEpoch;
      final km = entries
          .where((e) =>
              e.millis >= start &&
              e.millis < end &&
              (bikeIds == null || bikeIds.contains(e.bikeId)))
          .fold<int>(0, (sum, e) => sum + e.km);
      result.add((month: month, km: km));
    }
    return result;
  }

  static List<RideEntry> recent(List<RideEntry> entries,
          {int limit = 5, String? bikeId}) =>
      entries
          .where((e) => bikeId == null || e.bikeId == bikeId)
          .take(limit)
          .toList();
}
