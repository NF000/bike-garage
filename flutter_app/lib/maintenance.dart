import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 自行车按里程保养规则。
/// 刻意只保留「人力自行车」真能做的项目，不套用电动车的电量/固件/三电检测。
class MaintenanceRule {
  final String key;
  final String name;
  final String tip;
  final int intervalKm;

  const MaintenanceRule({
    required this.key,
    required this.name,
    required this.tip,
    required this.intervalKm,
  });
}

const List<MaintenanceRule> kMaintenanceRules = [
  MaintenanceRule(
      key: 'chain', name: '链条清洁上油', tip: '雨天或长途后提前做', intervalKm: 200),
  MaintenanceRule(
      key: 'tire',
      name: '胎压与外胎检查',
      tip: '看磨损与扎痕，补气到侧壁建议值',
      intervalKm: 500),
  MaintenanceRule(
      key: 'brake',
      name: '刹车片 / 来令片检查',
      tip: '厚度不足、异响或制动变软就换',
      intervalKm: 1500),
  MaintenanceRule(
      key: 'cable',
      name: '变速线 / 刹车线检查',
      tip: '生锈、毛刺、手感变重及时更换',
      intervalKm: 3000),
  MaintenanceRule(
      key: 'full',
      name: '整车大保养',
      tip: '轴承、中轴、头管、轮组全面检查',
      intervalKm: 5000),
];

class MaintenanceStatus {
  final MaintenanceRule rule;
  final int odoKm;
  final int doneAtKm;

  const MaintenanceStatus({
    required this.rule,
    required this.odoKm,
    required this.doneAtKm,
  });

  /// 严格「下一个」周期点：刚做完保养时不会显示 0 km 剩余，
  /// 与里程里程碑用同一套思路，避免整除边界跳动。
  int get nextKm {
    final baseline = doneAtKm.clamp(0, odoKm);
    return baseline +
        (((odoKm - baseline) ~/ rule.intervalKm) + 1) * rule.intervalKm;
  }

  int get remaining => nextKm - odoKm;
  bool get neverDone => doneAtKm <= 0;
  bool get dueSoon => remaining <= (rule.intervalKm * 0.2).ceil();
  double get progress => 1 - (remaining / rule.intervalKm);
}

List<MaintenanceStatus> maintenanceStatuses(
  int odoKm,
  String bikeId,
  Map<String, int> lastDone,
) =>
    kMaintenanceRules
        .map((r) => MaintenanceStatus(
              rule: r,
              odoKm: odoKm < 0 ? 0 : odoKm,
              doneAtKm: lastDone['$bikeId|${r.key}'] ?? 0,
            ))
        .toList();

class MaintenanceStore {
  static const String _fileName = 'maintenance.json';

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  /// key 形如 "<bikeId>|<ruleKey>"，值是上次标记完成时的里程数。
  static Future<Map<String, int>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) =>
          MapEntry('$k', int.tryParse('$v') ?? 0));
    } catch (_) {
      return {};
    }
  }

  static Future<void> markDone(
      String bikeId, String ruleKey, int odoKm) async {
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
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(data));
    await tmp.rename(f.path);
  }
}
