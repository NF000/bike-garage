import 'package:flutter/material.dart';

import '../bike_placeholder.dart';
import '../fmt.dart';
import '../models.dart';
import '../ride_store.dart';
import '../theme.dart';

/// 车库统计页：车辆总览 / 骑行统计 / 类别分布 / 价格榜 / 最近骑行。
/// 纯 Flutter 绘制，不依赖图表库。
class StatsScreen extends StatefulWidget {
  final List<Bike> bikes;

  const StatsScreen({required this.bikes, super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<RideEntry> _rides = [];
  Map<String, int>? _categoryCountCache;
  List<Bike>? _topPriceCache;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rides = await RideStore.load();
    if (mounted) setState(() => _rides = rides);
  }

  Map<String, int> get _categoryCount {
    if (_categoryCountCache != null) return _categoryCountCache!;
    final map = <String, int>{};
    for (final b in widget.bikes) {
      map[b.category] = (map[b.category] ?? 0) + 1;
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final result = Map.fromEntries(entries);
    _categoryCountCache = result;
    return result;
  }

  List<Bike> get _topPrice {
    if (_topPriceCache != null) return _topPriceCache!;
    final sorted = [...widget.bikes]
      ..sort((a, b) => b.price.compareTo(a.price));
    final result = sorted.take(3).toList();
    _topPriceCache = result;
    return result;
  }

  String _nameFor(String id) {
    for (final b in widget.bikes) {
      if (b.id == id) return b.displayName;
    }
    return '已移除的车辆';
  }

  @override
  Widget build(BuildContext context) {
    final bikes = widget.bikes;
    final totalValue = bikes.fold<int>(0, (sum, b) => sum + b.price);
    final avg = bikes.isEmpty ? 0 : totalValue ~/ bikes.length;
    final maxCategory = _categoryCount.values.isEmpty
        ? 0
        : _categoryCount.values.reduce((a, b) => a > b ? a : b);
    // 口径：只统计当前车库里的车。删车后骑行日志还在，但不该继续计入累计里程。
    final garageRides =
        RideStore.forBikes(_rides, bikes.map((b) => b.id).toSet());
    final recent = RideStore.recent(garageRides, limit: 6);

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
              StatTile(label: '车辆总数', value: '${bikes.length}', unit: '辆',
                  icon: Icons.directions_bike_outlined),
              const SizedBox(width: 10),
              StatTile(label: '车库总价值', value: _fmtYuan(totalValue), unit: '¥',
                  icon: Icons.account_balance_wallet_outlined),
              const SizedBox(width: 10),
              StatTile(label: '平均价格', value: _fmtYuan(avg), unit: '¥',
                  icon: Icons.trending_up_outlined),
            ],
          ),
          const SizedBox(height: 12),
          // ---------- 骑行总览 ----------
          Row(
            children: [
              StatTile(label: '累计骑行',
                  value: '${RideStore.totalKm(garageRides)}', unit: 'km',
                  icon: Icons.directions_bike_outlined),
              const SizedBox(width: 10),
              StatTile(label: '本月骑行',
                  value: '${RideStore.monthKm(garageRides, DateTime.now())}',
                  unit: 'km',
                  icon: Icons.calendar_month_outlined),
              const SizedBox(width: 10),
              StatTile(label: '骑行次数',
                  value: '${RideStore.rideCount(garageRides)}', unit: '次',
                  icon: Icons.format_list_numbered_outlined),
            ],
          ),
          const SizedBox(height: 16),
          // ---------- 最近骑行 ----------
          const Text('最近骑行', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('还没有骑行记录，去车辆详情点「记一次骑行」',
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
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
                  title: Text(_nameFor(e.bikeId),
                      style: const TextStyle(fontSize: 13)),
                  subtitle: Text(fmtTime(e.millis),
                      style: const TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  trailing: Text('+${e.km} km',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primary)),
                )).toList(),
              ),
            ),
          const SizedBox(height: 16),
          // ---------- 类别分布 ----------
          const Text('类别分布', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          if (_categoryCount.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('车库还是空的，先去添加车辆吧',
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            )
          else
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _categoryCount.entries.map((e) {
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
                                style: const TextStyle(fontSize: 13))),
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
                                fontSize: 13, color: AppTheme.textSecondary)),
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
              children: _topPrice.asMap().entries.map((e) {
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: AppTheme.primaryLight,
                    child: Text('${e.key + 1}',
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.primary)),
                  ),
                  title: Text(e.value.displayName,
                      style: const TextStyle(
                          fontSize: 14, color: AppTheme.textPrimary)),
                  trailing: Text(
                    '¥${_fmtYuan(e.value.price)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: AppTheme.primary),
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
                        fontSize: 14, color: AppTheme.textPrimary)),
                subtitle: Text('${b.category} · ${b.odometerKm} km',
                    style: const TextStyle(
                        fontSize: 12, color: AppTheme.textSecondary)),
                trailing: Text('¥${_fmtYuan(b.price)}',
                    style: const TextStyle(
                        fontSize: 13, color: AppTheme.textSecondary)),
              )).toList(),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  static String _fmtYuan(int v) {
    if (v >= 10000) {
      final w = v / 10000;
      return w == w.roundToDouble()
          ? '${w.toStringAsFixed(0)} 万'
          : '${w.toStringAsFixed(1)} 万';
    }
    return '$v';
  }
}
