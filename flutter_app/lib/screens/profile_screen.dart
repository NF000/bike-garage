import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../async_ui.dart';
import '../backup.dart';
import '../backup_io.dart';
import '../bike_placeholder.dart';
import '../maintenance.dart';
import '../models.dart';
import '../notification_service.dart';
import '../providers.dart';
import '../ride_actions.dart';
import '../ride_import.dart';
import '../ride_import_io.dart';
import '../ride_store.dart';
import '../theme.dart';
import '../widgets/import_ride_dialog.dart';

/// 我的车库（路由：`/garage`）。
/// 数据与桌面组件绑定状态全部来自 Riverpod，写操作统一走 appActionsProvider；
/// 跳转全部是 go_router 具名路径，不再向子页面传 Bike 或 onChanged 回调。
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _exporting = false; // 防连点：分享面板弹出期间不再触发第二次导出

  /// 通知权限状态：null = 还没查出来（不显示提示，避免闪一下）。
  bool? _notificationsOn;

  @override
  void initState() {
    super.initState();
    _refreshNotificationState();
  }

  Future<void> _refreshNotificationState() async {
    final on = await notificationsEnabled();
    if (!mounted) return;
    setState(() => _notificationsOn = on);
  }

  /// 用户主动点「开启保养提醒」时才申请权限。
  Future<void> _enableNotifications() async {
    final granted = await requestNotificationPermission();
    if (!mounted) return;
    setState(() => _notificationsOn = granted);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(granted
            ? '已开启保养到期提醒，每天本地检查一次'
            : '没有拿到通知权限，可到系统设置里手动开启'),
      ),
    );
  }

  /// 导出备份：打包车库数据 + 图片走系统分享。
  /// 不含联网查询密钥——备份包会被分享出去，密钥只留在本机。
  Future<void> _exportBackup() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final result = await shareBackup();
      final bikeCount = ref.read(bikesProvider).value?.length ?? 0;
      final imageCount = result.entries
          .where((e) => e.startsWith('$kBackupImagesDir/'))
          .length;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('已生成备份：$bikeCount 辆车 · $imageCount 张图，选择保存位置即可')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// 导入备份：选 zip → 校验 → 合并不覆盖 → bump 版本号自动刷新。
  /// 必须先让用户确认策略，避免误以为会覆盖出「恢复出厂」效果。
  Future<void> _importBackup() async {
    try {
      final path = await pickBackupFile();
      if (path == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('导入备份'),
          content: const Text(
            '从备份包恢复车库数据。采用「合并不覆盖」：'
            '只补进本机没有的车辆、骑行与保养记录，'
            '已有的里程和位置不会被改动。\n\n'
            '注意：同一辆车若在两台设备上都有更新，'
            '本机版本优先，备份里那条较新的里程会被丢弃。确定继续？',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('导入')),
          ],
        ),
      );
      if (confirmed != true) return;

      final summary = await ref.read(appActionsProvider).importBackup(path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入完成：$summary')),
      );
    } on BackupFormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败：${e.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败: $e')));
      }
    }
  }

  /// 导入骑行记录（GPX / TCX / FIT，可多选）。
  ///
  /// 全本地：选文件 → 解析（逐个，失败不中断整批）→ 确认车辆 → 批量写里程 +
  /// 骑行日志 + 保养摊销 + 刷一次组件。不申请定位权限、不联网。
  Future<void> _importRide() async {
    final bikes = ref.read(bikesProvider).value ?? const <Bike>[];
    if (bikes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('先在车库添加一辆车，再导入骑行记录')),
      );
      return;
    }
    try {
      final picked = await pickAndParseRideFiles();
      if (picked == null || !mounted) return;
      if (picked.rides.isEmpty) {
        final reason = picked.failures.isEmpty
            ? '没有解析出可导入的骑行'
            : picked.failures.first;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败：$reason')),
        );
        return;
      }
      final bike = await showImportRideDialog(
        context,
        rides: picked.rides,
        bikes: bikes,
        // 默认记到桌面组件绑定的那辆车，符合「我骑的就是这辆」的直觉
        preferredBikeId: ref.read(widgetBikeIdProvider).value,
      );
      if (bike == null || !mounted) return;

      final outcome =
          await ref.read(appActionsProvider).importRides(bike, picked.rides);
      if (!mounted) return;

      final parts = <String>[];
      if (outcome.imported > 0) {
        parts.add('已导入 ${outcome.imported} 条 · '
            '合计 ${AppTheme.formatKm(outcome.km)} km');
        parts.add('${bike.displayName} 累计 '
            '${AppTheme.formatKm(outcome.bike.odometerKm)} km');
      } else {
        parts.add(outcome.duplicated > 0 ? '这个文件之前导入过，已跳过' : '没有可导入的记录');
      }
      if (outcome.skipped > 0 && outcome.imported > 0) {
        parts.add('跳过 ${outcome.skipped} 个');
      }
      if (picked.failures.isNotEmpty) {
        parts.add('${picked.failures.length} 个无法解析');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(parts.join('，'))),
      );
    } on RideImportException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败：${e.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败：$e')));
      }
    }
  }

  Future<void> _setWidget(Bike bike) async {
    try {
      // 走 AppActions：写原生绑定后 bump 绑定版本号，「桌面组件中」角标与
      // 首页 hero 才会立刻切到这辆车。返回值说明刷新结果（0 个 = 桌面没组件）。
      final result = await ref.read(appActionsProvider).setWidgetBike(bike);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('设置失败: $e')));
      }
    }
  }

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

  Future<void> _confirmDelete(Bike bike) async {    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除车辆'),
        content: Text('确定从我的车库删除 ${bike.displayName} 吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    final widgetBikeId = await ref.read(widgetBikeIdProvider.future);
    await ref.read(appActionsProvider).removeFromGarage(bike.id, widgetBikeId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已删除 ${bike.displayName}')));
  }

  @override
  Widget build(BuildContext context) {
    final bikesAsync = ref.watch(bikesProvider);
    final widgetBikeAsync = ref.watch(widgetBikeIdProvider);
    final ridesAsync = ref.watch(ridesProvider);
    final itemsAsync = ref.watch(allMaintenanceItemsProvider);
    // 仅首屏等数据；写操作后的重算不再整页骨架（各 provider 重算期间保留旧值）。
    final loading = firstLoadPending([
      bikesAsync,
      widgetBikeAsync,
      ridesAsync,
      itemsAsync,
    ]);
    final myBikes = bikesAsync.value ?? const <Bike>[];
    final widgetBikeId = widgetBikeAsync.value;
    final rides = ridesAsync.value ?? const <RideEntry>[];
    final items = itemsAsync.value ?? const <MaintenanceItem>[];
    final ids = myBikes.map((b) => b.id).toSet();
    final totalKm = myBikes.fold<int>(0, (sum, b) => sum + b.odometerKm);
    final pending = pendingMaintenanceCount(
      items.where((it) => ids.contains(it.bikeId)).toList(),
    );
    final monthCost = RideStore.monthCost(
      RideStore.forBikes(rides, ids),
      DateTime.now(),
    );

    return Scaffold(
      backgroundColor: AppTheme.bg,
      // 功能入口统一在下面的头部列表里（带文案与副标题）；
      // AppBar 上原本还有 4 个无文字图标，与列表里的入口完全重复，已移除。
      appBar: AppBar(title: const Text('我的车库')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _MineHeader(
                  bikeCount: myBikes.length,
                  totalKm: totalKm,
                  pending: pending,
                  monthCost: monthCost,
                  onStats: () => context.push('/stats'),
                  onSettings: () => context.push('/settings'),
                  onPrivacy: () => context.push('/settings/privacy'),
                  onExport: _exportBackup,
                  onImport: _importBackup,
                  onImportRide: _importRide,
                  onRides: () => context.push('/rides'),
                ),
                // 通知权限改为「用户主动开启」：冷启动弹授权框没人看得懂，
                // 拒一次之后系统就不再给机会。这里只在没授权时给一条可点的提示。
                if (_notificationsOn == false && myBikes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: NoticeBar(
                      icon: Icons.notifications_active_outlined,
                      iconColor: AppTheme.primary,
                      text: '保养到期提醒还没开：点这里开启（每日本地检查，不联网）',
                      onTap: _enableNotifications,
                    ),
                  ),
                const SizedBox(height: 8),
                if (myBikes.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.directions_bike_outlined,
                            size: 48, color: AppTheme.textHint),
                        const SizedBox(height: 16),
                        const Text('车库还是空的',
                            style: TextStyle(
                                fontSize: AppTheme.fsTitle,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary)),
                        const SizedBox(height: 4),
                        const Text('录入第一辆车，开始记录里程与保养',
                            style: TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: AppTheme.textSecondary)),
                        const SizedBox(height: 20),
                        // 之前这里写「点右上角「+」」，而这页右上角并没有 + 按钮；
                        // 现在入口就是这颗按钮，文案与入口一致。
                        FilledButton.icon(
                          onPressed: () => context.push('/add-bike'),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('添加自行车'),
                        ),
                      ],
                    ),
                  )
                else
                  ...myBikes.map(
                    (bike) => _GarageCard(
                      bike: bike,
                      isOnWidget: bike.id == widgetBikeId,
                      onTap: () => context.push('/detail/${bike.id}'),
                      onEdit: () => context.push('/bike/${bike.id}/edit'),
                      onDelete: () => _confirmDelete(bike),
                      onLogRide: () => _logRide(bike),
                      onSetWidget: () => _setWidget(bike),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// 我的页头部（对齐图3）：头像 + 四数概览 + 功能入口列表。
class _MineHeader extends StatelessWidget {
  final int bikeCount;
  final int totalKm;
  final int pending;
  final double monthCost;
  final VoidCallback onStats;
  final VoidCallback onSettings;
  final VoidCallback onPrivacy;
  final VoidCallback onExport;
  final VoidCallback onImport;
  final VoidCallback onImportRide;
  final VoidCallback onRides;

  const _MineHeader({
    required this.bikeCount,
    required this.totalKm,
    required this.pending,
    required this.monthCost,
    required this.onStats,
    required this.onSettings,
    required this.onPrivacy,
    required this.onExport,
    required this.onImport,
    required this.onImportRide,
    required this.onRides,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 头像 + 名称
        Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: AppTheme.surface,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person,
                  size: 28, color: AppTheme.textSecondary),
            ),
            const SizedBox(width: 14),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本地车库',
                    style: TextStyle(
                      fontSize: AppTheme.fsPage,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    )),
                SizedBox(height: 4),
                Text('本地存储 · 无账号',
                    style: TextStyle(
                      fontSize: AppTheme.fsMeta,
                      color: AppTheme.textHint,
                    )),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),
        // 四数概览
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _MineStat(label: '车辆', value: '$bikeCount'),
            _MineStat(label: '总里程', value: AppTheme.formatKm(totalKm)),
            _MineStat(label: '待保养', value: '$pending'),
            _MineStat(
              label: '本月花费',
              value: AppTheme.formatMoney(monthCost),
            ),
          ],
        ),
        const SizedBox(height: 20),
        // 功能入口
        _MineTile(
          icon: Icons.bar_chart_outlined,
          title: '车库统计',
          subtitle: '里程趋势与骑行记录',
          onTap: onStats,
        ),
        _MineTile(
          icon: Icons.cloud_outlined,
          title: '联网查询设置',
          subtitle: '自定义大模型服务端',
          onTap: onSettings,
        ),
        _MineTile(
          icon: Icons.backup_outlined,
          title: '导出备份',
          subtitle: '打包数据与图片',
          onTap: onExport,
        ),
        _MineTile(
          icon: Icons.restore_outlined,
          title: '导入备份',
          subtitle: '合并不覆盖已有数据',
          onTap: onImport,
        ),
        _MineTile(
          icon: Icons.route_outlined,
          title: '导入骑行记录',
          subtitle: 'GPX / TCX / FIT 文件，本地解析不计流量',
          onTap: onImportRide,
        ),
        _MineTile(
          icon: Icons.history,
          title: '骑行记录',
          subtitle: '查看 / 修改 / 删除每一次骑行',
          onTap: onRides,
        ),
        _MineTile(
          icon: Icons.privacy_tip_outlined,
          title: '隐私与权限说明',
          subtitle: '本地存储与权限清单',
          onTap: onPrivacy,
        ),
      ],
    );
  }
}

