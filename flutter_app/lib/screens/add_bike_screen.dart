import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../bike_lookup.dart';
import '../garage_actions.dart';
import '../local_data.dart';
import '../models.dart';
import '../providers.dart';
import '../theme.dart';

/// 手动配置一辆自行车：
/// - 基础信息手动填写（品牌/型号必填）；
/// - 参数可来自本地车型库，或联网让大模型检索后自动填充；
/// - 图片：从相册上传，或按品牌型号搜内置车型库预填；
/// - 配置参数：始终可手动增删，AI 结果只做「建议」，需用户确认后写入。
/// 传入 [initial] 时为编辑模式（预填资料，保存覆盖原记录）。
/// 路由：`/add-bike` 新建，`/bike/:id/edit` 编辑（由路由层解析 initial）。
/// 保存成功后直接 pop 回上一页；车库刷新由 appActionsProvider bump 驱动。
class AddBikeScreen extends ConsumerStatefulWidget {
  /// 编辑模式下传入的原始车辆
  final Bike? initial;

  const AddBikeScreen({this.initial, super.key});

  @override
  ConsumerState<AddBikeScreen> createState() => _AddBikeScreenState();
}

class _AddBikeScreenState extends ConsumerState<AddBikeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _price = TextEditingController();
  final _year = TextEditingController(text: '${DateTime.now().year}');
  final _desc = TextEditingController();

  String _category = '公路车';
  String _color = '#2d3436';
  String? _imagePath;
  String? _editingId;

  final _location = TextEditingController();
  final _odo = TextEditingController();
  final _specKey = TextEditingController();
  final _specValue = TextEditingController();
  final List<MapEntry<String, String>> _specs = [];

  /// 本次页面会话里通过相册导入的图片路径（用于取消/换图时清理孤儿文件）
  final List<String> _sessionImports = [];
  bool _saved = false;
  bool _lookupBusy = false;
  bool _specFromAi = false;

  static const _categories = [
    '公路车',
    '山地车',
    '电动助力',
    '智能骑行',
    'gravel 碎石车',
    '童车',
    '其他'
  ];
  static const _colorOptions = {
    '#2d3436': '炭黑',
    '#ffffff': '珍珠白',
    '#0a3d62': '深海蓝',
    '#b71540': '竞速红',
    '#079992': '松石绿',
    '#f7b731': '活力黄',
    '#e15f41': '珊瑚橙',
  };

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _editingId = initial.id;
      _brand.text = initial.brand;
      _model.text = initial.model;
      _price.text = '${initial.price}';
      _year.text = '${initial.year}';
      _desc.text = initial.description;
      _category = initial.category;
      _color = initial.color;
      _imagePath = initial.image;
      _location.text = initial.location;
      _odo.text = initial.odometerKm > 0 ? '${initial.odometerKm}' : '';
      _specs.addAll(initial.specs.entries);
      _specFromAi = initial.specsFromAi;
    }
  }

  @override
  void dispose() {
    _brand.dispose();
    _model.dispose();
    _price.dispose();
    _year.dispose();
    _desc.dispose();
    _location.dispose();
    _odo.dispose();
    _specKey.dispose();
    _specValue.dispose();
    // 页面关闭且未保存：本次导入的图片都是孤儿文件，清掉
    if (!_saved && !kIsWeb) {
      for (final path in _sessionImports) {
        try {
          File(path).deleteSync();
        } catch (_) {}
      }
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 88,
      );
      if (x == null) return;
      final saved = await ref.read(appActionsProvider).importImage(x.path);
      _sessionImports.add(saved);
      // 会话内换图：上一张刚导入但还没保存的图立即清理
      final previous = _imagePath;
      if (previous != null &&
          _sessionImports.contains(previous) &&
          previous != saved) {
        if (!kIsWeb) {
          try {
            File(previous).deleteSync();
          } catch (_) {}
        }
        _sessionImports.remove(previous);
      }
      if (!mounted) return;
      setState(() => _imagePath = saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('选图失败: $e')));
      }
    }
  }

  /// 按品牌/型号搜内置车型库，选中后预填资料（配置参数仍全手动）
  Future<void> _autoSearch() async {
    final query = '${_brand.text} ${_model.text}'.trim();
    final results = lookupBikes(query);
    if (!mounted) return;
    final picked = await showModalBottomSheet<Bike>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: results.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('车型库里没有匹配的车，试试联网查参数'),
              )
            : ListView(
                shrinkWrap: true,
                children: results
                    .map((b) => ListTile(
                          leading: const Icon(Icons.directions_bike_outlined,
                              size: 20, color: AppTheme.textSecondary),
                          title: Text(b.displayName),
                          subtitle: Text('${b.category} · ¥${b.price}'),
                          onTap: () => Navigator.pop(ctx, b),
                        ))
                    .toList(),
              ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _brand.text = picked.brand;
      _model.text = picked.model;
      _category = picked.category;
      _year.text = '${picked.year}';
      _price.text = '${picked.price}';
      _color = picked.color;
      _desc.text = picked.description;
      // 图片用内置官方图；若用户已手动上传则保留用户的选择
      _imagePath ??= picked.image;
    });
  }

  /// 输入品牌 + 型号 → 调大模型拿结构化参数 → 预览确认 → 填充表单。
  /// 绝不覆盖用户的实况数据：已上传图片、已行驶里程、常驻位置、停车位置。
  Future<void> _lookupOnline() async {
    final brand = _brand.text.trim();
    final model = _model.text.trim();
    if (brand.isEmpty || model.isEmpty) {
      _snack('请先填好品牌和型号，再联网查询');
      return;
    }
    final config = await ref.read(lookupConfigProvider.future);
    if (!config.isReady) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('还没配置大模型服务'),
          content: const Text('联网查参数需要一个 OpenAI 兼容服务的地址和密钥。'
              '现在去设置？设置好后回来再点一次查询。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('稍后')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('去设置')),
          ],
        ),
      );
      if (go == true && mounted) {
        context.push('/settings');
      }
      return;
    }

    setState(() => _lookupBusy = true);
    try {
      final suggestion = await BikeLookupService.fetch(
        config: config,
        brand: brand,
        model: model,
      );
      if (!mounted) return;
      final accepted = await _showSuggestion(suggestion);
      if (accepted != true || !mounted) return;
      var skipped = 0;
      setState(() {
        if (suggestion.brand.isNotEmpty) _brand.text = suggestion.brand;
        if (suggestion.model.isNotEmpty) _model.text = suggestion.model;
        _category = suggestion.category;
        _year.text = '${suggestion.year}';
        if (suggestion.price > 0) _price.text = '${suggestion.price}';
        if (suggestion.description.isNotEmpty) {
          _desc.text = suggestion.description;
        }
        // 低可信度（无来源 / 模型自评 low）的参数不自动填入，
        // 只在预览里展示供用户对照实车手动录入，避免误采纳。
        for (final entry in suggestion.specs.entries) {
          final fact = suggestion.facts[entry.key];
          if (fact != null && fact.isLowFor(suggestion.usedSearch)) {
            skipped++;
            continue;
          }
          // 同名参数覆盖、新参数追加，用户之前手填的条目不会丢
          final index = _specs.indexWhere((e) => e.key == entry.key);
          if (index >= 0) {
            _specs[index] = MapEntry(entry.key, entry.value);
          } else {
            _specs.add(MapEntry(entry.key, entry.value));
          }
        }
        _specFromAi = true;
      });
      _snack(skipped > 0
          ? '已填充，$skipped 条低可信参数未自动采用，请对照实车手动录入'
          : '已填充，请核对');
    } on BikeLookupException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('查询失败：$e');
    } finally {
      if (mounted) setState(() => _lookupBusy = false);
    }
  }

  Future<bool?> _showSuggestion(BikeSuggestion s) => showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('查询结果',
                    style: TextStyle(
                        fontSize: AppTheme.fsTitle,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  s.usedSearch
                      ? '参数从 ${s.sources.length} 条公开网页资料中提取，请与实车核对'
                      : '未联网检索，参数由模型凭记忆生成，请重点核对',
                  style: TextStyle(
                      fontSize: AppTheme.fsMeta,
                      color: s.usedSearch ? AppTheme.success : AppTheme.warning),
                ),
                if (s.searchError.isNotEmpty && !s.usedSearch)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '原因：${s.searchError}（到「联网查询设置」检查搜索密钥）',
                      style: const TextStyle(
                          fontSize: 12, color: AppTheme.warning),
                    ),
                  ),
                if (s.confidence.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '整体可信度：${_confidenceLabel(s.confidence)}',
                      style: const TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ),
                const SizedBox(height: 14),
                _previewRow('类别', s.category),
                _previewRow('年份', '${s.year}'),
                _previewRow('参考价格', s.price > 0 ? '¥${s.price}' : '未给出'),
                if (s.description.isNotEmpty) _previewRow('简介', s.description),
                const Divider(height: 20),
                const Text('配置参数',
                    style: TextStyle(
                        fontSize: AppTheme.fsBody,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                if (s.specs.isEmpty)
                  const Text('模型没有给出具体参数',
                      style: TextStyle(
                          fontSize: AppTheme.fsMeta, color: AppTheme.textHint))
                else
                  ...s.specs.entries.map((e) {
                    final fact = s.facts[e.key];
                    final low = fact?.isLowFor(s.usedSearch) ?? false;
                    final line = StringBuffer(e.value);
                    if (fact != null && fact.source > 0) {
                      line.write('  [来源 ${fact.source}]');
                    }
                    if (fact != null && fact.confidence.isNotEmpty) {
                      line.write(' · ${_confidenceLabel(fact.confidence)}');
                    }
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                              width: 92,
                              child: Text(e.key,
                                  style: const TextStyle(
                                      fontSize: AppTheme.fsMeta,
                                      color: AppTheme.textSecondary))),
                          Expanded(
                            child: Text(line.toString(),
                                style: TextStyle(
                                    fontSize: AppTheme.fsMeta,
                                    color: low
                                        ? AppTheme.warning
                                        : AppTheme.textPrimary)),
                          ),
                        ],
                      ),
                    );
                  }),
                if (s.sources.isNotEmpty) ...[
                  const Divider(height: 20),
                  const Text('资料来源（长按可复制链接）',
                      style: TextStyle(
                          fontSize: AppTheme.fsBody,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  ...s.sources.map((src) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: SelectableText(
                          '[${src.id}] ${src.title.isEmpty ? src.url : src.title}\n${src.url}',
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      )),
                ],
                const SizedBox(height: 12),
                const Text(
                  '标黄的低可信参数不会自动填入，请对照实车手动录入。'
                  '采用后不覆盖图片、里程和位置。',
                  style: TextStyle(
                      fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('采用'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消'),
                ),
              ],
            ),
          ),
        ),
      );

  /// 把模型返回的置信度翻译成界面文案，兼容中英文取值。
  String _confidenceLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'high':
      case '高':
        return '高';
      case 'low':
      case '低':
        return '低';
      case 'medium':
      case '中':
        return '中';
      default:
        return raw;
    }
  }

  Widget _previewRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 92,
                child: Text(label,
                    style: const TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary))),
            Expanded(
                child: Text(value,
                    style: const TextStyle(fontSize: AppTheme.fsMeta))),
          ],
        ),
      );

  void _snack(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  void _addSpec() {
    final k = _specKey.text.trim();
    final v = _specValue.text.trim();
    if (k.isEmpty || v.isEmpty) return;
    setState(() {
      _specs.add(MapEntry(k, v));
      _specKey.clear();
      _specValue.clear();
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final brand = _brand.text.trim();
    final model = _model.text.trim();
    final newImage = _imagePath;
    final oldImage = widget.initial?.image;

    final saved = buildBikeForSave(
      base: widget.initial,
      id: _editingId ?? '',
      brand: brand,
      model: model,
      category: _category,
      year: int.tryParse(_year.text.trim()) ?? DateTime.now().year,
      price: int.tryParse(_price.text.trim()) ?? 0,
      color: _color,
      description: _desc.text.trim(),
      specs: Map.fromEntries(_specs),
      image: newImage,
      location: _location.text.trim(),
      odometerKm: int.tryParse(_odo.text.trim()) ?? 0,
      fromAi: _specFromAi,
    );
    await ref.read(appActionsProvider).saveBike(
          saved,
          oldImage: _editingId != null ? oldImage : null,
        );
    if (mounted) {
      _saved = true;
      _snack('已保存 $brand $model，可在「我的车库」中查看');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? '添加自行车' : '编辑自行车')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_specFromAi)
              NoticeBar(
                icon: Icons.info_outlined,
                text: '参数由模型生成，核对后再保存',
                onTap: () => setState(() => _specFromAi = false),
              ),
            const SizedBox(height: 16),
            // ---------- 图片 ----------
            Center(
              child: Column(
                children: [
                  GestureDetector(
                    onTap: _pickImage,
                    child: Container(
                      width: 220,
                      height: 150,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTheme.rImage),
                        color: AppTheme.imageBackdrop,
                        border: Border.all(color: AppTheme.border, width: 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _imagePath == null
                          ? const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_photo_alternate_outlined,
                                    size: 36, color: AppTheme.textSecondary),
                                SizedBox(height: 6),
                                Text('上传自行车图片',
                                    style: TextStyle(
                                        color: AppTheme.textSecondary)),
                              ],
                            )
                          : _imagePath!.startsWith('assets/')
                              ? Image.asset(_imagePath!, fit: BoxFit.contain)
                              : kIsWeb &&
                                      (_imagePath!.startsWith('blob:') ||
                                          _imagePath!.startsWith('http:') ||
                                          _imagePath!.startsWith('https:'))
                                  ? Image.network(_imagePath!,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Icon(
                                          Icons.broken_image_outlined))
                                  : Image.file(
                                      File(_imagePath!),
                                      fit: BoxFit.contain,
                                    ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickImage,
                        icon:
                            const Icon(Icons.photo_library_outlined, size: 18),
                        label: const Text('相册上传'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _autoSearch,
                        icon: const Icon(Icons.list_alt_outlined, size: 18),
                        label: const Text('本地车型库'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            // ---------- 基础信息 ----------
            const Text('基础信息', style: AppTheme.sectionTitle),
            const SizedBox(height: 12),
            TextFormField(
              controller: _brand,
              decoration: const InputDecoration(
                  labelText: '品牌 *', hintText: '如 VOOK / Trek / 喜德盛'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请填写品牌' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _model,
              decoration: const InputDecoration(
                  labelText: '型号 *', hintText: '如 ONE / Emonda SL 6'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请填写型号' : null,
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: _lookupBusy ? '正在查询…' : '联网查参数并填充',
              icon: Icons.cloud_download_outlined,
              busy: _lookupBusy,
              onPressed: _lookupBusy ? null : _lookupOnline,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: '类别'),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _category = v ?? _category),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _year,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '年份'),
                    validator: (v) =>
                        int.tryParse(v ?? '') == null ? '请填数字年份' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: '价格 (¥)', prefixText: '¥ '),
                    validator: (v) =>
                        int.tryParse(v ?? '') == null ? '请填数字价格' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _color,
                    decoration: const InputDecoration(labelText: '主色'),
                    items: _colorOptions.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 8,
                                    backgroundColor: Color(int.parse(
                                        'ff${e.key.replaceFirst('#', '')}',
                                        radix: 16)),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(e.value),
                                ],
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _color = v ?? _color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _odo,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: '已行驶里程 (km)', hintText: '如 120'),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return null;
                      return int.tryParse(t) == null ? '请填数字' : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _location,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                        labelText: '常驻位置', hintText: '如 小区车棚'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _desc,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: '描述', hintText: '简单介绍这辆车…'),
            ),
            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),
            // ---------- 配置参数 ----------
            const Text('配置参数', style: AppTheme.sectionTitle),
            const SizedBox(height: 8),
            if (_specs.isNotEmpty)
              ..._specs.map((e) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.tune_outlined,
                        size: 18, color: AppTheme.textSecondary),
                    title: Text(e.key,
                        style: const TextStyle(
                            fontSize: AppTheme.fsMeta,
                            color: AppTheme.textPrimary)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(e.value,
                            style: const TextStyle(
                                fontSize: AppTheme.fsMeta,
                                color: AppTheme.textSecondary)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _specs.remove(e)),
                        ),
                      ],
                    ),
                  )),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _specKey,
                    decoration: const InputDecoration(
                        isDense: true,
                        hintText: '参数名，如 车架',
                        border: OutlineInputBorder()),
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 4)),
                Expanded(
                  child: TextField(
                    controller: _specValue,
                    decoration: const InputDecoration(
                        isDense: true,
                        hintText: '参数值，如 碳纤维',
                        border: OutlineInputBorder()),
                    onSubmitted: (_) => _addSpec(),
                  ),
                ),
                IconButton(
                  onPressed: _addSpec,
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: '添加参数',
                ),
              ],
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: '保存到我的车库',
              icon: Icons.check,
              onPressed: _save,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
