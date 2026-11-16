import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 一个 OpenAI 兼容服务的预设。
/// 端点与模型名会随服务商调整，预设只是起点，界面里全部可编辑。
class LookupPreset {
  final String name;
  final String baseUrl;
  final String model;

  const LookupPreset(this.name, this.baseUrl, this.model);
}

const List<LookupPreset> kLookupPresets = [
  LookupPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-flash'),
  LookupPreset(
      '腾讯混元', 'https://api.hunyuan.cloud.tencent.com/v1', 'hunyuan-turbo'),
  LookupPreset(
      '通义千问', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus'),
  LookupPreset('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini'),
  LookupPreset('自定义', '', ''),
];

/// 联网查车型参数所用的服务配置。
/// 密钥只写进手机应用私有目录，**不进代码、不进 APK、不进版本库**。
class LookupConfig {
  final String baseUrl;
  final String apiKey;
  final String model;

  const LookupConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
  });

  bool get isReady =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  String get endpointDescription =>
      baseUrl.trim().isEmpty ? '未设置' : baseUrl.trim();

  LookupConfig copyWith({String? baseUrl, String? apiKey, String? model}) =>
      LookupConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
      );

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
      };

  factory LookupConfig.fromJson(Map<String, dynamic> json) => LookupConfig(
        baseUrl: json['baseUrl'] as String? ?? '',
        apiKey: json['apiKey'] as String? ?? '',
        model: json['model'] as String? ?? '',
      );
}

class LookupConfigStore {
  static const String _fileName = 'lookup_config.json';

  /// 密钥文件存放位置：应用支持目录（应用私有）。
  /// 配合 Android 备份规则（res/xml/backup_rules.xml）排除该文件，
  /// 避免 ADB 备份/还原或换机迁移时把密钥带出设备。
  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  /// 兼容旧版本：早期配置写在 Documents 目录，
  /// 首次读取时迁移到支持目录并删除旧文件，用户无需重新填密钥。
  static Future<File> _resolveFile() async {
    final f = await _file();
    if (await f.exists()) return f;
    try {
      final oldDir = await getApplicationDocumentsDirectory();
      final oldFile = File('${oldDir.path}/$_fileName');
      if (await oldFile.exists()) {
        await f.parent.create(recursive: true);
        await oldFile.rename(f.path);
        return f;
      }
    } catch (_) {
      // 迁移失败按新位置继续，用户可重新保存配置
    }
    return f;
  }

  /// 尽力把密钥文件权限收紧到 0600（仅属主可读写），失败不影响主流程。
  static Future<void> _hardenPermissions(File f) async {
    if (!Platform.isAndroid && !Platform.isLinux && !Platform.isMacOS) return;
    try {
      await Process.run('chmod', ['600', f.path]);
    } catch (_) {}
  }

  static Future<LookupConfig> load() async {
    try {
      final f = await _resolveFile();
      if (!await f.exists()) return const LookupConfig();
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return const LookupConfig();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const LookupConfig();
      return LookupConfig.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // 配置文件坏了不影响 App 主流程，按「未配置」处理即可
      return const LookupConfig();
    }
  }

  static Future<void> save(LookupConfig config) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(config.toJson()));
    await tmp.rename(f.path);
    await _hardenPermissions(f);
  }

  static Future<void> clear() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
  }
}
