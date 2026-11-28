import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../async_ui.dart';
import '../bike_placeholder.dart';
import '../cost.dart';
import '../fmt.dart';
import '../maintenance.dart';
import '../models.dart';
import '../providers.dart';
import '../ride_actions.dart';
import '../ride_store.dart';
import '../service_actions.dart';
import '../service_log.dart';
import '../theme.dart';
import '../widgets/component_dialogs.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/spec_row.dart';

/// 车辆详情页（路由：`/detail/:id`）。
///
/// 只持有 id，不接收 Bike 对象也不接收 onChanged 回调：
/// - 展示数据全部 `ref.watch` provider，车库/骑行/保养任一变更后自动刷新；
/// - 「车库版本优先、内置目录兜底」由 bikeByIdProvider 统一解析，
///   桌面组件深链与列表点击因此走完全相同的数据链路；
/// - 所有写操作经 appActionsProvider，内部统一 bump 版本号。
class DetailScreen extends ConsumerStatefulWidget {
  final String id;

  /// 桌面组件圆钮深链带的动作：ride = 直接弹记骑行，service = 滚到保养区。
  /// null 表示普通进入，不触发任何自动动作。
  final String? action;

  const DetailScreen({super.key, required this.id, this.action});

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  bool _actionHandled = false;

  /// 是否展开「已退役」部件。默认收起，避免档案越用越长。
  bool _showRetired = false;

