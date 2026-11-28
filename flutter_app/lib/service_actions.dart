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
) =>
    showDialog<ServiceInput>(
      context: context,
      builder: (_) => _ServiceInputDialog(bike: bike, item: item),
    );

/// 弹窗自己持有 controller：由调用方在 `await showDialog` 后 dispose 会在
/// 退场动画期间触发「used after being disposed」（与记骑行弹窗同源问题）。
class _ServiceInputDialog extends StatefulWidget {
  final Bike bike;
  final MaintenanceItem item;

  const _ServiceInputDialog({required this.bike, required this.item});

  @override
  State<_ServiceInputDialog> createState() => _ServiceInputDialogState();
}

class _ServiceInputDialogState extends State<_ServiceInputDialog> {
  final _costCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _costError;

  @override
  void dispose() {
    _costCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _costCtrl.text.trim();
    final cost = raw.isEmpty ? 0.0 : double.tryParse(raw);
    final err = cost == null
        ? '请填数字，或留空'
        : (cost < 0 || cost > 100000 ? '花费请填 0–100000 之间' : null);
    if (err != null) {
      setState(() => _costError = err);
      return;
    }
    Navigator.pop(
      context,
      (costYuan: cost!, note: _noteCtrl.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: const Text('登记保养'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${item.name} · 当前 ${AppTheme.formatKm(widget.bike.odometerKm)} km',
            style: AppTheme.figure(
              size: AppTheme.fsMeta,
              weight: FontWeight.w400,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _costCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '本次花费 (选填)',
              suffixText: '元',
              border: const OutlineInputBorder(),
              errorText: _costError,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _noteCtrl,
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
            style: TextStyle(fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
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
