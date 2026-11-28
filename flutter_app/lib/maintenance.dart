import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'web_storage.dart';

/// 自行车保养规则模板。刻意只保留「人力自行车」真能做的项目，
/// 不套用电动车的电量 / 固件 / 三电检测。
class MaintenanceRule {
  final String key;
  final String name;
  final String tip;
  final int intervalKm;

  /// 时间轴阈值（天）。超过这个天数没保养也算到期，覆盖「车放着不骑也老化」。
  final int intervalDays;

  const MaintenanceRule({
    required this.key,
    required this.name,
    required this.tip,
    required this.intervalKm,
    required this.intervalDays,
  });
}

const List<MaintenanceRule> kMaintenanceRules = [
  MaintenanceRule(
      key: 'chain',
      name: '链条清洁上油',
      tip: '雨天或长途后提前做',
      intervalKm: 200,
      intervalDays: 90),
  MaintenanceRule(
      key: 'tire',
      name: '胎压与外胎检查',
      tip: '看磨损与扎痕，补气到侧壁建议值',
      intervalKm: 500,
      intervalDays: 30),
  MaintenanceRule(
      key: 'brake',
      name: '刹车片 / 来令片检查',
      tip: '厚度不足、异响或制动变软就换',
      intervalKm: 1500,
      intervalDays: 180),
  MaintenanceRule(
      key: 'cable',
      name: '变速线 / 刹车线检查',
      tip: '生锈、毛刺、手感变重及时更换',
      intervalKm: 3000,
      intervalDays: 365),
  MaintenanceRule(
      key: 'full',
      name: '整车大保养',
      tip: '轴承、中轴、头管、轮组全面检查',
      intervalKm: 5000,
      intervalDays: 365),
];

/// 某辆车上的一个保养项。
/// 每条项目有自己的「已跑公里」与「下次阈值」，记一次骑行时里程会摊到所有项目上。
class MaintenanceItem {
  /// 形如 "<bikeId>|<ruleKey>"，自定义项目用 "<bikeId>|custom_<millis>"。
  final String id;
  final String bikeId;
  final String name;
  final String tip;
  final int intervalKm;

  /// 时间轴阈值（天）。0 表示只按里程提醒；>0 时天数先到也算到期。
  final int intervalDays;

  /// 本项目开始计时的时间（毫秒）。标记「已保养」时重置为当下。
  /// 0 表示没有时间起点（旧数据 / 纯里程项），此时时间轴不参与判定。
  final int lastDoneAt;

  /// 自上次标记完成以来，这个项目累计跑过的公里数。可以为负？不允许，见 copyWith。
  final int km;

  const MaintenanceItem({
    required this.id,
    required this.bikeId,
    required this.name,
    required this.tip,
    required this.intervalKm,
    required this.km,
    this.intervalDays = 0,
    this.lastDoneAt = 0,
  });

  /// 距下次保养的公里数。0 表示刚好到期，负数表示已经超期。
  int get remaining => intervalKm - km;

  /// UI 展示用：超期后不再显示负里程，统一显示 0 + 「已到期」。
  int get remainingDisplay => remaining > 0 ? remaining : 0;

  bool get neverDone => km <= 0;

  // 状态 getter 以「当下」为基准，供 UI / 组件直接读取。
  // 需要确定性结果时（测试 / 后台通知）用 maintenanceStatus(it, now) 纯函数。
  MaintenanceStatus statusNow() => maintenanceStatus(this, DateTime.now());
  bool get overdue => statusNow().overdue;
  bool get dueSoon => statusNow().dueSoon;
  String get state => statusNow().state;
  double get progress => statusNow().progress;

  MaintenanceItem copyWith({
    String? name,
    String? tip,
    int? intervalKm,
    int? intervalDays,
    int? lastDoneAt,
    int? km,
  }) =>
      MaintenanceItem(
        id: id,
        bikeId: bikeId,
        name: name ?? this.name,
        tip: tip ?? this.tip,
        intervalKm: intervalKm ?? this.intervalKm,
        intervalDays: intervalDays ?? this.intervalDays,
        lastDoneAt: lastDoneAt ?? this.lastDoneAt,
        km: km ?? this.km,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'bikeId': bikeId,
        'name': name,
        'tip': tip,
        'intervalKm': intervalKm,
        'intervalDays': intervalDays,
        'lastDoneAt': lastDoneAt,
        'km': km,
      };

