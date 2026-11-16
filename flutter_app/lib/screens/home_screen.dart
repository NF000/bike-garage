import 'package:flutter/material.dart';

import '../bike_placeholder.dart';
import '../bike_store.dart';
import '../local_data.dart';
import '../models.dart';
import '../theme.dart';
import 'add_bike_screen.dart';
import 'detail_screen.dart';

/// 首页：搜索内置车型库（按品牌/型号/类别自动匹配），或进入手动添加。
class HomeScreen extends StatefulWidget {
  final VoidCallback onBikesChanged;
  const HomeScreen({required this.onBikesChanged, super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _ctrl = TextEditingController();
  List<Bike> _results = [];
  bool _searched = false;
  bool _showAll = false; // 热门区是否展开全部车型

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _search() {
    setState(() {
      _results = lookupBikes(_ctrl.text);
      _searched = true;
    });
  }

  Future<void> _openAdd() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AddBikeScreen(onSaved: widget.onBikesChanged)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('自行车车库'),
        actions: [
          IconButton(
            tooltip: '手动添加自行车',
            icon: const Icon(Icons.add_a_photo_outlined),
            onPressed: _openAdd,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.pedal_bike),
        label: const Text('添加自行车'),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        hintText: '按品牌 / 型号 / 类别搜索，如 Trek、九号、山地车',
                        prefixIcon: Icon(Icons.search, size: 20),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _search,
                    child: const Text('搜索'),
                  ),
                ],
              ),
            ),
          ),
          if (!_searched)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('热门车型', style: AppTheme.sectionTitle),
                    SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          if (!_searched)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final total = _showAll ? allBikes.length : 4;
                    if (index >= total) {
                      return _buildExpandButton();
                    }
                    final bike = allBikes[index];
                    return _BikeCard(
                      bike: bike,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DetailScreen(
                            bike: bike,
                            onChanged: widget.onBikesChanged,
                          ),
                        ),
                      ),
                      onAdd: () => _addToMyGarage(bike),
                    );
                  },
                  childCount: (_showAll ? allBikes.length : 4) + 1,
                ),
              ),
            ),
          if (_searched)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('搜索结果 · ${_results.length} 款',
                        style: AppTheme.sectionTitle),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          if (_searched)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              sliver: _results.isEmpty
                  ? SliverToBoxAdapter(
                      child: _EmptyState(
                        icon: Icons.search_off,
                        title: '没有匹配的车型',
                        hint: '试试别的关键词，或手动添加一辆',
                      ),
                    )
                  : SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final bike = _results[index];
                          return _BikeCard(
                            bike: bike,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DetailScreen(
                                  bike: bike,
                                  onChanged: widget.onBikesChanged,
                                ),
                              ),
                            ),
                            onAdd: () => _addToMyGarage(bike),
                          );
                        },
                        childCount: _results.length,
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _buildExpandButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: TextButton.icon(
          onPressed: () => setState(() => _showAll = true),
          icon: const Icon(Icons.keyboard_arrow_down),
          label: Text('查看全部 ${allBikes.length} 款车型'),
        ),
      ),
    );
  }

  Future<void> _addToMyGarage(Bike bike) async {
    final mine = await BikeStore.contains(bike.id);
    if (mine) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${bike.displayName} 已在我的车库')),
        );
      }
      return;
    }
    await BikeStore.addFromCatalog(bike);
    widget.onBikesChanged();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加 ${bike.displayName} 到我的车库')),
      );
    }
  }
}

/// 车型卡片：图片 + 名称 + 类别价格 + 添加按钮。
class _BikeCard extends StatelessWidget {
  final Bike bike;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  const _BikeCard({required this.bike, required this.onTap, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: onTap,
        hoverColor: AppTheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.rCard),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.rControl),
                child: SizedBox(
                  width: 76,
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
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${bike.category} · ¥${bike.price}',
                      style: const TextStyle(
                          fontSize: 13, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '添加到我的车库',
                icon: const Icon(Icons.add_circle_outline, size: 22),
                onPressed: onAdd,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 空态：居中图标 + 标题 + 提示。
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;

  const _EmptyState({required this.icon, required this.title, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppTheme.textSecondary),
            const SizedBox(height: 14),
            Text(title,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary)),
            const SizedBox(height: 4),
            Text(hint, style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          ],
        ),
      ),
    );
  }
}
