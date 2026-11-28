import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../async_ui.dart';
import '../fmt.dart';
import '../models.dart';
import '../providers.dart';
import '../ride_store.dart';
import '../theme.dart';

/// 骑行记录列表：全部记录 + 车辆 / 来源筛选 + 编辑 / 删除。
///
/// 删改不只是动日志：车辆总里程与该车每个保养项的「已跑公里」会按同一口径回退
/// （见 `ride_edit.dart` 的 `applyRideChange`），所以界面上会明确告诉用户会回退多少。
class RidesScreen extends ConsumerStatefulWidget {
  /// 从某辆车进来时预选该车（`/rides?bike=<id>`）。
  final String? initialBikeId;

  const RidesScreen({super.key, this.initialBikeId});

  @override
  ConsumerState<RidesScreen> createState() => _RidesScreenState();
}

enum _SourceFilter { all, manual, imported }

class _RidesScreenState extends ConsumerState<RidesScreen> {
  String? _bikeId;
  _SourceFilter _source = _SourceFilter.all;

  @override
  void initState() {
    super.initState();
    _bikeId = widget.initialBikeId;
  }

  @override
  Widget build(BuildContext context) {
    final ridesAsync = ref.watch(ridesProvider);
    final bikesAsync = ref.watch(bikesProvider);
    if (firstLoadPending([ridesAsync, bikesAsync])) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final bikes = bikesAsync.value ?? const <Bike>[];
    final allRides = ridesAsync.value ?? const <RideEntry>[];
    final names = {for (final bike in bikes) bike.id: bike.displayName};

    final filtered = allRides.where((entry) {
      if (_bikeId != null && entry.bikeId != _bikeId) return false;
      if (_source == _SourceFilter.manual && entry.isImported) return false;
      if (_source == _SourceFilter.imported && !entry.isImported) return false;
      return true;
    }).toList();
    final totalKm = filtered.fold<int>(0, (sum, e) => sum + e.km);

    return Scaffold(
      appBar: AppBar(title: const Text('骑行记录')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Text(
                  '${filtered.length} 条 · ${AppTheme.formatKm(totalKm)} km',
                  style: AppTheme.figure(
                      size: AppTheme.fsBody, color: AppTheme.textSecondary),
                ),
                const Spacer(),
                if (_bikeId != null || _source != _SourceFilter.all)
                  TextButton(
                    onPressed: () => setState(() {
                      _bikeId = null;
                      _source = _SourceFilter.all;
                    }),
                    child: const Text('清除筛选'),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _chip('全部车辆', _bikeId == null, () => setState(() => _bikeId = null)),
                for (final bike in bikes)
                  _chip(
                    bike.displayName,
                    _bikeId == bike.id,
                    () => setState(() => _bikeId = bike.id),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _smallChip('全部', _source == _SourceFilter.all,
                  () => setState(() => _source = _SourceFilter.all)),
              const SizedBox(width: 8),
              _smallChip('手动', _source == _SourceFilter.manual,
                  () => setState(() => _source = _SourceFilter.manual)),
              const SizedBox(width: 8),
              _smallChip('导入', _source == _SourceFilter.imported,
                  () => setState(() => _source = _SourceFilter.imported)),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? _empty(allRides.isEmpty)
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 16, endIndent: 16),
                    itemBuilder: (context, index) {
                      final entry = filtered[index];
                      return _RideTile(
                        entry: entry,
                        bikeName: names[entry.bikeId] ?? '已移除的车辆',
                        onEdit: () => _edit(entry, bikes),
                        onDelete: () => _confirmDelete(entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: ChoiceChip(
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );

  Widget _smallChip(String label, bool selected, VoidCallback onTap) =>
      ChoiceChip(
        label: Text(label),
        selected: selected,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
      );

  Widget _empty(bool noRecordsAtAll) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.route_outlined, size: 40, color: AppTheme.textHint),
              const SizedBox(height: 12),
              Text(
                noRecordsAtAll ? '还没有骑行记录' : '当前筛选下没有记录',
                style: const TextStyle(
                    fontSize: AppTheme.fsTitle,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                noRecordsAtAll
                    ? '在首页或详情页「记一次骑行」，或到「我的车库 → 导入骑行记录」导入码表文件'
                    : '换个车辆或来源筛选试试',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
              ),
            ],
          ),
        ),
      );

  Future<void> _edit(RideEntry entry, List<Bike> bikes) async {
    if (bikes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('先在车库添加一辆车，才能修改这条记录')),
      );
      return;
    }
    final result = await showDialog<_RideEditResult>(
      context: context,
      builder: (_) => _RideEditDialog(entry: entry, bikes: bikes),
    );
    if (result == null || !mounted) return;
    if (result.delete) {
      await _confirmDelete(entry);
      return;
    }
    final updated = result.entry;
    if (updated == null) return;
    await ref.read(appActionsProvider).updateRide(entry, updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存；车辆里程与保养项已同步调整')),
    );
  }

  Future<void> _confirmDelete(RideEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条骑行？'),
        content: Text(
          '${fmtDateTime(entry.date)} 的 ${AppTheme.formatKm(entry.km)} km 会被删除，'
          '车辆总里程与这辆车的保养项「已跑公里」各回退 '
          '${AppTheme.formatKm(entry.km)} km。此操作不可撤销。',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(appActionsProvider).deleteRide(entry);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已删除，里程已回退')),
    );
  }
}

class _RideTile extends StatelessWidget {
  final RideEntry entry;
  final String bikeName;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _RideTile({
    required this.entry,
    required this.bikeName,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      bikeName,
      fmtDateTime(entry.date),
      if (entry.costYuan > 0) AppTheme.formatMoneyExact(entry.costYuan),
      if (entry.note.isNotEmpty) entry.note,
    ].join(' · ');
    return ListTile(
      onTap: onEdit,
      title: Text(
        '${AppTheme.formatKm(entry.km)} km',
        style: AppTheme.figure(size: AppTheme.fsTitle),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(details,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary)),
          const SizedBox(height: 2),
          Text(
            entry.sourceLabel,
            style: TextStyle(
              fontSize: 11,
              color: entry.isImported ? AppTheme.primary : AppTheme.textHint,
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '编辑',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: '删除',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline, size: 18),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

/// 编辑结果：保存（带新记录）或删除。
class _RideEditResult {
  final RideEntry? entry;
  final bool delete;

  const _RideEditResult.saved(this.entry) : delete = false;
  const _RideEditResult.deleted()
      : entry = null,
        delete = true;
}

class _RideEditDialog extends StatefulWidget {
  final RideEntry entry;
  final List<Bike> bikes;

  const _RideEditDialog({required this.entry, required this.bikes});

  @override
  State<_RideEditDialog> createState() => _RideEditDialogState();
}

class _RideEditDialogState extends State<_RideEditDialog> {
  late final TextEditingController _km =
      TextEditingController(text: '${widget.entry.km}');
  late final TextEditingController _date =
      TextEditingController(text: fmtDay(widget.entry.date));
  late final TextEditingController _cost = TextEditingController(
    text: widget.entry.costYuan > 0
        ? widget.entry.costYuan.toStringAsFixed(2)
        : '',
  );
  late final TextEditingController _note =
      TextEditingController(text: widget.entry.note);
  late String _bikeId = widget.bikes
          .any((b) => b.id == widget.entry.bikeId)
      ? widget.entry.bikeId
      : widget.bikes.first.id;

  String? _kmError;
  String? _dateError;
  String? _costError;

  @override
  void dispose() {
    _km.dispose();
    _date.dispose();
    _cost.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime? _parseDay(String raw) {
    final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(raw);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final parsed = DateTime(year, month, day);
    // 2026-02-31 这类会被 DateTime 归一化，必须回头核对
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  void _save() {
    final km = int.tryParse(_km.text.trim());
    final kmError = km == null
        ? '请填数字'
        : (km <= 0 || km > 1000 ? '请填 1–1000 之间的公里数' : null);

    final day = _parseDay(_date.text.trim());
    final dateError = day == null ? '格式 2026-11-20' : null;

    final rawCost = _cost.text.trim();
    final cost = rawCost.isEmpty ? 0.0 : double.tryParse(rawCost);
    final costError = cost == null
        ? '请填数字，或留空'
        : (cost < 0 ? '不能为负' : null);

    if (kmError != null || dateError != null || costError != null) {
      setState(() {
        _kmError = kmError;
        _dateError = dateError;
        _costError = costError;
      });
      return;
    }

    // 只改日期、保留原来的时分秒，避免编辑后时间跳到 00:00
    final original = widget.entry.date;
    final millis = DateTime(day!.year, day.month, day.day, original.hour,
            original.minute, original.second)
        .millisecondsSinceEpoch;

    Navigator.pop(
      context,
      _RideEditResult.saved(widget.entry.copyWith(
        bikeId: _bikeId,
        km: km,
        millis: millis,
        costYuan: cost,
        note: _note.text.trim(),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑骑行记录'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('ride-bike-$_bikeId'),
              initialValue: _bikeId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '车辆'),
              items: widget.bikes
                  .map((bike) => DropdownMenuItem(
                        value: bike.id,
                        child: Text(bike.displayName,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (id) {
                if (id == null) return;
                setState(() => _bikeId = id);
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _km,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: '里程 (km)',
                      suffixText: 'km',
                      border: const OutlineInputBorder(),
                      errorText: _kmError,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _date,
                    keyboardType: TextInputType.datetime,
                    decoration: InputDecoration(
                      labelText: '日期',
                      hintText: '2026-11-20',
                      border: const OutlineInputBorder(),
                      errorText: _dateError,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cost,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: '花费 (选填)',
                      suffixText: '元',
                      border: const OutlineInputBorder(),
                      errorText: _costError,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _note,
                    decoration: const InputDecoration(
                      labelText: '备注 (选填)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '改里程或换车会同步调整车辆总里程与该车保养项的已跑公里。',
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, const _RideEditResult.deleted()),
          child: const Text('删除', style: TextStyle(color: AppTheme.danger)),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
