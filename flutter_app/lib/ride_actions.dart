import 'package:flutter/material.dart';

import 'bike_store.dart';
import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';
import 'theme.dart';
import 'widget_helper.dart';

/// 「记一次骑行」的输入：公里必填，花费可选（没花钱就留空）。
/// 返回 null 表示用户取消或输入非法；不碰数据层，写入统一由 AppActions 负责。
typedef RideLogInput = ({int km, double costYuan});

Future<RideLogInput?> askRideKm(BuildContext context, Bike bike) async {
  final kmCtrl = TextEditingController();
  final costCtrl = TextEditingController();
  try {
    final result = await showDialog<RideLogInput>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('记一次骑行'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前累计 ${bike.odometerKm} km',
                  style: AppTheme.figure(
                      size: AppTheme.fsMeta,
                      weight: FontWeight.w400,
                      color: AppTheme.textSecondary)),
              const SizedBox(height: 10),
              TextField(
                controller: kmCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '本次骑行 (km)',
                  suffixText: 'km',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => Navigator.pop(
                    ctx, _parse(kmCtrl.text, costCtrl.text)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: costCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: '本次花费 (选填)',
                  suffixText: '元',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: AppTheme.spaceControl,
                children: [10, 20, 30, 50]
                    .map((v) => ActionChip(
                          label: Text('$v km'),
                          onPressed: () {
                            kmCtrl.text = '$v';
                            setDialogState(() {});
                          },
                        ))
                    .toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, _parse(kmCtrl.text, costCtrl.text)),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (result == null) return null;
    if (result.km <= 0 || result.km > 1000) {
      if (context.mounted) _snack(context, '请填 1–1000 之间的公里数');
      return null;
    }
    if (result.costYuan < 0 || result.costYuan > 100000) {
      if (context.mounted) _snack(context, '花费请填 0–100000 之间的数字');
      return null;
    }
    return result;
  } finally {
    kmCtrl.dispose();
    costCtrl.dispose();
  }
}

RideLogInput? _parse(String rawKm, String rawCost) {
  final km = int.tryParse(rawKm.trim());
  if (km == null) return null;
  final costText = rawCost.trim();
  final cost = costText.isEmpty
      ? 0.0
      : (double.tryParse(costText) ?? 0.0);
  return (km: km, costYuan: cost);
}

/// 纯编排：累加车辆里程 → 记骑行日志 → 里程摊到这辆车所有保养项 →
/// 若这辆车正在桌面组件上，刷新组件（含下次保养提醒）。
/// 不依赖 BuildContext，便于单测；响应式刷新由调用方 AppActions 统一 bump。
Future<Bike> recordRide(
  Bike bike,
  int km, {
  double costYuan = 0,
}) async {
  final updated = bike.copyWith(odometerKm: bike.odometerKm + km);
  await BikeStore.add(updated);
  await RideStore.add(bike.id, km, costYuan: costYuan);
  await MaintenanceItemStore.addKmForBike(
    bike.id,
    km,
    bikeOdoKm: updated.odometerKm,
  );
  if (await getWidgetBikeId() == bike.id) {
    await updateBikeWidget(updated);
  }
  return updated;
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
