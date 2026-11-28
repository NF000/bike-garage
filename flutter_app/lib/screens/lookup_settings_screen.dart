import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../bike_lookup.dart';
import '../lookup_config.dart';
import '../providers.dart';
import '../theme.dart';
import '../web_search.dart';

/// 联网查车型参数的服务设置。
/// 只接受 OpenAI 兼容的 /chat/completions，密钥保存在手机应用私有目录。
class LookupSettingsScreen extends ConsumerStatefulWidget {
  const LookupSettingsScreen({super.key});

  @override
  ConsumerState<LookupSettingsScreen> createState() => _LookupSettingsScreenState();
}

class _LookupSettingsScreenState extends ConsumerState<LookupSettingsScreen> {
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _model = TextEditingController();
  final _searchKey = TextEditingController();

  bool _obscure = true;
  bool _obscureSearch = true;
  bool _testing = false;
  bool _testingSearch = false;
  String? _testResult;
  bool _testOk = false;
  String? _searchTestResult;
  bool _searchTestOk = false;
  int _presetIndex = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _searchKey.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await ref.read(lookupConfigProvider.future);
    if (!mounted) return;
    if (config.baseUrl.trim().isEmpty) {
      // 首次进入：预填第一个预设，用户只需补一个 API Key 就能用。
      // 只是填在输入框里，不落盘，点「保存」才写入本机。
      final preset = kLookupPresets.first;
      _baseUrl.text = preset.baseUrl;
      _model.text = preset.model;
      setState(() => _presetIndex = 0);
    } else {
      _baseUrl.text = config.baseUrl;
      _apiKey.text = config.apiKey;
      _model.text = config.model;
      _searchKey.text = config.searchApiKey;
      setState(() => _presetIndex = _presetIndexFor(config.baseUrl));
    }
  }

  int _presetIndexFor(String url) {
    final trimmed = url.trim();
    for (var i = 0; i < kLookupPresets.length - 1; i++) {
      if (kLookupPresets[i].baseUrl == trimmed) return i;
    }
    return kLookupPresets.length - 1;
  }

  LookupConfig get _current => LookupConfig(
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        searchApiKey: _searchKey.text.trim(),
      );

  void _applyPreset(int index) {
    final preset = kLookupPresets[index];
    setState(() {
      _presetIndex = index;
      if (preset.baseUrl.isNotEmpty) _baseUrl.text = preset.baseUrl;
      if (preset.model.isNotEmpty) _model.text = preset.model;
      _testResult = null;
    });
  }

  Future<void> _test() async {
    if (!_current.isReady) {
      setState(() {
        _testOk = false;
        _testResult = '请先把服务地址、密钥、模型名填完整';
      });
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final message = await BikeLookupService.testConnection(_current);
      if (mounted) {
        setState(() {
          _testOk = true;
          _testResult = message;
        });
      }
    } on BikeLookupException catch (e) {
      if (mounted) {
        setState(() {
          _testOk = false;
          _testResult = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _testOk = false;
          _testResult = '测试失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  /// 用真实车型词试一次搜索，确认 key 可用且有结果返回。
  Future<void> _testSearch() async {
    final key = _searchKey.text.trim();
    if (key.isEmpty) {
      setState(() {
        _searchTestOk = false;
        _searchTestResult = '请先填写 Tavily 搜索密钥';
      });
      return;
    }
    setState(() {
      _testingSearch = true;
      _searchTestResult = null;
    });
    try {
      final sources = await fetchSources(
        apiKey: key,
        brand: 'VOOK',
        model: 'ONE',
      );
      if (mounted) {
        setState(() {
          _searchTestOk = sources.isNotEmpty;
          _searchTestResult = sources.isEmpty
              ? '连接成功，但没搜到资料（检查查询词或额度）'
              : '连接正常，返回 ${sources.length} 条资料：${sources.first.title}';
        });
      }
    } on WebSearchException catch (e) {
      if (mounted) {
        setState(() {
          _searchTestOk = false;
          _searchTestResult = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchTestOk = false;
          _searchTestResult = '测试失败：$e';
        });
      }
    } finally {
      if (mounted) setState(() => _testingSearch = false);
    }
  }

  Future<void> _save() async {
    await ref.read(appActionsProvider).saveLookupConfig(_current);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存到本机')),
    );
    context.pop();
  }

  Future<void> _clearKey() async {
    await ref.read(appActionsProvider).clearLookupConfig();
    if (!mounted) return;
    setState(() {
      _apiKey.clear();
      _searchKey.clear();
      _testResult = '本机配置已清空';
      _searchTestResult = null;
      _testOk = false;
      _searchTestOk = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('联网查询设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('怎么用', style: AppTheme.sectionTitle),
                SizedBox(height: 8),
                Text(
                  '填好大模型服务 + Tavily 搜索密钥。添加车辆时输入品牌型号，'
                  '点「联网查参数」会先搜公开网页，再让模型只依据资料提取参数，'
                  '每条都带来源链接和可信度。',
                  style: TextStyle(fontSize: AppTheme.fsMeta, height: 1.5),
                ),
                SizedBox(height: 8),
                Text(
                  '· 两个密钥都只存在这台手机的应用私有目录，不上传、不打包进 APK。\n'
                  '· 不填搜索密钥也能用，但会退化为「模型凭记忆回答」，准确率明显下降。\n'
                  '· 只有你主动点查询时才会联网，其余功能全部离线可用。\n'
                  '· Tavily 免费额度 1000 次/月，一次查询消耗 1 次。\n'
                  '· 参数带来源可点击核对，低可信度字段会标黄且不默认采用。\n'
                  '· 端点与模型名会随服务商调整，报「模型不存在」时按控制台填写。',
                  style: TextStyle(
                      fontSize: AppTheme.fsMeta,
                      height: 1.6,
                      color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: ValueKey('preset-$_presetIndex'),
            initialValue: _presetIndex,
            decoration: const InputDecoration(
              labelText: '服务预设',
              border: OutlineInputBorder(),
            ),
            items: kLookupPresets
                .asMap()
                .entries
                .map((e) => DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value.name),
                    ))
                .toList(),
            onChanged: (v) => _applyPreset(v ?? 0),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _baseUrl,
            decoration: const InputDecoration(
              labelText: '服务地址 (base url)',
              hintText: 'https://xxx/v1',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _model,
            decoration: const InputDecoration(
              labelText: '模型名',
              hintText: '按服务商控制台填写',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apiKey,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: 'API Key',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                    _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchKey,
            obscureText: _obscureSearch,
            decoration: InputDecoration(
              labelText: 'Tavily 搜索密钥（推荐填写）',
              hintText: 'tvly- 开头，免费 1000 次/月',
              helperText: '不填也能用，但查参准确率会明显下降',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscureSearch
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () =>
                    setState(() => _obscureSearch = !_obscureSearch),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _testingSearch ? null : _testSearch,
              icon: _testingSearch
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.travel_explore, size: 18),
              label: Text(_testingSearch ? '测试中…' : '测试搜索'),
            ),
          ),
          if (_searchTestResult != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _searchTestResult!,
                style: TextStyle(
                  fontSize: AppTheme.fsMeta,
                  color: _searchTestOk ? AppTheme.success : AppTheme.danger,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testing ? null : _test,
                  icon: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering, size: 18),
                  label: Text(_testing ? '测试中…' : '测试连接'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('保存'),
                ),
              ),
            ],
          ),
          if (_testResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _testResult!,
                style: TextStyle(
                  fontSize: AppTheme.fsMeta,
                  color: _testOk ? AppTheme.success : AppTheme.danger,
                ),
              ),
            ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _clearKey,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('清空本机配置'),
          ),
          const Divider(),
          TextButton.icon(
            onPressed: () => context.push('/settings/privacy'),
            icon: const Icon(Icons.privacy_tip_outlined, size: 18),
            label: const Text('隐私与权限说明'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
