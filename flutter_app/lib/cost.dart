import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';
import 'service_log.dart';

/// 成本与到期预测——全部纯函数，不碰文件系统、不依赖 BuildContext。
///
/// 「每公里成本」口径对齐 WatchMy.bike / BikeCare：
///   (购车价 + 累计骑行花费 + 累计保养花费 − 残值) / 总里程
/// 购价与花费都是用户已经录进 App 的数据，残值默认 0（不预估二手车价），
/// 避免为了一个数字引入不可信的外部行情。
///
/// 「到期预测」用**近 3 个月真实月均里程**外推，而不是拿总里程平均：
/// 老车早期的骑行不该稀释当下的使用强度。时间轴（intervalDays）同样参与，
/// 两条轴取先到者，与 maintenanceStatus 的判定保持一致。

/// 单辆车花费分项汇总。
class CostBreakdown {
  final int purchaseYuan;
  final double rideYuan;
  final double serviceYuan;

  /// 部件投入：车上传记里记了价格的部件之和（0.8.0 起）。
  final double partsYuan;
  final double residualYuan;
  final int totalKm;

  const CostBreakdown({
    required this.purchaseYuan,
    required this.rideYuan,
    required this.serviceYuan,
    this.partsYuan = 0,
    required this.residualYuan,
    required this.totalKm,
  });

  double get totalSpend =>
      purchaseYuan + rideYuan + serviceYuan + partsYuan - residualYuan;
}

/// 汇总一辆车的全部花费（纯函数；入参都是已加载的日志）。
CostBreakdown costBreakdown({
  required Bike bike,
  required List<RideEntry> rides,
  required List<ServiceRecord> services,
  double partsYuan = 0,
  double residualYuan = 0,
}) {
  final rideCost = rides
      .where((r) => r.bikeId == bike.id)
      .fold<double>(0, (sum, r) => sum + r.costYuan);
  final serviceCost = services
      .where((s) => s.bikeId == bike.id)
      .fold<double>(0, (sum, s) => sum + s.costYuan);
  return CostBreakdown(
    purchaseYuan: bike.price > 0 ? bike.price : 0,
    rideYuan: rideCost,
    serviceYuan: serviceCost,
    partsYuan: partsYuan < 0 ? 0 : partsYuan,
    residualYuan: residualYuan < 0 ? 0 : residualYuan,
    totalKm: bike.odometerKm > 0 ? bike.odometerKm : 0,
  );
}

/// 每公里成本（元/km）。里程为 0 或净花费为负时返回 null——
/// 没有分母就不显示数字，不拿 0 冒充「免费骑」。
double? costPerKm(CostBreakdown b) {
  if (b.totalKm <= 0) return null;
  final net = b.totalSpend;
  if (net < 0) return null;
  return net / b.totalKm;
}

/// 友好展示：不足 1 元时保留两位小数，否则一位。
String formatCostPerKm(double? value) {
  if (value == null) return '—';
  if (value < 1) return '¥${value.toStringAsFixed(2)}';
  return '¥${value.toStringAsFixed(1)}';
}

/// 近 [months] 个月的平均月骑行里程（纯函数）。
/// 只数属于这辆车的记录；没有记录返回 0，调用方据此隐藏预测。
double averageMonthlyKm(
  List<RideEntry> rides,
  String bikeId,
  DateTime now, {
  int months = 3,
}) {
  if (months <= 0) return 0;
  final wholeMonths = RideStore.monthlyKm(
    rides,
    now,
    months: months,
    bikeIds: {bikeId},
  );
  final total = wholeMonths.fold<int>(0, (sum, m) => sum + m.km);
  if (total <= 0) return 0;

  // 分母取「最早有记录的那个月到现在」的跨度，而不是固定 months：
  // 新用户才骑 1 个月时若按 3 个月除，月均会被压到 1/3，预测严重偏晚。
  // 跨度上限仍为 months，避免就是把记录分摊到全部窗口。
  final firstActive = wholeMonths.firstWhere((m) => m.km > 0).month;
  final span = (now.year - firstActive.year) * 12 +
      (now.month - firstActive.month) +
      1;
  final divisor = span.clamp(1, months);
  return total / divisor;
}

/// 到期预测结果。
class DuePrediction {
  /// 预计到期日；null 表示数据不足（没有里程记录且没有时间起点）。
  final DateTime? date;

  /// 由哪条轴决定：'km' 里程 / 'days' 天数。
  final String driver;

  /// 展示用文案，如「约 12 月 20 日」；无预测时为「暂无预测」。
  final String label;

  const DuePrediction(this.date, this.driver, this.label);

  factory DuePrediction.none() =>
      const DuePrediction(null, '', '暂无预测');

  /// 由到期日生成展示文案；[labelOverride] 用于「已到期」等特殊状态。
  factory DuePrediction.of(
    DateTime date,
    String driver,
    DateTime now, {
    String? labelOverride,
  }) {
    final sameYear = date.year == now.year;
    final label = labelOverride ??
        (sameYear
            ? '约 ${date.month} 月 ${date.day} 日'
            : '约 ${date.year} 年 ${date.month} 月 ${date.day} 日');
    return DuePrediction(date, driver, label);
  }

  bool get hasPrediction => date != null;
}

/// 预测某条保养项什么时候到期。
///
/// 里程轴：剩余公里 / 月均里程 × 30 天；时间轴：intervalDays − 已过天数。
/// 两轴都可用时取先到者；已到期也返回当天的日期（UI 会显示「已到期」覆盖）。
DuePrediction predictDueDate(
  MaintenanceItem item,
  List<RideEntry> rides,
  DateTime now, {
  int months = 3,
}) =>
    predictDueDateWithRate(
      item,
      now,
      averageMonthlyKm(rides, item.bikeId, now, months: months),
    );

/// 已知月均里程时的到期预测。
/// 列表里逐项调用时用它，避免每项都重算一次月度里程（O(项数 × 骑行数)）。
DuePrediction predictDueDateWithRate(
  MaintenanceItem item,
  DateTime now,
  double monthlyKm,
) {
  final status = maintenanceStatus(item, now);
  if (status.overdue) {
    return DuePrediction.of(now, 'overdue', now, labelOverride: '已到期');
  }

  final remainingDaysFromTime = item.intervalDays > 0 && item.lastDoneAt > 0
      ? item.intervalDays -
          ((now.millisecondsSinceEpoch - item.lastDoneAt) ~/ 86400000)
      : null;

  final monthly = monthlyKm;
  final remainingKm = item.intervalKm - item.km;
  final daysFromKm = monthly > 0 && remainingKm > 0
      ? (remainingKm / monthly * 30).ceil()
      : null;

  final timeDays = remainingDaysFromTime != null && remainingDaysFromTime > 0
      ? remainingDaysFromTime
      : null;
  final kmDays = daysFromKm != null && daysFromKm > 0 ? daysFromKm : null;

  if (timeDays == null && kmDays == null) return DuePrediction.none();

  final useKm = kmDays != null && (timeDays == null || kmDays <= timeDays);
  final days = (useKm ? kmDays : timeDays)!;
  return DuePrediction.of(
    now.add(Duration(days: days)),
    useKm ? 'km' : 'days',
    now,
    labelOverride:
        useKm ? '约 $days 天后（按里程）' : '约 $days 天后',
  );
}
