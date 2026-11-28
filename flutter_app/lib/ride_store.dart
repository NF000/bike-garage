import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'web_storage.dart';

/// 一次骑行记录。独立于 Bike 存，避免车辆 JSON 随记录增长而变臃肿。
class RideEntry {
  /// 稳定 id：编辑 / 删除时按它定位。旧记录没有这个字段，
  /// 加载时会用 `r-<millis>-<bikeId>` 补出来（同一份数据每次算出的值一致）。
  final String id;

  final String bikeId;
  final int km;
  final int millis;

  /// 本次骑行花费（元）。旧记录没有这个字段，按 0 处理。
  final double costYuan;

  /// 记录来源：'' = 手动录入；'gpx:xxxx' / 'tcx:xxxx' / 'fit:xxxx' = 文件导入。
  /// 后缀是文件内容指纹，用来防同一条骑行被重复导入。
  final String source;

  /// 备注（可选）：导入时留空，用户可就手补一句。
  final String note;

  const RideEntry({
    this.id = '',
    required this.bikeId,
    required this.km,
    required this.millis,
    this.costYuan = 0,
    this.source = '',
    this.note = '',
  });

  /// 实际使用的标识（老记录没有 id 时派生一个稳定值）。
  String get key => id.isNotEmpty ? id : 'r-$millis-$bikeId';

  DateTime get date => DateTime.fromMillisecondsSinceEpoch(millis);

  bool get isImported => source.isNotEmpty;

  String get sourceLabel {
    if (source.isEmpty) return '手动录入';
    final format = source.split(':').first.toUpperCase();
    return '$format 导入';
  }

  RideEntry copyWith({
    String? id,
    String? bikeId,
    int? km,
    int? millis,
    double? costYuan,
    String? source,
    String? note,
  }) =>
      RideEntry(
        id: id ?? this.id,
        bikeId: bikeId ?? this.bikeId,
        km: km ?? this.km,
        millis: millis ?? this.millis,
        costYuan: costYuan ?? this.costYuan,
        source: source ?? this.source,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'id': key,
        'bikeId': bikeId,
        'km': km,
        'millis': millis,
        'costYuan': costYuan,
        'source': source,
        'note': note,
      };

  factory RideEntry.fromJson(Map<String, dynamic> json) {
    final bikeId = json['bikeId'] as String? ?? '';
    final millis = _asInt(json['millis']);
    final rawId = json['id'] as String? ?? '';
    return RideEntry(
      id: rawId.isNotEmpty ? rawId : 'r-$millis-$bikeId',
      bikeId: bikeId,
      km: _asInt(json['km']),
      millis: millis,
      costYuan: double.tryParse('${json['costYuan']}') ?? 0,
      source: json['source'] as String? ?? '',
      note: json['note'] as String? ?? '',
    );
  }
}

/// 容错取整：旧数据里 km / millis 可能是 double 或字符串。
int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return 0;
  return int.tryParse(text) ?? double.tryParse(text)?.round() ?? 0;
}

class RideStore {
  static const String _fileName = 'ride_log.json';
  /// 日志上限。原来 500 条：一次性导入几年码表记录会把最旧的顶掉，
  /// 提到 5000 后大约够 10 年（每天一条）的记录量，文件仍在几百 KB 级别。
  static const int _maxEntries = 5000;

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
    String note = '',
  }) async {
    final entries = await load();
    final millis = (at ?? DateTime.now()).millisecondsSinceEpoch;
    entries.insert(
        0,
        RideEntry(
          id: 'r-$millis-$bikeId',
          bikeId: bikeId,
          km: km,
          millis: millis,
          costYuan: costYuan,
          source: source,
          note: note,
        ));
    if (entries.length > _maxEntries) {
      // 先排序再截断：导入的旧骑行按 at 插入到 0 号位，若直接截尾会误删
      // 一条既有的较新记录，而让这条更旧的留下来。
      entries.sort((a, b) => b.millis.compareTo(a.millis));
      entries.removeRange(_maxEntries, entries.length);
    }
    await _save(entries);
  }

  /// 按 id 替换一条记录（编辑用）。
  static Future<bool> update(RideEntry entry) async {
    final entries = await load();
    final index = entries.indexWhere((e) => e.key == entry.key);
    if (index < 0) return false;
    entries[index] = entry.copyWith(id: entry.key);
    entries.sort((a, b) => b.millis.compareTo(a.millis));
    await _save(entries);
    return true;
  }

  /// 按 id 删除一条记录。返回是否真的删掉了。
  static Future<bool> remove(String id) async {
    final entries = await load();
    final before = entries.length;
    entries.removeWhere((e) => e.key == id);
    if (entries.length == before) return false;
    await _save(entries);
    return true;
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
