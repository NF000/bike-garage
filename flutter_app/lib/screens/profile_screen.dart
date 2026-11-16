import 'package:flutter/material.dart';

import '../backup.dart';
import '../backup_io.dart';
import '../bike_placeholder.dart';
import '../bike_store.dart';
import '../local_data.dart';
import '../models.dart';
import '../ride_actions.dart';
import '../theme.dart';
import '../widget_helper.dart';
import 'add_bike_screen.dart';
import 'detail_screen.dart';
import 'lookup_settings_screen.dart';
import 'stats_screen.dart';

/// 我的车库：展示用户配置好的自行车，可设为桌面组件、记里程、查看详情、删除。
class ProfileScreen extends StatefulWidget {
  final VoidCallback onBikesChanged;
  const ProfileScreen({required this.onBikesChanged, super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  List<Bike> _myBikes = [];
  bool _loading = true;
  String? _widgetBikeId;
  bool _exporting = false; // 防连点：分享面板弹出期间不再触发第二次导出

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final bikes = await BikeStore.load();
    final widgetBikeId = await getWidgetBikeId();
    if (!mounted) return;
    setState(() {
      _myBikes = bikes;
      _widgetBikeId = widgetBikeId;
      _loading = false;
    });
  }

  /// 导出备份：打包车库数据 + 图片走系统分享。
  /// 不含联网查询密钥——备份包会被分享出去，密钥只留在本机。
  Future<void> _exportBackup() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final result = await shareBackup();
      final bikeCount = _myBikes.length;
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

  /// 导入备份：选 zip → 校验 → 合并不覆盖 → 刷新页面。
  /// 必须先让用户确认策略，避免误以为会覆盖出「恢复出厂」效果。
  Future<void> _importBackup() async {
    try {
      final path = await pickBackupFile();
      if (path == null || !mounted) return; // 用户取消 / 页面已销毁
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

      final summary = await importBackupZip(path);
      if (!mounted) return;
      widget.onBikesChanged();
      await _reload();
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

  Future<void> _setWidget(Bike bike) async {
    try {
      await updateBikeWidget(bike);
      if (!mounted) return;
      setState(() => _widgetBikeId = bike.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已把 ${bike.displayName} 设为桌面组件，去桌面长按空白处添加查看')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('设置失败: $e')));
      }
    }
  }

  Future<void> _logRide(Bike bike) async {
    final updated = await logRide(context, bike);
    if (updated != null) {
      widget.onBikesChanged();
      await _reload();
    }
  }

  Future<void> _confirmDelete(Bike bike) async {
    final ok = await showDialog<bool>(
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
    await BikeStore.remove(bike.id);
    // 如果删掉的正是组件车，回退到默认演示车，避免桌面组件残留旧数据
    if (bike.id == _widgetBikeId) {
      try {
        await updateBikeWidget(demoBike);
      } catch (_) {}
    }
    widget.onBikesChanged();
    await _reload();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已删除 ${bike.displayName}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的车库'),
        actions: [
          IconButton(
            tooltip: '导出备份',
            icon: const Icon(Icons.backup_outlined),
            onPressed: _exportBackup,
          ),
          IconButton(
            tooltip: '导入备份',
            icon: const Icon(Icons.restore_outlined),
            onPressed: _importBackup,
          ),
          IconButton(
            tooltip: '联网查询设置',
            icon: const Icon(Icons.cloud_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LookupSettingsScreen()),
            ),
          ),
          IconButton(
            tooltip: '车库统计',
            icon: const Icon(Icons.bar_chart),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => StatsScreen(bikes: _myBikes)),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _myBikes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.garage_outlined,
                            size: 64, color: AppTheme.textSecondary),
                        SizedBox(height: 14),
                        Text('车库还是空的',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary)),
                        SizedBox(height: 4),
                        Text('去首页搜索车型或手动添加一辆吧',
                            style: TextStyle(color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _myBikes.length,
                  itemBuilder: (ctx, i) {
                    final bike = _myBikes[i];
                    final isOnWidget = bike.id == _widgetBikeId;
                    return _GarageCard(
                      bike: bike,
                      isOnWidget: isOnWidget,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DetailScreen(
                            bike: bike,
                            onChanged: () {
                              widget.onBikesChanged();
                              _reload();
                            },
                          ),
                        ),
                      ),
                      onEdit: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AddBikeScreen(
                            initial: bike,
                            onSaved: () {
                              widget.onBikesChanged();
                              _reload();
                            },
                          ),
                        ),
                      ),
                      onDelete: () => _confirmDelete(bike),
                      onLogRide: () => _logRide(bike),
                      onSetWidget: () => _setWidget(bike),
                    );
                  },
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

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.rControl),
                  child: SizedBox(
                    width: 72,
                    height: 56,
                    child: BikePlaceholder(bike: bike, cacheWidth: 200),
                  ),
                ),
                title: Text(
                  bike.displayName,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary),
                ),
                subtitle: Text(
                  '${bike.category} · ${bike.odometerKm} km'
                  '${isOnWidget ? ' · 桌面组件中' : ''}',
                  style: const TextStyle(
                      fontSize: 13, color: AppTheme.textSecondary),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: '编辑',
                      onPressed: onEdit,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: '删除',
                      onPressed: onDelete,
                    ),
                  ],
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: onLogRide,
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('记一次骑行'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: onSetWidget,
                  icon: const Icon(Icons.add_to_home_screen, size: 16),
                  label: Text(
                    isOnWidget ? '更新桌面组件' : '设为桌面组件',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
