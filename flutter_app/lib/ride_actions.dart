import 'package:flutter/material.dart';

import 'bike_store.dart';
import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';
import 'theme.dart';
import 'widget_helper.dart';

/// 「记一次骑行」的输入：公里必填，花费可选（没花钱就留空）。
/// 返回 null 表示用户取消；输入非法时弹窗不关闭，错误挂在对应输入框上。
typedef RideLogInput = ({int km, double costYuan});

Future<RideLogInput?> askRideKm(BuildContext context, Bike bike) =>
    showDialog<RideLogInput>(
      context: context,
      builder: (_) => _RideDialog(bike: bike),
    );

/// 弹窗自身持有 controller 与校验状态：
/// 如果由调用方 `await showDialog(...)` 之后立刻 dispose，退场动画期间
/// TextField 仍会重建并访问 controller，debug 下直接抛
/// 「A TextEditingController was used after being disposed」。
/// 交给 State.dispose 处理，时机才和组件销毁一致。
class _RideDialog extends StatefulWidget {
  final Bike bike;

  const _RideDialog({required this.bike});

  @override
  State<_RideDialog> createState() => _RideDialogState();
}

class _RideDialogState extends State<_RideDialog> {
  final _kmCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  String? _kmError;
  String? _costError;

  @override
  void dispose() {
    _kmCtrl.dispose();
    _costCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final rawKm = _kmCtrl.text.trim();
    final rawCost = _costCtrl.text.trim();
    final km = int.tryParse(rawKm);
    final cost = rawCost.isEmpty ? 0.0 : double.tryParse(rawCost);
    final kmErr = rawKm.isEmpty
        ? '请填本次骑行公里数'
        : (km == null
            ? '只能填整数公里，12.5 请记 12 或 13'
            : (km <= 0 || km > 1000 ? '请填 1–1000 之间的公里数' : null));
    final costErr = cost == null
        ? '请填数字，或留空'
        : (cost < 0 || cost > 100000 ? '花费请填 0–100000 之间' : null);
    if (kmErr != null || costErr != null) {
      setState(() {
        _kmError = kmErr;
        _costError = costErr;
      });
      return;
    }
    Navigator.pop(context, (km: km!, costYuan: cost!));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('记一次骑行'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('当前累计 ${AppTheme.formatKm(widget.bike.odometerKm)} km',
              style: AppTheme.figure(
                  size: AppTheme.fsMeta,
                  weight: FontWeight.w400,
                  color: AppTheme.textSecondary)),
          const SizedBox(height: 10),
          TextField(
            controller: _kmCtrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '本次骑行 (km)',
              suffixText: 'km',
              border: const OutlineInputBorder(),
              errorText: _kmError,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _costCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '本次花费 (选填)',
              suffixText: '元',
              border: const OutlineInputBorder(),
              errorText: _costError,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: AppTheme.spaceControl,
            children: [10, 20, 30, 50]
                .map((v) => ActionChip(
                      label: Text('$v km'),
                      onPressed: () => setState(() {
                        _kmCtrl.text = '$v';
                        _kmError = null;
                      }),
                    ))
                .toList(),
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

/// 记骑行成功后的统一提示文案（三个页面共用，避免三份各写一遍再各自漂移）。
String rideLoggedMessage(int km, Bike updated, double costYuan) =>
    '已记录 +${AppTheme.formatKm(km)} km，'
    '累计 ${AppTheme.formatKm(updated.odometerKm)} km'
    '${costYuan > 0 ? ' · ${AppTheme.formatMoneyExact(costYuan)}' : ''}';

/// 纯编排：累加车辆里程 → 记骑行日志 → 里程摊到这辆车所有保养项 →
/// 若这辆车正在桌面组件上，刷新组件（含下次保养提醒）。
/// 不依赖 BuildContext，便于单测；响应式刷新由调用方 AppActions 统一 bump。
///
/// [at] / [source] / [note] 供文件导入与批量导入使用：把骑行日期还原成文件里的日期，
/// 带上文件指纹便于去重与展示，备注可直接落到日志里。
/// [refreshWidget] 批量导入时置 false，逐条渲染组件图太慢，调用方在最后刷一次。
Future<Bike> recordRide(
  Bike bike,
  int km, {
  double costYuan = 0,
  DateTime? at,
  String source = '',
  String note = '',
  bool refreshWidget = true,
}) async {
  final updated = bike.copyWith(odometerKm: bike.odometerKm + km);
  await BikeStore.add(updated);
  await RideStore.add(
    bike.id,
    km,
    costYuan: costYuan,
    at: at,
    source: source,
    note: note,
  );
  await MaintenanceItemStore.addKmForBike(
    bike.id,
    km,
    bikeOdoKm: updated.odometerKm,
  );
  if (refreshWidget && await getWidgetBikeId() == bike.id) {
    await updateBikeWidget(updated);
  }
  return updated;
}
