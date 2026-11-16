import 'package:flutter/material.dart';

import 'bike_store.dart';
import 'models.dart';
import 'theme.dart';
import 'ride_store.dart';
import 'widget_helper.dart';

/// 「记一次骑行」：弹窗录入本次公里数 → 累加车库里程 → 记一条骑行日志
/// → 若这辆车正在桌面组件上，立即刷新组件进度条。
/// 用户取消或输入非法时返回 null，否则返回更新后的 Bike。
Future<Bike?> logRide(BuildContext context, Bike bike) async {
  final controller = TextEditingController();
  try {
    final km = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('记一次骑行'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前累计 ${bike.odometerKm} km',
                  style: const TextStyle(
                      fontSize: 13, color: AppTheme.textSecondary)),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '本次骑行 (km)',
                  suffixText: 'km',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => Navigator.pop(ctx, _parse(controller.text)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [10, 20, 30, 50]
                    .map((v) => ActionChip(
                          label: Text('$v km'),
                          onPressed: () {
                            controller.text = '$v';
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
              onPressed: () => Navigator.pop(ctx, _parse(controller.text)),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (km == null) return null;
    if (km <= 0 || km > 1000) {
      if (context.mounted) _snack(context, '请填 1–1000 之间的公里数');
      return null;
    }

    final updated = bike.copyWith(odometerKm: bike.odometerKm + km);
    await BikeStore.add(updated);
    await RideStore.add(bike.id, km);
    if (await getWidgetBikeId() == bike.id) {
      await updateBikeWidget(updated);
    }
    if (context.mounted) {
      _snack(context, '已记录 +$km km，累计 ${updated.odometerKm} km');
    }
    return updated;
  } finally {
    controller.dispose();
  }
}

int? _parse(String raw) => int.tryParse(raw.trim());

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
