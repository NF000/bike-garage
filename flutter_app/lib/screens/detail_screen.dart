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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除车辆'),
        content: const Text('确定从我的车库移除这辆车吗？'),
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
      SnackBar(
          content: Text('已记录 +${input.km} km，累计 ${updated.odometerKm} km'
              '${input.costYuan > 0 ? ' · ¥${input.costYuan.toStringAsFixed(2)}' : ''}')),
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
                        '${r.odoKm} km',
                        if (r.costYuan > 0)
                          '¥${r.costYuan.toStringAsFixed(2)}',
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

  /// 新增 / 编辑保养项：名称 + 里程阈值（km）+ 时间阈值（天）。item 为 null 时新建。
  ///
  /// 校验与 controller 都由弹窗自持：以前是「先关窗再校验」，填错只弹一个 SnackBar、
  /// 三个输入框内容全丢；controller 在退场动画期间被 dispose 还会触发断言。
  Future<void> _editItem(Bike bike, MaintenanceItem? item) async {
    final draft = await showDialog<_ItemDraft>(
      context: context,
      builder: (_) => _ItemDialog(item: item),
    );
    if (draft == null || !mounted) return;
    final nowMillis = DateTime.now().millisecondsSinceEpoch;
    final updated = MaintenanceItem(
      id: item?.id ?? '${bike.id}|custom_$nowMillis',
      bikeId: bike.id,
      name: draft.name,
      tip: item?.tip ?? '自定义保养项',
      intervalKm: draft.intervalKm,
      intervalDays: draft.intervalDays,
      // 新建项从当下起算时间轴；编辑保留原起点，避免改个名字就重置提醒
      lastDoneAt: item?.lastDoneAt ?? nowMillis,
      km: item?.km ?? 0,
    );
    await ref.read(appActionsProvider).saveMaintenanceItem(updated);
  }

  Future<void> _setParking(Bike bike) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _ParkingDialog(initial: bike.parkedAt),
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
    final lastRide = RideStore.recent(rides, limit: 1, bikeId: bike.id);
    final now = DateTime.now();
    final perKm = costPerKm(costBreakdown(
      bike: bike,
      rides: rides,
      services: services,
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
                      Text('${bike.odometerKm} km', style: AppTheme.figure()),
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
                    const Icon(Icons.build_outlined,
                        size: 18, color: AppTheme.primary),
                    const SizedBox(width: 6),
                    const Text('部件保养',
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
                const Text('里程自动摊到每一项，里程或天数先到就提醒；点「已保养」会留一条历史，两条周期重新计',
                    style: TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
                const SizedBox(height: 4),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('还没有保养项，点右上角「新增」添加',
                        style: TextStyle(
                            fontSize: AppTheme.fsMeta,
                            color: AppTheme.textSecondary)),
                  ),
                ...items.map((item) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        item.overdue
                            ? Icons.error_outline
                            : (item.dueSoon
                                ? Icons.access_time_outlined
                                : Icons.check_circle_outline),
                        size: 18,
                        color: item.overdue
                            ? AppTheme.danger
                            : (item.dueSoon
                                ? AppTheme.warning
                                : AppTheme.success),
                      ),
                      title: Text(item.name,
                          style: const TextStyle(fontSize: AppTheme.fsMeta)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '已跑 ${item.km}/${item.intervalKm} km · '
                            '每 ${item.intervalDays} 天 · ${item.statusNow().hint}'
                            '${item.neverDone ? ' · 尚未保养过' : ''}',
                            style: TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: item.overdue ? AppTheme.danger : null),
                          ),
                          Text(
                            '到期预测 · ${predictDueDate(item, rides, now, months: 3).label}',
                            style: const TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: AppTheme.textHint),
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '编辑项目',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => _editItem(bike, item),
                          ),
                          TextButton(
                            onPressed: () => _markDone(bike, item),
                            child: const Text('已保养'),
                          ),
                        ],
                      ),
                    )),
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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: bike.specs.entries
                  .map(
                    (e) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.key,
                          style: const TextStyle(
                              fontSize: AppTheme.fsMeta,
                              color: AppTheme.textSecondary)),
                      trailing: Text(e.value,
                          style: const TextStyle(
                              fontSize: AppTheme.fsMeta,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.textPrimary)),
                    ),
                  )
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
              await ref.read(appActionsProvider).setWidgetBike(bike);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('桌面组件已更新')),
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

/// 保养项表单的返回值：校验通过后才有值，取消时为 null。
typedef _ItemDraft = ({String name, int intervalKm, int intervalDays});

/// 新增 / 编辑保养项弹窗。
/// 自己持有 controller 并在 State.dispose 里释放——由调用方 `await showDialog`
/// 之后 dispose，会在退场动画期间撞上「TextEditingController used after being disposed」。
class _ItemDialog extends StatefulWidget {
  final MaintenanceItem? item;

  const _ItemDialog({this.item});

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _nameCtrl = TextEditingController(text: widget.item?.name ?? '');
  late final _intervalCtrl =
      TextEditingController(text: '${widget.item?.intervalKm ?? 300}');
  late final _daysCtrl =
      TextEditingController(text: '${widget.item?.intervalDays ?? 90}');
  String? _nameError;
  String? _intervalError;
  String? _daysError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _intervalCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final rawDays = _daysCtrl.text.trim();
    final interval = int.tryParse(_intervalCtrl.text.trim());
    final days = rawDays.isEmpty ? 0 : int.tryParse(rawDays);
    final nameErr = name.isEmpty ? '请填项目名称' : null;
    final intervalErr = interval == null
        ? '请填数字'
        : (interval <= 0 ? '里程阈值需大于 0' : null);
    final daysErr =
        days == null ? '请填数字' : (days < 0 ? '不能为负，0 表示只按里程' : null);
    if (nameErr != null || intervalErr != null || daysErr != null) {
      setState(() {
        _nameError = nameErr;
        _intervalError = intervalErr;
        _daysError = daysErr;
      });
      return;
    }
    Navigator.pop(
      context,
      (name: name, intervalKm: interval!, intervalDays: days!),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? '新增保养项' : '编辑保养项'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: widget.item == null,
            decoration: InputDecoration(
                labelText: '项目名称',
                hintText: '如 轮组 / 坐垫 / 前叉',
                border: const OutlineInputBorder(),
                errorText: _nameError),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _intervalCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: '里程阈值 (km)',
                suffixText: 'km',
                border: const OutlineInputBorder(),
                errorText: _intervalError),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _daysCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: '时间阈值 (天，0 = 只按里程)',
                suffixText: '天',
                border: const OutlineInputBorder(),
                errorText: _daysError),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

/// 记录停车位置弹窗。空内容保存 = 清除已记录的位置（以前这个约定只写在代码里）。
class _ParkingDialog extends StatefulWidget {
  final String initial;

  const _ParkingDialog({required this.initial});

  @override
  State<_ParkingDialog> createState() => _ParkingDialogState();
}

class _ParkingDialogState extends State<_ParkingDialog> {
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