class _MineStat extends StatelessWidget {
  final String label;
  final String value;

  const _MineStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: AppTheme.figure(size: AppTheme.fsTitle, weight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
                fontSize: AppTheme.fsMeta, color: AppTheme.textHint)),
      ],
    );
  }
}

class _MineTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _MineTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.rCard),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppTheme.surfaceAlt,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 20, color: AppTheme.primary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                          fontSize: AppTheme.fsBody,
                          fontWeight: FontWeight.w500,
                          color: AppTheme.textPrimary,
                        )),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: const TextStyle(
                          fontSize: AppTheme.fsMeta,
                          color: AppTheme.textHint,
                        )),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 18, color: AppTheme.textHint),
            ],
          ),
        ),
      ),
    );
  }
}

/// 车库车辆卡片：缩略图 + 名称 + 里程 + 操作按钮。
class _GarageCard extends StatelessWidget {
  final Bike bike;
  final bool isOnWidget;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onLogRide;
  final VoidCallback onSetWidget;

  const _GarageCard({
    required this.bike,
    required this.isOnWidget,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onLogRide,
    required this.onSetWidget,
  });

  /// 车库卡操作按钮：统一样式，供 Wrap 左对齐排布。
  Widget _cardAction({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Color foreground = AppTheme.textPrimary,
  }) =>
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spaceControl, vertical: 8),
          minimumSize: const Size(0, 36),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spaceControl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppTheme.rControl),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppTheme.rImage),
                      child: SizedBox(
                        width: 88,
                        height: 64,
                        child: BikePlaceholder(bike: bike, cacheWidth: 240),
                      ),
                    ),
                    const SizedBox(width: AppTheme.spaceControl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bike.displayName,
                            style: const TextStyle(
                                fontSize: AppTheme.fsBody,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${bike.category} · '
                            '${AppTheme.formatKm(bike.odometerKm)} km'
                            '${isOnWidget ? ' · 桌面组件中' : ''}',
                            style: AppTheme.figure(
                                size: AppTheme.fsMeta,
                                weight: FontWeight.w400,
                                color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTheme.spaceControl),
            const Divider(height: 1),
            const SizedBox(height: AppTheme.spaceControl),
            // 编辑 / 删除 / 两个动作统一左对齐到同一条起始轴；窄屏自动换行
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _cardAction(
                  icon: Icons.add_circle_outline,
                  label: '记一次骑行',
                  onPressed: onLogRide,
                ),
                _cardAction(
                  icon: Icons.dashboard_outlined,
                  label: isOnWidget ? '更新桌面组件' : '设为桌面组件',
                  onPressed: onSetWidget,
                ),
                _cardAction(
                  icon: Icons.edit_outlined,
                  label: '编辑',
                  onPressed: onEdit,
                ),
                _cardAction(
                  icon: Icons.delete_outline,
                  label: '删除',
                  onPressed: onDelete,
                  foreground: AppTheme.danger,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