  factory MaintenanceItem.fromJson(Map<String, dynamic> json) {
    final bikeId = json['bikeId'] as String? ?? '';
    final id = json['id'] as String? ?? '';
    final finalId = id.isEmpty ? '$bikeId|${json['name'] ?? 'custom'}' : id;
    // 升级迁移：旧包没有 intervalDays 时按规则 key 补模板时间阈值，
    // 并从当下开始计时——否则老用户升级后时间轴永远不触发。
    final savedDays = json['intervalDays'];
    final template = kMaintenanceRules.firstWhere(
      (r) => finalId.endsWith('|${r.key}'),
      orElse: () => const MaintenanceRule(
          key: '', name: '', tip: '', intervalKm: 0, intervalDays: 0),
    );
    final intervalDays = savedDays == null
        ? template.intervalDays
        : (int.tryParse('$savedDays') ?? 0);
    final savedAt = json['lastDoneAt'];
    final lastDoneAt = savedAt == null
        ? (intervalDays > 0 ? DateTime.now().millisecondsSinceEpoch : 0)
        : (int.tryParse('$savedAt') ?? 0);
    return MaintenanceItem(
      id: finalId,
      bikeId: bikeId,
      name: json['name'] as String? ?? '自定义保养项',
      tip: json['tip'] as String? ?? '',
      intervalKm: int.tryParse('${json['intervalKm']}') ?? 200,
      intervalDays: intervalDays,
      lastDoneAt: lastDoneAt,
      km: int.tryParse('${json['km']}') ?? 0,
    );
  }
}

/// 双周期判定结果。里程轴与时间轴「谁先到算谁」。
class MaintenanceStatus {
  final bool overdue;
  final bool dueSoon;
  final double progress;
  final int remainingDays;
  final String hint;

  const MaintenanceStatus({
    required this.overdue,
    required this.dueSoon,
    required this.progress,
    required this.remainingDays,
    required this.hint,
  });

  String get state => overdue ? 'overdue' : (dueSoon ? 'soon' : 'ok');
}

/// 纯函数：给定保养项与「现在」，算里程 / 时间两条轴的合并状态。
/// 时间轴只在 [it.intervalDays] > 0 且 [it.lastDoneAt] > 0 时参与。
MaintenanceStatus maintenanceStatus(MaintenanceItem it, DateTime now) {
  final kmConfigured = it.intervalKm > 0;
  final kmProgress =
      kmConfigured ? (it.km / it.intervalKm).clamp(0.0, 1.0).toDouble() : 0.0;
  final kmOverdue = kmConfigured && it.km >= it.intervalKm;
  final kmSoon = !kmOverdue &&
      it.remaining > 0 &&
      it.remaining <= (it.intervalKm == 1 ? 1 : (it.intervalKm * 0.2).ceil());

  final timeConfigured = it.intervalDays > 0 && it.lastDoneAt > 0;
  final elapsedDays = timeConfigured
      ? (now.millisecondsSinceEpoch - it.lastDoneAt) ~/ 86400000
      : 0;
  final remainingDays = timeConfigured ? it.intervalDays - elapsedDays : 0;
  final dayProgress = timeConfigured
      ? (elapsedDays / it.intervalDays).clamp(0.0, 1.0).toDouble()
      : 0.0;
  final dayOverdue = timeConfigured && elapsedDays >= it.intervalDays;
  final daySoon = !dayOverdue &&
      remainingDays > 0 &&
      remainingDays <=
          (it.intervalDays == 1 ? 1 : (it.intervalDays * 0.2).ceil());

  final overdue = kmOverdue || dayOverdue;
  final dueSoon = !overdue && (kmSoon || daySoon);

  // 谁先到算谁：进度更大的那根轴决定刻度与提示文案。
  final dayWins = dayProgress > kmProgress;
  final progress = (dayWins ? dayProgress : kmProgress).clamp(0.0, 1.0);
  final hint = overdue
      ? '已到期'
      : dayWins
          ? '剩 $remainingDays 天'
          : '剩 ${it.remainingDisplay} km';

  return MaintenanceStatus(
    overdue: overdue,
    dueSoon: dueSoon,
    progress: progress,
    remainingDays: remainingDays,
    hint: hint,
  );
}

