import 'maintenance.dart';
import 'models.dart';

/// 一条待发的保养通知（纯数据，不含插件调用）。
/// [id] 是通知栏稳定 id：按车取 id 的哈希，保证同一辆车的新提醒覆盖旧的。
class MaintenanceNotice {
  final int id;
  final String title;
  final String body;

  /// 去重指纹：同一天 + 同一组到期项只提醒一次，避免后台任务反复触发打扰。
  final String fingerprint;

  const MaintenanceNotice({
    required this.id,
    required this.title,
    required this.body,
    required this.fingerprint,
  });
}

/// 稳定哈希：同一字符串每次运行得到相同 int（Dart 的 String.hashCode 不保证跨进程稳定，
/// 这里自己算，避免通知 id 在重启后漂移导致旧通知清不掉）。
int stableHash(String text) {
  var h = 0;
  for (final code in text.codeUnits) {
    h = ((h << 5) - h + code) & 0x7fffffff;
  }
  return h;
}

/// 纯函数：把到期 / 临近的保养项聚合成「每辆车一条」的通知。
///
/// - 只提醒时间轴或里程轴任一进入「临近 / 到期」的项，正常项不打扰；
/// - 每辆车最多一条，正文列最多 3 项，其余用「等 N 项」概括；
/// - [now] 显式传入，后台任务与测试共用同一套判定。
List<MaintenanceNotice> buildMaintenanceNotices(
  List<Bike> bikes,
  List<MaintenanceItem> items, {
  required DateTime now,
}) {
  // 每项只算一次状态：原来一个 item 会被 maintenanceStatus 算 4~6 次，
  // 后台任务里项数一多就是纯浪费。
  final statuses = <String, MaintenanceStatus>{
    for (final item in items) item.id: maintenanceStatus(item, now),
  };

  final notices = <MaintenanceNotice>[];
  for (final bike in bikes) {
    final due = <MaintenanceItem>[];
    for (final item in items) {
      if (item.bikeId != bike.id) continue;
      // 已退役的件不在车上，不该再提醒（与 nextMaintenanceDue /
      // pendingMaintenanceCount 的口径保持一致）
      if (item.retired) continue;
      final st = statuses[item.id]!;
      if (st.overdue || st.dueSoon) due.add(item);
    }
    if (due.isEmpty) continue;

    due.sort((a, b) {
      final rankA = statuses[a.id]!.overdue ? 1 : 0;
      final rankB = statuses[b.id]!.overdue ? 1 : 0;
      return rankB.compareTo(rankA);
    });

    final overdueCount =
        due.where((it) => statuses[it.id]!.overdue).length;
    final title = overdueCount > 0
        ? '${bike.displayName} · $overdueCount 项保养到期'
        : '${bike.displayName} · ${due.length} 项保养临近';
    final shown =
        due.take(3).map((it) => '${it.name} ${statuses[it.id]!.hint}').join('；');
    final rest = due.length - 3;
    final body = rest > 0 ? '$shown；等 ${due.length} 项' : shown;

    // 指纹含「哪几项 + 各自状态 + 日期」：状态变化（做了保养 / 新增到期）会重新提醒，
    // 同一天同一状态重复检查则跳过。
    final dayKey = '${now.year}-${now.month}-${now.day}';
    final signature = due
        .map((it) => '${it.id}:${statuses[it.id]!.state}')
        .toList()
      ..sort();
    notices.add(MaintenanceNotice(
      id: stableHash('maintenance|${bike.id}'),
      title: title,
      body: body,
      fingerprint: '$dayKey|${signature.join(',')}',
    ));
  }
  return notices;
}

/// 纯函数：给定上次已提醒的指纹集合与本次候选，算出真正需要发出的通知。
/// [alreadySent] 为今天已发过的 fingerprint 集合（跨天由调用方清空）。
List<MaintenanceNotice> filterNotices(
  List<MaintenanceNotice> candidates,
  Set<String> alreadySent,
) =>
    candidates.where((n) => !alreadySent.contains(n.fingerprint)).toList();