  /// 保养卡的锚点：组件「保养」圆钮深链 / 首页「保养」圆钮进来后滚到这里。
  /// 必须放在 SingleChildScrollView 里（而不是惰性 ListView），否则卡片在视口外
  /// 时根本没有 build，拿不到 context 也就滚不过去。
  final GlobalKey _serviceCardKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 桌面组件圆钮深链：首帧只标记，真正触发放在 build 里等 bike 数据就绪后做，
    // 避免此时 ref.read(bikeByIdProvider) 还是 loading 拿到 null。
    if (widget.action != null) _actionHandled = false;
  }

  /// action=ride：数据就绪后自动弹出记骑行弹窗；action=service：滚到部件保养卡。
  /// 只触发一次，路由重建或刷新不会重复弹窗 / 重复滚动。
  void _maybeRunAction(Bike? bike) {
    if (_actionHandled || bike == null || widget.action == null) return;
    _actionHandled = true;
    final action = widget.action;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (action == 'ride') {
        _logRide(bike);
      } else if (action == 'service') {
        _scrollToMaintenance();
      }
    });
  }

  /// 把部件保养卡滚到视口上部。卡片本来就在视口内时不会有明显位移，
  /// 但用户是从「保养」入口进来的，停在保养区才符合预期。
  void _scrollToMaintenance() {
    final ctx = _serviceCardKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.08,
      duration: AppTheme.motionBase,
      curve: AppTheme.motionCurve,
    );
  }

  Future<void> _addToGarage(Bike bike) async {
    final result = await ref.read(appActionsProvider).addFromCatalog(bike);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.added
            ? '已添加 ${bike.displayName} 到我的车库'
            : '${bike.displayName} 已在我的车库'),
      ),
    );
  }

  Future<void> _removeFromGarage() async {
    final ok = await confirmDialog(
      context,
      title: '移除车辆',
      message: '确定从我的车库移除这辆车吗？骑行与保养记录会保留。',
      confirmLabel: '移除',
      danger: true,
    );
    if (!ok) return;
    final widgetBikeId = await ref.read(widgetBikeIdProvider.future);
    await ref
        .read(appActionsProvider)
        .removeFromGarage(widget.id, widgetBikeId);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已移除出我的车库')));
      context.pop();
    }
  }

  /// 编辑一定要用车库里的最新版本，路由 /bike/:id/edit 由 bikeByIdProvider 解析，
  /// 不会把用户已录入的位置/里程回退成默认值。
  void _openEdit() => context.push('/bike/${widget.id}/edit');

  Future<void> _logRide(Bike bike) async {
    final input = await askRideKm(context, bike);
    if (input == null) return;
    final updated = await ref.read(appActionsProvider).logRide(
          bike,
          input.km,
          costYuan: input.costYuan,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(rideLoggedMessage(input.km, updated, input.costYuan))),
    );
  }

  Future<void> _markDone(Bike bike, MaintenanceItem item) async {
    final input = await askServiceInput(context, bike, item);
    if (input == null) return;
    await ref.read(appActionsProvider).markMaintenanceDone(
          bike,
          item,
          costYuan: input.costYuan,
          note: input.note,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('「${item.name}」已登记，历史已留存，里程与天数从 0 重新计'),
      ),
    );
  }

  /// 保养 / 换件历史时间线：按时间倒序展示里程快照、花费与备注。
  Future<void> _showServiceHistory(
    Bike bike,
    List<ServiceRecord> records,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.rCard),
        ),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.65,
        maxChildSize: 0.92,
        minChildSize: 0.3,
        expand: false,
        builder: (ctx, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTheme.spacePage, AppTheme.spacePage, AppTheme.spacePage, 8),
              child: Row(
                children: [
                  const Text('保养 / 换件历史', style: AppTheme.sectionTitle),
                  const Spacer(),
                  Text('${records.length} 条',
                      style: const TextStyle(
                          fontSize: AppTheme.fsMeta,
                          color: AppTheme.textSecondary)),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(
                    AppTheme.spacePage, 4, AppTheme.spacePage, 24),
                itemCount: records.length,
                separatorBuilder: (_, __) => const Divider(
                    height: 1, color: AppTheme.border),
                itemBuilder: (ctx, i) {
                  final r = records[i];
                  final d = r.date;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.build_outlined,
                        size: 18, color: AppTheme.primary),
                    title: Text(
                      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
                      '${d.day.toString().padLeft(2, '0')} · ${r.itemName}',
                      style: const TextStyle(fontSize: AppTheme.fsBody),
                    ),
                    subtitle: Text(
                      [
                        '${AppTheme.formatKm(r.odoKm)} km',
                        if (r.costYuan > 0) AppTheme.formatMoneyExact(r.costYuan),
                        if (r.note.isNotEmpty) r.note,
                      ].join(' · '),
                      style: const TextStyle(
                          fontSize: AppTheme.fsMeta,
                          color: AppTheme.textSecondary),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 新增 / 编辑部件：名称 + 里程阈值 + 天数阈值 + 购买价 + 安装日期 + 备注。
  ///
  /// 校验与 controller 都由弹窗自持：以前是「先关窗再校验」，填错只弹一个 SnackBar、
  /// 输入框内容全丢；controller 在退场动画期间被 dispose 还会触发断言。
  Future<void> _editItem(Bike bike, MaintenanceItem? item) async {
    final draft = await showDialog<ItemDraft>(
      context: context,
      builder: (_) => ItemDialog(item: item),
    );
    if (draft == null || !mounted) return;
    final nowMillis = DateTime.now().millisecondsSinceEpoch;
    final updated = MaintenanceItem(
      id: item?.id ?? '${bike.id}|custom_$nowMillis',
      bikeId: item?.bikeId ?? bike.id,
      name: draft.name,
      tip: item?.tip ?? '自定义部件',
      intervalKm: draft.intervalKm,
      intervalDays: draft.intervalDays,
      // 新建项从当下起算时间轴；编辑保留原起点，避免改个名字就重置提醒
      lastDoneAt: item?.lastDoneAt ?? nowMillis,
      km: item?.km ?? 0,
      totalKm: item?.totalKm ?? 0,
      // 编辑时清空日期框 = 保留原值；新建时留空 = 从今天算安装日
      installedAt: draft.installedAt > 0
          ? draft.installedAt
          : (item?.installedAt ?? nowMillis),
      price: draft.price,
      retiredAt: item?.retiredAt ?? 0,
      note: draft.note,
    );
    await ref.read(appActionsProvider).saveMaintenanceItem(updated);
  }

  /// 部件档案汇总：在用 / 退役 / 配件投入。
  Widget _componentSummary(
    List<MaintenanceItem> active,
    List<MaintenanceItem> retired,
    double partsYuan,
  ) {
    return Text(
      '在用 ${active.length} 件'
      '${retired.isEmpty ? '' : ' · 已退役 ${retired.length} 件'}'
      '${partsYuan > 0 ? ' · 配件投入 ${AppTheme.formatMoney(partsYuan)}' : ''}',
      style: const TextStyle(
          fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
    );
  }

  Widget _componentTile(
    Bike bike,
    MaintenanceItem item,
    DateTime now,
    double monthlyKm,
  ) {
    final status = maintenanceStatus(item, now);
    final color = status.overdue
        ? AppTheme.danger
        : (status.dueSoon ? AppTheme.warning : AppTheme.success);
    final icon = status.overdue
        ? Icons.error_outline
        : (status.dueSoon
            ? Icons.access_time_outlined
            : Icons.check_circle_outline);
    final meta = <String>[
      '累计 ${AppTheme.formatKm(item.totalKm)} km',
      if (item.installedAt > 0)
        '安装 ${fmtDay(DateTime.fromMillisecondsSinceEpoch(item.installedAt))}',
      if (item.price > 0) AppTheme.formatMoney(item.price),
      if (item.note.isNotEmpty) item.note,
    ].join(' · ');

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      isThreeLine: true,
      leading: Icon(icon, size: 18, color: color),
      title: Text(item.name, style: const TextStyle(fontSize: AppTheme.fsMeta)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '自上次 ${AppTheme.formatKm(item.km)}/'
            '${AppTheme.formatKm(item.intervalKm)} km · '
            '每 ${item.intervalDays} 天 · ${status.hint}'
            '${item.neverDone ? ' · 尚未保养过' : ''}',
            style: TextStyle(
                fontSize: AppTheme.fsMeta,
                color: status.overdue ? AppTheme.danger : null),
          ),
          Text(
            meta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
          ),
          Text(
            '到期预测 · '
            '${predictDueDateWithRate(item, now, monthlyKm).label}',
            style: const TextStyle(
                fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
          ),
        ],
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '部件操作',
        icon: const Icon(Icons.more_vert, size: 18),
        onSelected: (action) => _onComponentAction(action, bike, item),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'done', child: Text('标记已保养')),
          PopupMenuItem(value: 'swap', child: Text('换新（退役旧件）')),
          PopupMenuItem(value: 'move', child: Text('移到其他车')),
          PopupMenuItem(value: 'edit', child: Text('编辑')),
          PopupMenuItem(value: 'retire', child: Text('退役')),
          PopupMenuItem(value: 'delete', child: Text('删除')),
        ],
      ),
    );
  }

  Widget _retiredTile(Bike bike, MaintenanceItem item) {
    final retiredAt = item.retiredAt > 0
        ? fmtDay(DateTime.fromMillisecondsSinceEpoch(item.retiredAt))
        : '';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading:
          const Icon(Icons.archive_outlined, size: 18, color: AppTheme.textHint),
      title: Text(item.name,
          style: const TextStyle(
              fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary)),
      subtitle: Text(
        '累计 ${AppTheme.formatKm(item.totalKm)} km'
        '${retiredAt.isEmpty ? '' : ' · $retiredAt 退役'}'
        '${item.price > 0 ? ' · ${AppTheme.formatMoney(item.price)}' : ''}',
        style: const TextStyle(
            fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: '已退役部件',
        icon: const Icon(Icons.more_vert, size: 18),
        onSelected: (action) => _onComponentAction(action, bike, item),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'restore', child: Text('恢复使用')),
          PopupMenuItem(value: 'edit', child: Text('编辑')),
          PopupMenuItem(value: 'delete', child: Text('删除')),
        ],
      ),
    );
  }

  Future<void> _onComponentAction(
    String action,
    Bike bike,
    MaintenanceItem item,
  ) async {
    if (action == 'done') return _markDone(bike, item);
    if (action == 'swap') return _swapComponent(bike, item);
    if (action == 'move') return _moveComponent(bike, item);
    if (action == 'edit') return _editItem(bike, item);
    if (action == 'retire') return _setRetired(bike, item, true);
    if (action == 'restore') return _setRetired(bike, item, false);
    if (action == 'delete') return _deleteComponent(bike, item);
  }

  /// 换新：先填新件信息，落盘时「退役旧件 + 写入新件」一次完成。
  Future<void> _swapComponent(Bike bike, MaintenanceItem item) async {
    final draft = await showDialog<ItemDraft>(
      context: context,
      builder: (_) => ItemDialog(item: item, forSwap: true),
    );
    if (draft == null || !mounted) return;
    final now = DateTime.now();
    final replacement = MaintenanceItem(
      id: '${item.bikeId}|custom_${now.millisecondsSinceEpoch}',
      bikeId: item.bikeId,
      name: draft.name,
      tip: item.tip,
      intervalKm: draft.intervalKm,
      intervalDays: draft.intervalDays,
      // 新件从今天起算时间轴，累计里程从 0 开始
      lastDoneAt: now.millisecondsSinceEpoch,
      km: 0,
      totalKm: 0,
      installedAt: draft.installedAt > 0
          ? draft.installedAt
          : now.millisecondsSinceEpoch,
      price: draft.price,
      note: draft.note,
    );
    await ref.read(appActionsProvider).swapComponent(
          oldItem: item,
          replacement: replacement,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('已换新：「${item.name}」退役，'
              '「${replacement.name}」累计从 0 开始')),
    );
  }

  /// 移到另一辆车（轮组这类跨车复用）：累计里程不重置。
  Future<void> _moveComponent(Bike bike, MaintenanceItem item) async {
    final bikes = ref.read(bikesProvider).value ?? const <Bike>[];
    final targets = bikes.where((b) => b.id != bike.id).toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('只有一辆车；先添加另一辆再移动部件')),
      );
      return;
    }
    var selected = targets.first;
    final target = await showDialog<Bike>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('移到其他车'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('「${item.name}」累计 '
                  '${AppTheme.formatKm(item.totalKm)} km 会带过去，'
                  '自上次保养的公里与时间轴也不重置。'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('move-${selected.id}'),
                initialValue: selected.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '目标车辆'),
                items: targets
                    .map((b) => DropdownMenuItem(
                          value: b.id,
                          child: Text(b.displayName,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  setDialogState(() {
                    selected = targets.firstWhere((b) => b.id == id);
                  });
                },
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, selected),
                child: const Text('移动')),
          ],
        ),
      ),
    );
    if (target == null || !mounted) return;
    await ref.read(appActionsProvider).moveComponent(item, target.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('「${item.name}」已移到 ${target.displayName}，'
              '累计里程不重置')),
    );
  }

  Future<void> _setRetired(
    Bike bike,
    MaintenanceItem item,
    bool retired,
  ) async {
    await ref
        .read(appActionsProvider)
        .setComponentRetired(bike.id, item, retired);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(retired
            ? '「${item.name}」已退役：不再提醒，累计里程保留'
            : '「${item.name}」已恢复，重新参与里程摊销与提醒'),
      ),
    );
  }

  Future<void> _deleteComponent(Bike bike, MaintenanceItem item) async {
    final ok = await confirmDialog(
      context,
      title: '删除部件档案？',
      message: '「${item.name}」的累计里程、价格与安装记录会一起删除；'
          '历史保养记录仍保留。',
      confirmLabel: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    await ref.read(appActionsProvider).removeMaintenanceItem(bike, item.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('部件档案已删除')));
  }

  Future<void> _setParking(Bike bike) async {    final value = await showDialog<String>(
      context: context,
      builder: (_) => ParkingDialog(initial: bike.parkedAt),
    );
    if (value == null) return;
    final trimmed = value.trim();
    final updated = trimmed.isEmpty
        ? bike.copyWith(clearParking: true)
        : bike.copyWith(
            parkedAt: trimmed,
            parkedAtMillis: DateTime.now().millisecondsSinceEpoch,
          );
    await ref.read(appActionsProvider).saveParking(updated);
  }
  Future<void> _clearParking(Bike bike) async {
    await ref
        .read(appActionsProvider)
        .saveParking(bike.copyWith(clearParking: true));
  }

  @override
  Widget build(BuildContext context) {
    final bikeAsync = ref.watch(bikeByIdProvider(widget.id));
    final bikesAsync = ref.watch(bikesProvider);
    final ridesAsync = ref.watch(ridesProvider);
    final itemsAsync = ref.watch(maintenanceItemsProvider(widget.id));
    final servicesAsync = ref.watch(serviceLogForBikeProvider(widget.id));

    // 只在「真的还没有任何数据」时整页骨架。写操作会 bump 版本号触发重算，
    // 但重算期间各 provider 仍保留旧值（hasValue=true），因此继续渲染旧数据，
    // 不再把详情页刷成菊花 —— 以前每次「已保养 / 记骑行」都会丢滚动位置。
    if (firstLoadPending([bikeAsync, ridesAsync, itemsAsync, servicesAsync])) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final base = bikeAsync.value;
    if (base == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('车辆详情')),
        body: const Center(child: Text('找不到这辆车')),
      );
    }

    final garageBikes = bikesAsync.value ?? const <Bike>[];
    final inGarage = garageBikes.any((b) => b.id == widget.id);
    // bikeByIdProvider 已优先车库版本；这里再用最新列表兜一次，
    // 避免 add/remove 同一帧内 provider 刷新顺序造成的短暂旧值。
    final bike = garageBikes.firstWhere(
      (b) => b.id == widget.id,
      orElse: () => base,
    );
    final rides = ridesAsync.value ?? const <RideEntry>[];
    final items = itemsAsync.value ?? const <MaintenanceItem>[];
    final services = servicesAsync.value ?? const <ServiceRecord>[];
    final activeItems = items.where((it) => !it.retired).toList();
    final retiredItems = items.where((it) => it.retired).toList();
    // 配件投入：买过的部件价格之和（含已退役，钱确实花过）
    final partsYuan =
        items.fold<double>(0, (sum, it) => sum + (it.price > 0 ? it.price : 0));
    final lastRide = RideStore.recent(rides, limit: 1, bikeId: bike.id);
    final now = DateTime.now();
    // 月均里程每 build 只算一次：逐项调用 predictDueDate 会重复 O(月数 × 骑行数)
    final monthlyKm = averageMonthlyKm(rides, bike.id, now);
    final perKm = costPerKm(costBreakdown(
      bike: bike,
      rides: rides,
      services: services,
      partsYuan: partsYuan,
    ));

    // 组件圆钮深链：数据就绪后触发一次（记账弹窗 / 保养定位）。
    _maybeRunAction(bike);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(title: Text(bike.displayName)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          if (bike.specsFromAi)
            NoticeBar(
              icon: Icons.info_outlined,
              text: '参数由模型生成，请与实车核对',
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
                      fontSize: AppTheme.fsBody,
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
                              fontSize: AppTheme.fsMeta,
                              color: AppTheme.textSecondary)),
                      const SizedBox(height: 8),
                      Text('${AppTheme.formatKm(bike.odometerKm)} km',
                          style: AppTheme.figure()),
                      const SizedBox(height: 8),
                      const TreadScale(),
                      const SizedBox(height: 8),
                      Text(
                        lastRide.isEmpty
                            ? (inGarage ? '还没有骑行记录' : '加入车库后可记录骑行')
                            : '上次 +${lastRide.first.km} km · ${fmtTime(lastRide.first.millis)}',
                        style: const TextStyle(
                            fontSize: AppTheme.fsMeta,
                            color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Text('每公里成本',
                              style: TextStyle(
                                  fontSize: AppTheme.fsMeta,
                                  color: AppTheme.textSecondary)),
                          const SizedBox(width: 8),
                          Text(
                            formatCostPerKm(perKm),
                            style: AppTheme.figure(
                                size: AppTheme.fsBody,
                                color: AppTheme.primary),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: inGarage ? () => _logRide(bike) : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('记一次骑行'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------- 保养提醒 ----------
          AppCard(
            key: _serviceCardKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.pedal_bike_outlined,
                        size: 18, color: AppTheme.primary),
                    const SizedBox(width: 6),
                    const Text('部件档案',
                        style: TextStyle(
                            fontSize: AppTheme.fsTitle,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary)),
                    const Spacer(),
                    if (services.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => _showServiceHistory(bike, services),
                        icon: const Icon(Icons.history, size: 16),
                        label: Text('历史 ${services.length}'),
                      ),
                    TextButton.icon(
                      onPressed: () => _editItem(bike, null),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('新增'),
                    ),
                  ],
                ),
                const Text(
                    '里程自动摊到在用部件；换新会先退役旧件、再建新件，累计里程连续。'
                    '点「已保养」留一条历史，两条周期重新计。',
                    style: TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
                const SizedBox(height: 8),
                _componentSummary(activeItems, retiredItems, partsYuan),
                const SizedBox(height: 4),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('还没有部件，点右上角「新增」添加',
                        style: TextStyle(
                            fontSize: AppTheme.fsMeta,
                            color: AppTheme.textSecondary)),
                  ),
                for (final item in activeItems)
                  _componentTile(bike, item, now, monthlyKm),
                if (retiredItems.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _showRetired = !_showRetired),
                      icon: Icon(
                          _showRetired
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 18),
                      label: Text(_showRetired
                          ? '收起已退役'
                          : '显示已退役 ${retiredItems.length} 件'),
                    ),
                  ),
                  if (_showRetired)
                    for (final item in retiredItems)
                      _retiredTile(bike, item),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ---------- 停车位置 ----------
          if (inGarage)
            AppCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading:
                    const Icon(Icons.place_outlined, color: AppTheme.primary),
                title: Text(
                  bike.hasParking ? bike.parkedAt : '还没记录停车位置',
                  style: const TextStyle(
                      fontSize: AppTheme.fsBody, color: AppTheme.textPrimary),
                ),
                subtitle: Text(
                  bike.hasParking
                      ? '记录于 ${fmtTime(bike.parkedAtMillis)}'
                      : '停好车顺手记一下，找车不迷路',
                  style: const TextStyle(
                      fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (bike.hasParking)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '清除',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _clearParking(bike),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '记录 / 修改',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _setParking(bike),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: bike.specs.isEmpty
                  ? [
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('还没有配置参数，可在编辑页补充',
                            style: TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: AppTheme.textSecondary)),
                      ),
                    ]
                  : bike.specs.entries
                      .map((e) => SpecRow(label: e.key, value: e.value))
                      .toList(),
            ),
          ),
          const SizedBox(height: 16),

          // ---------- 操作按钮 ----------
          PrimaryButton(
            label: '设为桌面组件',
            icon: Icons.add_to_home_screen,
            onPressed: () async {
              // 走 AppActions：写原生绑定后还要 bump 绑定版本号，
              // 否则首页 hero 与「桌面组件中」角标不会跟着变。
              // 返回值说明「刷了几个 / 桌面上没组件 / 为什么失败」。
              final result =
                  await ref.read(appActionsProvider).setWidgetBike(bike);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(result.message)),
                );
              }
            },
          ),
          const SizedBox(height: 12),
          if (inGarage)
            OutlineButton(
              label: '编辑这辆车',
              icon: Icons.edit_outlined,
              onPressed: _openEdit,
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: inGarage ? AppTheme.danger : AppTheme.primary,
              side: const BorderSide(color: AppTheme.border),
            ),
            icon: Icon(inGarage ? Icons.delete_outline : Icons.add),
            label: Text(inGarage ? '移除出我的车库' : '加入我的车库'),
            onPressed: () =>
                inGarage ? _removeFromGarage() : _addToGarage(base),
          ),
          const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
