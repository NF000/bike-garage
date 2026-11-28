import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'json_file_store.dart';
import 'web_storage.dart';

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
///
/// 检索增强：除了大模型服务（baseUrl/apiKey/model），还支持一个可选的
/// Tavily 搜索 key。没有它时退化为「模型凭记忆回答」的旧行为，不阻断老用户。
class LookupConfig {
  final String baseUrl;
  final String apiKey;
  final String model;

  /// Tavily 搜索服务密钥（tvly- 开头）。为空时不启用联网检索。
  final String searchApiKey;

  const LookupConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.searchApiKey = '',
  });

  bool get isReady =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  bool get isSearchReady => searchApiKey.trim().isNotEmpty;

  String get endpointDescription =>
      baseUrl.trim().isEmpty ? '未设置' : baseUrl.trim();

  LookupConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    String? searchApiKey,
  }) =>
      LookupConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        searchApiKey: searchApiKey ?? this.searchApiKey,
      );

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'searchApiKey': searchApiKey,
      };

  factory LookupConfig.fromJson(Map<String, dynamic> json) => LookupConfig(
        baseUrl: json['baseUrl'] as String? ?? '',
        apiKey: json['apiKey'] as String? ?? '',
        model: json['model'] as String? ?? '',
        // 老配置没有这个字段，兼容读取，不丢已有设置
        searchApiKey: json['searchApiKey'] as String? ?? '',
      );
}

class LookupConfigStore {
  /// 密钥文件存放位置：应用支持目录（应用私有）。
  /// 配合 Android 备份规则（res/xml/backup_rules.xml）排除该文件，
  /// 避免 ADB 备份/还原或换机迁移时把密钥带出设备。
  static const JsonFileStore _storage = JsonFileStore(
    'lookup_config.json',
    directory: JsonDir.support,
  );

  /// 兼容旧版本：早期配置写在 Documents 目录，
  /// 首次读取时迁移到支持目录并删除旧文件，用户无需重新填密钥。
  static Future<void> _migrateIfNeeded() async {
    final target = await _storage.resolve();
    if (await target.exists()) return;
    try {
      final oldDir = await getApplicationDocumentsDirectory();
      final oldFile = File('${oldDir.path}/lookup_config.json');
      if (await oldFile.exists()) {
        await target.parent.create(recursive: true);
        await oldFile.rename(target.path);
      }
    } catch (_) {
      // 迁移失败按新位置继续，用户可重新保存配置
    }
  }

  static Future<LookupConfig> load() async {
    try {
      if (!kIsWeb) await _migrateIfNeeded();
      final raw = await _storage.readRaw();
      if (raw == null || raw.trim().isEmpty) return const LookupConfig();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const LookupConfig();
      return LookupConfig.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // 配置文件坏了不影响 App 主流程，按「未配置」处理即可
      return const LookupConfig();
    }
  }

  static Future<void> save(LookupConfig config) async {
    if (!kIsWeb) {
      // writeRaw 先写同目录 tmp 再 rename，父目录必须存在
      await (await _storage.resolve()).parent.create(recursive: true);
    }
    await _storage.writeRaw(jsonEncode(config.toJson()));
    // 不额外 chmod：Android 应用私有目录按 UID 隔离，外部进程读不到，
    // 起子进程跑 chmod 只是多一次调用 + 一次静默失败（安全剧场）。
  }

  static Future<void> clear() async {
    if (kIsWeb) {
      await webStorageDelete(_storage.webKey);
      return;
    }
    final f = await _storage.resolve();
    if (await f.exists()) await f.delete();
  }
}
