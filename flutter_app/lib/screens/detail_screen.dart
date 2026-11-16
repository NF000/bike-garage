import 'package:flutter/material.dart';

import '../bike_placeholder.dart';
import '../bike_store.dart';
import '../fmt.dart';
import '../local_data.dart';
import '../maintenance.dart';
import '../models.dart';
import '../ride_actions.dart';
import '../ride_store.dart';
import '../theme.dart';
import '../widget_helper.dart';
import 'add_bike_screen.dart';

/// 车辆详情。
/// 是否在车库是**运行时状态**（同一辆车既可能从内置目录打开，也可能从车库打开），
/// 不能只看 bike.isCustom，否则加入/移除后按钮文案不会更新。
class DetailScreen extends StatefulWidget {
  final Bike bike;

  /// 车库数据变化后通知列表刷新（加入/移出车库时调用）
  final VoidCallback? onChanged;

  const DetailScreen({super.key, required this.bike, this.onChanged});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  /// 展示用车库里的版本（含用户录入的位置/里程/图片），没有则回退传入的目录车
  late Bike _bike;
  bool _inGarage = false;
  bool _checking = true;
  Map<String, int> _lastDone = {};
  List<RideEntry> _rides = [];

  @override
  void initState() {
    super.initState();
    // widget 由框架在 createState 之后才注入，不能在字段初始化器里读
    _bike = widget.bike;
    _reload();
  }

  Future<void> _reload() async {
    final bikes = await BikeStore.load();
    Bike? mine;
    for (final b in bikes) {
      if (b.id == widget.bike.id) {
        mine = b;
        break;
      }
    }
    final done = await MaintenanceStore.load();
    final rides = await RideStore.load();
    if (!mounted) return;
    setState(() {
      _inGarage = mine != null;
      _bike = mine ?? widget.bike;
      _checking = false;
      _lastDone = done;
      _rides = rides;
    });
  }

