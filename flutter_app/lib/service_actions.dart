import 'package:flutter/material.dart';

import 'maintenance.dart';
import 'models.dart';
import 'service_log.dart';
import 'theme.dart';

/// 「已保养 / 换件」的输入：花费与备注都选填，直接点确定就是零成本快速登记。
/// 返回 null 表示取消；不碰数据层，写入统一由 AppActions 负责。
typedef ServiceInput = ({double costYuan, String note});

Future<ServiceInput?> askServiceInput(
  BuildContext context,
  Bike bike,
  MaintenanceItem item,
) async {
  final costCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  try {
    final result = await showDialog<ServiceInput>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('登记保养'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.name} · 当前 ${bike.odometerKm} km',
              style: AppTheme.figure(
                size: AppTheme.fsMeta,
                weight: FontWeight.w400,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: costCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '本次花费 (选填)',
                suffixText: '元',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '备注 (选填)',
                hintText: '如 更换链条 / 避雨骑后上油',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '登记后会生成一条历史记录，里程与天数重新计。',
              style: TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              (
                costYuan: double.tryParse(costCtrl.text.trim()) ?? 0,
                note: noteCtrl.text.trim(),
              ),
            ),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null) return null;
    if (result.costYuan < 0 || result.costYuan > 100000) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('花费请填 0–100000 之间的数字')),
        );
      }
      return null;
    }
    return result;
  } finally {
    costCtrl.dispose();
    noteCtrl.dispose();
  }
}

/// 纯编排：先追加不可变历史，再清零当前保养项。
/// 写顺序很关键——先写日志再清零，中途失败也不会留下「已清零但无历史」的空洞。
Future<ServiceRecord> writeServiceRecord({
  required Bike bike,
  required MaintenanceItem item,
  double costYuan = 0,
  String note = '',
  DateTime? now,
}) async {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final record = ServiceRecord(
    id: ServiceRecord.makeId(bike.id, at),
    bikeId: bike.id,
    itemId: item.id,
    itemName: item.name,
    odoKm: bike.odometerKm,
    costYuan: costYuan,
    note: note,
    millis: at,
  );
  await ServiceLogStore.add(record);
  await MaintenanceItemStore.markDone(item.id, now: now);
  return record;
}