/// 为一辆车生成默认保养项。旧版数据只存了「上次完成里程」，
/// 这里把它折算成每条项目的已跑公里，避免升级后提醒丢掉。
List<MaintenanceItem> defaultMaintenanceItems(
  String bikeId, {
  Map<String, int>? legacyLastDone,
  int bikeOdoKm = 0,
}) {
  final odo = bikeOdoKm < 0 ? 0 : bikeOdoKm;
  return kMaintenanceRules
      .map((r) => MaintenanceItem(
            id: '$bikeId|${r.key}',
            bikeId: bikeId,
            name: r.name,
            tip: r.tip,
            intervalKm: r.intervalKm,
            intervalDays: r.intervalDays,
            lastDoneAt: 0,
            km: (() {
              final done = legacyLastDone?['$bikeId|${r.key}'];
              if (done == null) return 0;
              final k = odo - done;
              return k < 0 ? 0 : k;
            })(),
          ))
      .toList();
}

/// 记一次骑行：只给这辆车的项目摊里程（纯函数，便于单测）。
List<MaintenanceItem> addRideKmToItems(
  List<MaintenanceItem> items,
  String bikeId,
  int km,
) {
  if (km <= 0) return items;
  return items
      .map((it) => it.bikeId == bikeId
          ? it.copyWith(km: (it.km + km).clamp(0, 1 << 30).toInt())
          : it)
      .toList();
}

/// 最该做的那一条：按双轴进度排序，已到期优先、进度越满越靠前。
/// [now] 显式传入便于测试与后台任务复用同一套判定。
MaintenanceItem? nextMaintenanceDue(
  List<MaintenanceItem> items, {
  DateTime? now,
}) {
  if (items.isEmpty) return null;
  final at = now ?? DateTime.now();
  final sorted = [...items]..sort((a, b) {
      final sa = maintenanceStatus(a, at);
      final sb = maintenanceStatus(b, at);
      final rankA = sa.overdue ? 2 : (sa.dueSoon ? 1 : 0);
      final rankB = sb.overdue ? 2 : (sb.dueSoon ? 1 : 0);
      final byRank = rankB.compareTo(rankA);
      return byRank != 0 ? byRank : sb.progress.compareTo(sa.progress);
    });
  return sorted.first;
}

/// 待保养条数：已到期 + 临近（里程或时间任一进入最后 20%）。
int pendingMaintenanceCount(
  List<MaintenanceItem> items, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return items.where((it) {
    final st = maintenanceStatus(it, at);
    return st.overdue || st.dueSoon;
  }).length;
}

/// 新版保养项持久化（独立文件，旧 maintenance.json 原样保留供备份导入兼容）。
class MaintenanceItemStore {
  static const String _fileName = 'maintenance_items.json';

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

