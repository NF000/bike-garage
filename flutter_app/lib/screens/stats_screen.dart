import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../ai_advice.dart';
import '../async_ui.dart';
import '../bike_placeholder.dart';
import '../cost.dart';
import '../fmt.dart';
import '../maintenance.dart';
import '../models.dart';
import '../providers.dart';
import '../ride_store.dart';
import '../service_log.dart';
import '../theme.dart';
import '../widgets/ride_advice_card.dart';

/// 车库统计页（路由：`/stats`）：车辆总览 / 骑行统计 / 类别分布 / 价格榜 / 最近骑行。
/// 数据来自 bikesProvider + ridesProvider，不再由调用方传列表、也不自己读 store。
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  Map<String, int> _categoryCount(List<Bike> bikes) {
    final map = <String, int>{};
    for (final b in bikes) {
      map[b.category] = (map[b.category] ?? 0) + 1;
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(entries);
  }

  List<Bike> _topPrice(List<Bike> bikes) {
    final sorted = [...bikes]..sort((a, b) => b.price.compareTo(a.price));
    return sorted.take(3).toList();
  }

  String _nameFor(List<Bike> bikes, String id) {
    for (final b in bikes) {
      if (b.id == id) return b.displayName;
    }
    return '已移除的车辆';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bikesAsync = ref.watch(bikesProvider);
    final ridesAsync = ref.watch(ridesProvider);
    final servicesAsync = ref.watch(serviceLogProvider);
    final itemsAsync = ref.watch(allMaintenanceItemsProvider);
    // 首屏等齐数据；写操作触发的重算保留旧值，不再整页刷成菊花。
    if (firstLoadPending([bikesAsync, ridesAsync, servicesAsync, itemsAsync])) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final bikes = bikesAsync.value ?? const <Bike>[];
    final rides = ridesAsync.value ?? const <RideEntry>[];
    final services = servicesAsync.value ?? const <ServiceRecord>[];
    final allItems = itemsAsync.value ?? const <MaintenanceItem>[];
    // 每辆车的配件投入：部件档案里记了价格的部件之和
    final partsByBike = <String, double>{};
    for (final item in allItems) {
      if (item.price <= 0) continue;
      partsByBike[item.bikeId] = (partsByBike[item.bikeId] ?? 0) + item.price;
    }
    final categoryCount = _categoryCount(bikes);
    final topPrice = _topPrice(bikes);
    final totalValue = bikes.fold<int>(0, (sum, b) => sum + b.price);
    final avg = bikes.isEmpty ? 0 : totalValue ~/ bikes.length;
    final maxCategory = categoryCount.values.isEmpty
        ? 0
        : categoryCount.values.reduce((a, b) => a > b ? a : b);
    // 口径：只统计当前车库里的车。删车后骑行日志还在，但不该继续计入累计里程。
    final garageRides =
        RideStore.forBikes(rides, bikes.map((b) => b.id).toSet());
    final recent = RideStore.recent(garageRides, limit: 6);
    final adviceSummary = RideSummary(
      totalKm: RideStore.totalKm(garageRides),
      monthKm: RideStore.monthKm(garageRides, DateTime.now()),
      rideCount: RideStore.rideCount(garageRides),
      perBike: bikes
          .map((b) => (
                name: b.displayName,
                km: RideStore.totalKm(garageRides, b.id),
              ))
          .toList(),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('车库统计')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---------- 车辆总览 ----------
          const Text('车辆总览', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          Row(
            children: [
              StatTile(label: '车辆总数', value: '${bikes.length}', unit: '辆'),
              const SizedBox(width: 8),
              StatTile(
                  label: '车库总价值', value: AppTheme.formatMoney(totalValue)),
              const SizedBox(width: 8),
              StatTile(label: '平均价格', value: AppTheme.formatMoney(avg)),
            ],
          ),
          const SizedBox(height: 12),
          // ---------- 骑行总览 ----------
          Row(
            children: [
              StatTile(
                  label: '累计骑行',
                  value: AppTheme.formatKm(RideStore.totalKm(garageRides)),
                  unit: 'km'),
              const SizedBox(width: 8),
              StatTile(
                  label: '本月骑行',
                  value: AppTheme.formatKm(
                      RideStore.monthKm(garageRides, DateTime.now())),
                  unit: 'km'),
              const SizedBox(width: 8),
              StatTile(
                  label: '骑行次数',
                  value: '${RideStore.rideCount(garageRides)}',
                  unit: '次'),
            ],
          ),
          const SizedBox(height: 12),
          // ---------- 每公里成本（含保养花费） ----------
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('每公里成本',
                    style: TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
                const SizedBox(height: 8),
                ...bikes.map((b) {
                  final parts = partsByBike[b.id] ?? 0;
                  final breakdown = costBreakdown(
                    bike: b,
                    rides: rides,
                    services: services,
                    partsYuan: parts,
                  );
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(b.displayName,
                              style: const TextStyle(
                                  fontSize: AppTheme.fsMeta,
                                  color: AppTheme.textPrimary)),
                        ),
                        Text(
                          formatCostPerKm(costPerKm(breakdown)),
                          style: AppTheme.figure(
                              size: AppTheme.fsBody, color: AppTheme.primary),
                        ),
                        const SizedBox(width: 8),
                        // 长数字（十万公里 / 大额保养费）在窄屏上会顶出去，
                        // 给个可收缩的约束，超了省略而不是溢出。
                        Flexible(
                          child: Text(
                            '骑 ${AppTheme.formatKm(breakdown.totalKm)} km · '
                            '养 ${AppTheme.formatMoney(breakdown.serviceYuan)}'
                            '${parts > 0 ? ' · 配件 ${AppTheme.formatMoney(parts)}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: AppTheme.textHint),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                if (bikes.isEmpty)
                  const Text('车库还没有车',
                      style: TextStyle(
                          fontSize: AppTheme.fsMeta,
                          color: AppTheme.textHint)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // ---------- 近 6 个月里程趋势 ----------
          const Text('里程趋势', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          _MonthlyTrendChart(months: RideStore.monthlyKm(
            rides,
            DateTime.now(),
            months: 6,
            bikeIds: bikes.map((b) => b.id).toSet(),
          )),
          const SizedBox(height: 16),
          // ---------- 骑行建议（AI / 本地兜底） ----------
          RideAdviceCard(summary: adviceSummary),
          const SizedBox(height: 16),
          // ---------- 最近骑行 ----------
          Row(
            children: [
              const Text('最近骑行', style: AppTheme.sectionTitle),
              const Spacer(),
              TextButton(
                onPressed: () => context.push('/rides'),
                child: const Text('查看全部'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('还没有骑行记录',
                  style: TextStyle(
                      fontSize: AppTheme.fsMeta,
                      color: AppTheme.textSecondary)),
            )
          else
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: recent.map((e) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.route_outlined,
                      size: 20, color: AppTheme.primary),
                  title: Text(_nameFor(bikes, e.bikeId),
                      style: const TextStyle(fontSize: AppTheme.fsMeta)),
                  subtitle: Text(
                      '${fmtTime(e.millis)}'
                      '${e.isImported ? ' · ${e.sourceLabel}' : ''}',
                      style: const TextStyle(
                          fontSize: AppTheme.fsMeta,
                          color: AppTheme.textSecondary)),
                  trailing: Text('+${AppTheme.formatKm(e.km)} km',
                      style: AppTheme.figure(
                          size: AppTheme.fsBody, color: AppTheme.primary)),
                )).toList(),
              ),
            ),
          const SizedBox(height: 16),
          // ---------- 类别分布 ----------
          const Text('类别分布', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          if (categoryCount.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('车库还没有车',
                  style: TextStyle(
                      fontSize: AppTheme.fsMeta,
                      color: AppTheme.textSecondary)),
            )
          else
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: categoryCount.entries.map((e) {
                  final ratio =
                      maxCategory == 0 ? 0.0 : e.value / maxCategory;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 96,
                            child: Text(e.key,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: AppTheme.fsMeta))),
                        Expanded(
                          child: ClipRRect(
                            borderRadius:
                                BorderRadius.circular(6),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: ratio),
                              duration: const Duration(milliseconds: 600),
                              curve: Curves.easeOutCubic,
                              builder: (ctx, v, _) =>
                                  FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: v,
                                child: Container(
                                  height: 18,
                                  color: AppTheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text('${e.value} 辆',
                            style: const TextStyle(
                                fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary)),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          const SizedBox(height: 16),
          // ---------- 价格 TOP3 ----------
          const Text('价格 TOP 3', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: topPrice.asMap().entries.map((e) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: AppTheme.primaryLight,
                    child: Text('${e.key + 1}',
                        style: const TextStyle(
                            fontSize: AppTheme.fsMeta, color: AppTheme.primary)),
                  ),
                  title: Text(e.value.displayName,
                      style: const TextStyle(
                          fontSize: AppTheme.fsBody, color: AppTheme.textPrimary)),
                  trailing: Text(
                    AppTheme.formatMoney(e.value.price),
                    style: AppTheme.figure(size: AppTheme.fsTitle),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),
          // ---------- 车辆一览 ----------
          const Text('全部车辆', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: bikes.map((b) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.rControl),
                  child: SizedBox(
                    width: 56,
                    height: 44,
                    child: BikePlaceholder(bike: b, cacheWidth: 160),
                  ),
                ),
                title: Text(b.displayName,
                    style: const TextStyle(
                        fontSize: AppTheme.fsBody, color: AppTheme.textPrimary)),
                subtitle: Text(
                    '${b.category} · ${AppTheme.formatKm(b.odometerKm)} km',
                    style: const TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
                trailing: Text(AppTheme.formatMoney(b.price),
                    style: const TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
              )).toList(),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// 近 N 个月里程柱状图（fl_chart）。
/// 只画图、不算数——数据由 RideStore.monthlyKm 纯函数算好传入，保持分层。
class _MonthlyTrendChart extends StatelessWidget {
  final List<({DateTime month, int km})> months;

  const _MonthlyTrendChart({required this.months});

  @override
  Widget build(BuildContext context) {
    final hasData = months.any((m) => m.km > 0);
    if (!hasData) {
      return AppCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text('还没有骑行记录，记一次就能看到趋势',
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary)),
          ),
        ),
      );
    }

    final maxKm = months.map((m) => m.km).reduce((a, b) => a > b ? a : b);
    final groups = months.asMap().entries.map((entry) {
      final i = entry.key;
      final m = entry.value;
      final isLast = i == months.length - 1;
      return BarChartGroupData(
        x: i,
        barRods: [
          BarChartRodData(
            toY: m.km.toDouble(),
            color: isLast ? AppTheme.primary : AppTheme.primary.withValues(alpha: 0.38),
            width: 18,
            borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.rControl)),
          ),
        ],
      );
    }).toList();

    return AppCard(
      child: SizedBox(
        height: 180,
        child: BarChart(
          BarChartData(
            maxY: maxKm * 1.15,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            barTouchData: BarTouchData(
              enabled: true,
              touchTooltipData: BarTouchTooltipData(
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final m = months[group.x];
                  return BarTooltipItem(
                    '${m.month.month}月 · ${AppTheme.formatKm(m.km)} km',
                    const TextStyle(
                        color: AppTheme.surface, fontSize: AppTheme.fsMeta),
                  );
                },
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false)),
              leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false)),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  getTitlesWidget: (value, meta) {
                    final i = value.round();
                    if (i < 0 || i >= months.length) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('${months[i].month.month}月',
                          style: const TextStyle(
                              fontSize: 11, color: AppTheme.textHint)),
                    );
                  },
                ),
              ),
            ),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            barGroups: groups,
          ),
          duration: AppTheme.motionSlow,
          curve: AppTheme.motionCurve,
        ),
      ),
    );
  }
}