  Future<void> _addToGarage(BuildContext context) async {
    final exists = await BikeStore.contains(widget.bike.id);
    if (exists) {
      await _reload();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${widget.bike.displayName} 已在我的车库')),
        );
      }
      return;
    }
    await BikeStore.addFromCatalog(widget.bike);
    await _reload();
    widget.onChanged?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加 ${widget.bike.displayName} 到我的车库')),
      );
    }
  }

  Future<void> _removeFromGarage(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除车辆'),
        content: Text('确定从我的车库移除 ${widget.bike.displayName} 吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('移除')),
        ],
      ),
    );
    if (ok != true) return;
    // 若删的是组件车，回退默认车，避免组件残留旧数据
    final widgetBikeId = await getWidgetBikeId();
    if (widgetBikeId == widget.bike.id) {
      try {
        await updateBikeWidget(demoBike);
      } catch (_) {}
    }
    await BikeStore.remove(widget.bike.id);
    widget.onChanged?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已移除 ${widget.bike.displayName}')),
      );
      Navigator.pop(context);
    }
  }

  /// 编辑一定要用车库里的最新版本（含位置、里程），
  /// 否则从内置目录点进来会把用户已录入的数据回退成默认值。
  Future<void> _openEdit() async {
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddBikeScreen(
          initial: _bike,
          onSaved: () {
            widget.onChanged?.call();
            _reload();
          },
        ),
      ),
    );
  }

  Future<void> _logRide() async {
    final updated = await logRide(context, _bike);
    if (updated != null) {
      widget.onChanged?.call();
      await _reload();
    }
  }

  Future<void> _markDone(MaintenanceStatus status) async {
    await MaintenanceStore.markDone(
        _bike.id, status.rule.key, _bike.odometerKm);
    await _reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录「${status.rule.name}」在 ${_bike.odometerKm} km 完成')),
      );
    }
  }

  Future<void> _setParking() async {
    final controller = TextEditingController(text: _bike.parkedAt);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('记录停车位置'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '如 商场 B2 停车区 / 公司东门车架',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    final trimmed = value.trim();
    final updated = trimmed.isEmpty
        ? _bike.copyWith(clearParking: true)
        : _bike.copyWith(
            parkedAt: trimmed,
            parkedAtMillis: DateTime.now().millisecondsSinceEpoch,
          );
    await BikeStore.add(updated);
    widget.onChanged?.call();
    await _reload();
  }

  Future<void> _clearParking() async {
    await BikeStore.add(_bike.copyWith(clearParking: true));
    widget.onChanged?.call();
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final bike = _bike;
    final statuses =
        maintenanceStatuses(bike.odometerKm, bike.id, _lastDone);
    final lastRide = RideStore.recent(_rides, limit: 1, bikeId: bike.id);

    return Scaffold(
      appBar: AppBar(title: Text(bike.displayName)),
      body: _checking
          ? const Center(child: CircularProgressIndicator())
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (bike.specsFromAi)
            NoticeBar(
              icon: Icons.auto_awesome_outlined,
              text: '配置参数含 AI 生成内容，请与实车核对，可在编辑页逐项修改',
            ),
          const SizedBox(height: 16),
          // ---------- 车辆大图 ----------
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.rImage),
            child: Container(
              height: 240,
              decoration: BoxDecoration(
                color: AppTheme.imageBackdrop,
                borderRadius: BorderRadius.circular(AppTheme.rImage),
              ),
              child: BikePlaceholder(bike: bike, cacheWidth: 700),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  bike.description.isEmpty ? '暂无简介' : bike.description,
                  style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppTheme.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ---------- 里程 ----------
          AppCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('累计骑行',
                          style: TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary)),
                      const SizedBox(height: 4),
                      Text('${bike.odometerKm} km',
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primary)),
                      const SizedBox(height: 4),
                      Text(
                        lastRide.isEmpty
                            ? (_inGarage
                                ? '还没有骑行记录，骑完顺手记一笔'
                                : '加入车库后可记录骑行')
                            : '上次 +${lastRide.first.km} km · ${fmtTime(lastRide.first.millis)}',
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _inGarage ? _logRide : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('记一次骑行'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------- 保养提醒 ----------
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: const [
                    Icon(Icons.build_outlined,
                        size: 18, color: AppTheme.primary),
                    SizedBox(width: 6),
                    Text('按里程保养',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary)),
                  ],
                ),
                const SizedBox(height: 4),
                Text('按累计 ${bike.odometerKm} km 推算，点「已保养」从当前里程重新计',
                    style: const TextStyle(
                        fontSize: 12, color: AppTheme.textSecondary)),
                const SizedBox(height: 4),
                ...statuses.map((st) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        st.dueSoon
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        size: 18,
                        color: st.dueSoon ? AppTheme.warning : AppTheme.success,
                      ),
                      title: Text(st.rule.name,
                          style: const TextStyle(fontSize: 13)),
                      subtitle: Text(
                        '每 ${st.rule.intervalKm} km · 距下次 ${st.remaining} km'
                        '${st.neverDone ? ' · 尚未记录过' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: TextButton(
                        onPressed: () => _markDone(st),
                        child: const Text('已保养'),
                      ),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------- 停车位置 ----------
          if (_inGarage)
            AppCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined, color: AppTheme.primary),
                title: Text(
                  bike.hasParking ? bike.parkedAt : '还没记录停车位置',
                  style: const TextStyle(
                      fontSize: 14, color: AppTheme.textPrimary),
                ),
                subtitle: Text(
                  bike.hasParking
                      ? '记录于 ${fmtTime(bike.parkedAtMillis)}'
                      : '停好车顺手记一下，找车不迷路',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (bike.hasParking)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '清除',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _clearParking,
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '记录 / 修改',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: _setParking,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 24),

          // ---------- 配置参数 ----------
          const Text('配置参数', style: AppTheme.sectionTitle),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: bike.specs.entries.map(
                (e) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.key,
                      style: const TextStyle(
                          fontSize: 13, color: AppTheme.textSecondary)),
                  trailing: Text(e.value,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.textPrimary)),
                ),
              ).toList(),
            ),
          ),
          const SizedBox(height: 16),

          // ---------- 操作按钮 ----------
          PrimaryButton(
            label: '设为桌面组件',
            icon: Icons.add_to_home_screen,
            onPressed: () async {
              await updateBikeWidget(bike);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('已更新桌面组件，长按桌面空白处添加小组件即可看到')),
                );
              }
            },
          ),
          const SizedBox(height: 12),
          if (_inGarage)
            OutlineButton(
              label: '编辑这辆车',
              icon: Icons.edit_outlined,
              onPressed: _openEdit,
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _inGarage ? AppTheme.danger : AppTheme.primary,
              side: const BorderSide(color: AppTheme.border),
            ),
            icon: Icon(_inGarage ? Icons.delete_outline : Icons.add),
            label: Text(_inGarage ? '移除出我的车库' : '加入我的车库'),
            onPressed: _checking
                ? null
                : () => _inGarage
                    ? _removeFromGarage(context)
                    : _addToGarage(context),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
