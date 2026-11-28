import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../async_ui.dart';
import '../bike_placeholder.dart';
import '../maintenance.dart';
import '../models.dart';
import '../odo_goal.dart';
import '../providers.dart';
import '../ride_actions.dart';
import '../theme.dart';

/// 首页：车控面板（对齐九号出行 App 的视觉语言）。
/// 顶部 hero 展示选中车辆的大里程 + 进度 + 车图 + 圆形功能按钮；
/// 下方保留「我的自行车」列表与空态。数据全部来自 Riverpod，
/// 跳转走 go_router 具名路径，不传 Bike 对象。
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bikesAsync = ref.watch(bikesProvider);
    final itemsAsync = ref.watch(allMaintenanceItemsProvider);
    final bikes = bikesAsync.value ?? const <Bike>[];
    final items = itemsAsync.value ?? const <MaintenanceItem>[];
    final ids = bikes.map((b) => b.id).toSet();
    final pending = pendingMaintenanceCount(
      items.where((it) => ids.contains(it.bikeId)).toList(),
    );
    // 首屏才整页骨架；写操作后的重算保留旧值，列表与 hero 继续渲染。
    final firstLoad = isFirstLoad(bikesAsync);
    final hasBikes = bikesAsync.hasValue && !bikesAsync.hasError;

    // hero 车：优先取组件绑定车，否则第一辆；hero 只展示一辆，与九号单货车控一致。
    final widgetId = ref.watch(widgetBikeIdProvider).value;
    Bike? hero;
    if (widgetId != null) {
      for (final b in bikes) {
        if (b.id == widgetId) {
          hero = b;
          break;
        }
      }
    }
    hero ??= bikes.isEmpty ? null : bikes.first;
    final heroBike = hero; // 闭包捕获用：闭包内流提升对可空局部变量无效

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(title: const Text('自行车车库')),
      // 「添加自行车」只留一个入口：有车时 FAB 常驻（主操作），
      // 空车库交给空态里的按钮引导——之前 AppBar 的「+」与 FAB 是同一个动作，
      // 同一屏两个入口只会让用户犹豫。
      floatingActionButton: (hasBikes && bikes.isNotEmpty)
          ? FloatingActionButton.extended(
              heroTag: 'add-bike',
              elevation: 0,
              focusElevation: 0,
              hoverElevation: 0,
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              onPressed: () => context.push('/add-bike'),
              icon: const Icon(LucideIcons.bike, size: 20),
              label: const Text('添加自行车'),
            )
          : null,
      body: CustomScrollView(
        slivers: [
          if (hasBikes && heroBike != null)
            SliverToBoxAdapter(
              child: _ControlHero(
                bike: heroBike,
                pending: pending,
                onOpenDetail: () => context.push('/detail/${heroBike.id}'),
                onLogRide: (bike) async {
                  final input = await askRideKm(context, bike);
                  if (input == null || !context.mounted) return;
                  final updated = await ref.read(appActionsProvider).logRide(
                        bike,
                        input.km,
                        costYuan: input.costYuan,
                      );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '已记录 +${input.km} km，累计 ${updated.odometerKm} km'
                        '${input.costYuan > 0 ? ' · ¥${input.costYuan.toStringAsFixed(2)}' : ''}',
                      ),
                    ),
                  );
                },
              )
                  .animate()
                  .fadeIn(duration: AppTheme.motionBase)
                  .slideY(
                    begin: 0.03,
                    end: 0,
                    duration: AppTheme.motionBase,
                    curve: AppTheme.motionCurve,
                  ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('我的自行车', style: AppTheme.sectionTitle),
                  const Spacer(),
                  if (hasBikes)
                    Text(
                      '共 ${bikes.length} 辆',
                      style: AppTheme.figure(
                        size: AppTheme.fsMeta,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (firstLoad)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (bikesAsync.hasError)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTheme.spaceControl),
                    child: Column(
                      children: [
                        Icon(LucideIcons.circleAlert,
                            size: 36, color: AppTheme.textHint),
                        const SizedBox(height: 12),
                        const Text('读取车库失败', style: AppTheme.sectionTitle),
                        const SizedBox(height: 4),
                        Text(
                          '${bikesAsync.error}',
                          style: const TextStyle(
                            fontSize: AppTheme.fsMeta,
                            color: AppTheme.textSecondary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => ref.invalidate(bikesProvider),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else if (bikes.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: _EmptyState(
                  icon: LucideIcons.bike,
                  title: '车库还是空的',
                  hint: '添加第一辆自行车，开始记录骑行与保养',
                  action: FilledButton.icon(
                    onPressed: () => context.push('/add-bike'),
                    icon: const Icon(LucideIcons.plus, size: 18),
                    label: const Text('添加自行车'),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _GarageBikeCard(
                    bike: bikes[index],
                    index: index,
                    onTap: () => context.push('/detail/${bikes[index].id}'),
                  ),
                  childCount: bikes.length,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 车控 hero：车辆名 + 超大里程数字 + 进度条 + 车图 + 圆形功能按钮。
/// 参考九号车控页，把最关键的里程与保养状态放在首屏一眼可见处。
class _ControlHero extends StatelessWidget {
  final Bike bike;
  final int pending;
  final Future<void> Function(Bike bike) onLogRide;
  final VoidCallback onOpenDetail;

  const _ControlHero({
    required this.bike,
    required this.pending,
    required this.onLogRide,
    required this.onOpenDetail,
  });

  @override
  Widget build(BuildContext context) {
    // 进度语义单点在 odo_goal.dart：本周期（上一个整千 → 下一个整千）的完成度。
    // 与桌面组件的 ProgressBar 共用同一个函数，两端不会再显示不同百分比。
    final progress = odoProgress(bike.odometerKm);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rCard),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 车名用 brand，型号由下方列表展示：既保留车控身份，又不与列表重复。
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onOpenDetail,
                  child: Text(
                    bike.brand,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppTheme.fsBody,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
              ),
              if (bike.location.isNotEmpty)
                Flexible(
                  child: Text(
                    bike.location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: AppTheme.fsMeta,
                      color: AppTheme.textHint,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // 里程 hero + 车辆图：左数字右车图，九号式构图
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          AppTheme.formatKm(bike.odometerKm),
                          style: AppTheme.figure(
                            size: AppTheme.fsHero,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'km',
                          style: TextStyle(
                            fontSize: AppTheme.fsTitle,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      '累计里程',
                      style: TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textHint,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 120,
                height: 96,
                child: BikePlaceholder(bike: bike, cacheWidth: 320),
              ),
            ],
          ),
          // 进度条：距下一个整千公里
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.rPill),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 5,
              backgroundColor: AppTheme.inkLine,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(AppTheme.primary),
            ),
          ),
          const SizedBox(height: 12),
          // 圆形功能按钮网格：记骑行 / 保养 / 统计 / 详情
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _ActionCircle(
                icon: LucideIcons.plus,
                label: '记骑行',
                onTap: () => onLogRide(bike),
              ),
              _ActionCircle(
                icon: LucideIcons.wrench,
                label: '保养',
                badge: pending > 0 ? '$pending' : null,
                // 带 action=service 进详情，由详情页滚到部件保养卡；
                // 与「详情」圆钮落在同一路由但行为不同，不再是同一个入口。
                onTap: () => context.push('/detail/${bike.id}?action=service'),
              ),
              _ActionCircle(
                icon: LucideIcons.chartNoAxesCombined,
                label: '统计',
                onTap: () => context.push('/stats'),
              ),
              _ActionCircle(
                icon: LucideIcons.bike,
                label: '详情',
                onTap: () => context.push('/detail/${bike.id}'),
              ),
            ],
          ),
        ],
      ),
    );
  }

}

class _ActionCircle extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? badge;
  final VoidCallback onTap;

  const _ActionCircle({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    // 读屏软件要念得出「保养，2 项待保养」：角标只是一个红点数字，
    // 单独存在时对无障碍用户完全不可见。
    final spoken = badge == null ? label : '$label，$badge 项待保养';
    return Semantics(
      button: true,
      container: true,
      label: spoken,
      onTap: onTap,
      // 关掉子树语义，避免图标与文字被重复念一遍；点击动作由上面的 onTap 提供。
      excludeSemantics: true,
      child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.rPill),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          children: [
            Stack(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAlt,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 22, color: AppTheme.textPrimary),
                ),
                if (badge != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: AppTheme.danger,
                        shape: BoxShape.circle,
                      ),
                      constraints:
                          const BoxConstraints(minWidth: 16, minHeight: 16),
                      child: Text(
                        badge!,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: AppTheme.fsMeta,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// 首页车辆卡：缩略图 + 名称 + 类别/价格/里程，点击进入详情。
class _GarageBikeCard extends StatelessWidget {
  final Bike bike;
  final int index;
  final VoidCallback onTap;

  const _GarageBikeCard({
    required this.bike,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.rCard),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.rImage),
                child: SizedBox(
                  width: 80,
                  height: 60,
                  child: BikePlaceholder(bike: bike, cacheWidth: 200),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      bike.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppTheme.fsBody,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${bike.category} · ¥${bike.price} · ${bike.odometerKm} km',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.figure(
                        size: AppTheme.fsMeta,
                        weight: FontWeight.w400,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppTheme.textHint),
            ],
          ),
        ),
      ),
    )
        .animate()
        .fadeIn(
          delay: AppTheme.motionStaggerStep * (index > 4 ? 4 : index),
          duration: AppTheme.motionBase,
        )
        .slideY(
          begin: 0.04,
          end: 0,
          delay: AppTheme.motionStaggerStep * (index > 4 ? 4 : index),
          duration: AppTheme.motionBase,
          curve: AppTheme.motionCurve,
        );
  }
}

/// 空态：居中图标 + 标题 + 提示 + 可选行动按钮。
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final Widget? action;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.hint,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: AppTheme.textHint),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(
                fontSize: AppTheme.fsTitle,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: const TextStyle(
                fontSize: AppTheme.fsMeta,
                color: AppTheme.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