  static Future<List<MaintenanceItem>> load() async {
    try {
      final raw = await _readRaw();
      if (raw == null || raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <MaintenanceItem>[];
      final seen = <String>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          final parsed =
              MaintenanceItem.fromJson(Map<String, dynamic>.from(item));
          if (parsed.id.isEmpty || !seen.add(parsed.id)) continue;
          result.add(parsed);
        } catch (_) {}
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  static Future<List<MaintenanceItem>> loadForBike(String bikeId) async {
    final all = await load();
    return all.where((it) => it.bikeId == bikeId).toList();
  }

  /// 补齐某辆车的默认项目；已有项目不会覆盖用户改过的阈值/里程。
  ///
  /// 只返回**这辆车**的项目。早期实现返回全量列表，导致详情页把别的车的
  /// 保养项也一起渲染出来（多车用户每辆车都看到全部项目）。
  static Future<List<MaintenanceItem>> ensureForBike(
    String bikeId, {
    int bikeOdoKm = 0,
  }) async {
    final all = await load();
    final mine = all.where((it) => it.bikeId == bikeId).toList();
    if (mine.isNotEmpty) return mine;
    final legacy = await MaintenanceStore.load();
    final defaults = defaultMaintenanceItems(
      bikeId,
      legacyLastDone: legacy,
      bikeOdoKm: bikeOdoKm,
    );
    await _save([...all, ...defaults]);
    return defaults;
  }

  static Future<void> _save(List<MaintenanceItem> items) async {
    final raw = jsonEncode(items.map((i) => i.toJson()).toList());
    if (kIsWeb) {
      await webStorageWrite(_webKey, raw);
      return;
    }
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(raw);
    await tmp.rename(f.path);
  }

  /// 标记完成：里程清零、时间轴重置到当下，两条周期都从头计。
  static Future<void> markDone(String itemId, {DateTime? now}) async {
    final all = await load();
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final updated = all
        .map((it) => it.id == itemId ? it.copyWith(km: 0, lastDoneAt: at) : it)
        .toList();
    await _save(updated);
  }

  /// 记一次骑行后摊里程。没有项目时先补齐模板，再对**全量**项目落盘
  /// （ensureForBike 现在只返回本车的项，直接 _save 会把别车的项写没）。
  static Future<void> addKmForBike(
    String bikeId,
    int km, {
    int bikeOdoKm = 0,
  }) async {
    await ensureForBike(bikeId, bikeOdoKm: bikeOdoKm);
    final all = await load();
    await _save(addRideKmToItems(all, bikeId, km));
  }

  /// 全量写回（供「删改骑行后回退里程」这类批量调整使用）。
  static Future<void> saveAll(List<MaintenanceItem> items) => _save(items);

  static Future<void> upsert(MaintenanceItem item) async {
    final all = await load();
    final index = all.indexWhere((it) => it.id == item.id);
    if (index < 0) {
      all.add(item);
    } else {
      all[index] = item;
    }
    await _save(all);
  }

  static Future<void> remove(String itemId) async {
    final all = await load();
    await _save(all.where((it) => it.id != itemId).toList());
  }

  /// 备份导入：按 id 合并不覆盖，返回新增条数。
  static Future<int> mergeFrom(List<MaintenanceItem> incoming) async {
    final all = await load();
    final seen = all.map((it) => it.id).toSet();
    var added = 0;
    for (final item in incoming) {
      if (item.id.isNotEmpty && seen.add(item.id)) {
        all.add(item);
        added++;
      }
    }
    if (added > 0) await _save(all);
    return added;
  }
}

/// 旧版「上次完成里程」记录，保留给备份导入 / 升级迁移使用。
class MaintenanceStore {
  static const String _fileName = 'maintenance.json';

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  /// key 形如 "<bikeId>|<ruleKey>"，值是上次标记完成时的里程数。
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

  static Future<Map<String, int>> load() async {
    try {
      final raw = await _readRaw();
      if (raw == null || raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry('$k', int.tryParse('$v') ?? 0));
    } catch (_) {
      return {};
    }
  }

  static Future<void> markDone(String bikeId, String ruleKey, int odoKm) async {
    final data = await load();
    data['$bikeId|$ruleKey'] = odoKm;
    await _save(data);
  }

  /// 合并保养记录（供备份导入使用）：本地已有 key 保留本地值（不覆盖），
  /// 只补进本地没有的条目。返回实际新增条数。
  static Future<int> mergeFrom(Map<String, int> incoming) async {
    final data = await load();
    var added = 0;
    for (final entry in incoming.entries) {
      if (!data.containsKey(entry.key)) {
        data[entry.key] = entry.value;
        added++;
      }
    }
    if (added > 0) await _save(data);
    return added;
  }

  static Future<void> _save(Map<String, int> data) async {
    final raw = jsonEncode(data);
    if (kIsWeb) {
      await webStorageWrite(_webKey, raw);
      return;
    }
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(raw);
    await tmp.rename(f.path);
  }
}
