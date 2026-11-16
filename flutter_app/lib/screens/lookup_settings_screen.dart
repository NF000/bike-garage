import 'package:flutter/material.dart';

import '../bike_lookup.dart';
import '../lookup_config.dart';
import '../theme.dart';
import 'privacy_screen.dart';

/// 联网查车型参数的服务设置。
/// 只接受 OpenAI 兼容的 /chat/completions，密钥保存在手机应用私有目录。
class LookupSettingsScreen extends StatefulWidget {
  const LookupSettingsScreen({super.key});

  @override
  State<LookupSettingsScreen> createState() => _LookupSettingsScreenState();
}

class _LookupSettingsScreenState extends State<LookupSettingsScreen> {
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _model = TextEditingController();

  bool _obscure = true;
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;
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
    super.dispose();
  }

  Future<void> _load() async {
    final config = await LookupConfigStore.load();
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

  Future<void> _save() async {
    await LookupConfigStore.save(_current);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存到本机')),
    );
    Navigator.pop(context);
  }

  Future<void> _clearKey() async {
    await LookupConfigStore.clear();
    if (!mounted) return;
    setState(() {
      _apiKey.clear();
      _testResult = '本机配置已清空';
      _testOk = false;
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
                  '填好任意一家 OpenAI 兼容大模型服务的地址、密钥、模型名。'
                  '之后在添加车辆页输入品牌型号，点「联网查参数」即可自动填充。',
                  style: TextStyle(fontSize: 13, height: 1.5),
                ),
                SizedBox(height: 8),
                Text(
                  '· 密钥只存在这台手机的应用私有目录，不上传、不打包进 APK。\n'
                  '· 只有你主动点查询时才会联网，其余功能全部离线可用。\n'
                  '· 调用会产生你所在服务商的费用。\n'
                  '· 参数由模型给出，可能与实车有出入，保存前请核对。\n'
                  '· 端点与模型名会随服务商调整，报「模型不存在」时按控制台填写。',
                  style: TextStyle(
                      fontSize: 13,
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
          const SizedBox(height: 16),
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
                  fontSize: 13,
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
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const PrivacyScreen(),
              ),
            ),
            icon: const Icon(Icons.privacy_tip_outlined, size: 18),
            label: const Text('隐私与权限说明'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
