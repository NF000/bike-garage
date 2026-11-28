import 'package:flutter/material.dart';

import '../fmt.dart';
import '../maintenance.dart';
import '../theme.dart';
/// 部件表单的返回值：校验通过后才有值，取消时为 null。
typedef ItemDraft = ({
  String name,
  int intervalKm,
  int intervalDays,
  double price,
  int installedAt,
  String note,
});

/// 新增 / 编辑 / 换新部件弹窗。
/// 自己持有 controller 并在 State.dispose 里释放——由调用方 `await showDialog`
/// 之后 dispose，会在退场动画期间撞上「TextEditingController used after being disposed」。
class ItemDialog extends StatefulWidget {
  final MaintenanceItem? item;

  /// true = 换新场景：标题与说明换成「新件」口径，不提示编辑已有件。
  final bool forSwap;

  const ItemDialog({super.key, this.item, this.forSwap = false});

  @override
  State<ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<ItemDialog> {
  late final _nameCtrl = TextEditingController(text: widget.item?.name ?? '');
  late final _intervalCtrl =
      TextEditingController(text: '${widget.item?.intervalKm ?? 300}');
  late final _daysCtrl =
      TextEditingController(text: '${widget.item?.intervalDays ?? 90}');
  late final _priceCtrl = TextEditingController(
    text: (widget.item?.price ?? 0) > 0
        ? (widget.item!.price).toStringAsFixed(2)
        : '',
  );
  late final _noteCtrl = TextEditingController(text: widget.item?.note ?? '');
  late final _installedCtrl = TextEditingController(
    text: (widget.item?.installedAt ?? 0) > 0
        ? fmtDay(DateTime.fromMillisecondsSinceEpoch(widget.item!.installedAt))
        : (widget.forSwap ? fmtDay(DateTime.now()) : ''),
  );
  String? _nameError;
  String? _intervalError;
  String? _daysError;
  String? _priceError;
  String? _installedError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _intervalCtrl.dispose();
    _daysCtrl.dispose();
    _priceCtrl.dispose();
    _noteCtrl.dispose();
    _installedCtrl.dispose();
    super.dispose();
  }

  /// YYYY-MM-DD → 当天 0 点毫秒；空字符串返回 0（未填写）。
  ({int millis, String? error}) _parseDay(String raw) {
    if (raw.isEmpty) return (millis: 0, error: null);
    final day = parseDay(raw);
    if (day == null) {
      return (millis: 0, error: '格式 2026-03-01，可留空');
    }
    return (millis: day.millisecondsSinceEpoch, error: null);
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final rawDays = _daysCtrl.text.trim();
    final rawPrice = _priceCtrl.text.trim();
    final interval = int.tryParse(_intervalCtrl.text.trim());
    final days = rawDays.isEmpty ? 0 : int.tryParse(rawDays);
    final price = rawPrice.isEmpty ? 0.0 : double.tryParse(rawPrice);
    final installed = _parseDay(_installedCtrl.text.trim());

    final nameErr = name.isEmpty ? '请填名称' : null;
    final intervalErr = interval == null
        ? '请填数字'
        : (interval <= 0 ? '里程阈值需大于 0' : null);
    final daysErr =
        days == null ? '请填数字' : (days < 0 ? '不能为负，0 表示只按里程' : null);
    final priceErr = price == null
        ? '请填数字，或留空'
        : (price < 0 ? '不能为负' : null);

    if (nameErr != null ||
        intervalErr != null ||
        daysErr != null ||
        priceErr != null ||
        installed.error != null) {
      setState(() {
        _nameError = nameErr;
        _intervalError = intervalErr;
        _daysError = daysErr;
        _priceError = priceErr;
        _installedError = installed.error;
      });
      return;
    }
    Navigator.pop(
      context,
      (
        name: name,
        intervalKm: interval!,
        intervalDays: days!,
        price: price!,
        installedAt: installed.millis,
        note: _noteCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.forSwap
        ? '换新部件'
        : (widget.item == null ? '新增部件' : '编辑部件');
    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: widget.item == null,
              decoration: InputDecoration(
                  labelText: '名称',
                  hintText: '如 链条 / 轮组 / 坐垫',
                  border: const OutlineInputBorder(),
                  errorText: _nameError),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _intervalCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: '里程阈值 (km)',
                        suffixText: 'km',
                        border: const OutlineInputBorder(),
                        errorText: _intervalError),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _daysCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: '时间阈值 (天)',
                        suffixText: '天',
                        border: const OutlineInputBorder(),
                        errorText: _daysError),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: '购买价 (选填)',
                        suffixText: '元',
                        border: const OutlineInputBorder(),
                        errorText: _priceError),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _installedCtrl,
                    keyboardType: TextInputType.datetime,
                    decoration: InputDecoration(
                        labelText: '安装日期 (选填)',
                        hintText: '2026-03-01',
                        border: const OutlineInputBorder(),
                        errorText: _installedError),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: '备注 (选填)',
                hintText: '型号 / 规格 / 购买渠道',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.forSwap) ...[
              const SizedBox(height: 10),
              const Text(
                '保存后：旧件退役（累计里程保留），新件从 0 开始累计，'
                '时间轴从今天重新计。',
                style: TextStyle(
                    fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            onPressed: _submit, child: Text(widget.forSwap ? '换新' : '保存')),
      ],
    );
  }
}

/// 记录停车位置弹窗。空内容保存 = 清除已记录的位置（以前这个约定只写在代码里）。
class ParkingDialog extends StatefulWidget {
  final String initial;

  const ParkingDialog({super.key, required this.initial});

  @override
  State<ParkingDialog> createState() => _ParkingDialogState();
}

class _ParkingDialogState extends State<ParkingDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('记录停车位置'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: '如 商场 B2 停车区 / 公司东门车架',
          border: OutlineInputBorder(),
          helperText: '留空保存 = 清除已记录的停车位置',
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _ctrl.text),
            child: const Text('保存')),
      ],
    );
  }
}
