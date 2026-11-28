import 'package:dio/dio.dart';

import 'lookup_config.dart';

/// 骑行建议 AI（第四阶段）。
///
/// 设计约束（与车型查询 bike_lookup 一致）：
/// - 只在用户已配置 OpenAI 兼容服务时启用；未配置返回 null，UI 优雅降级；
/// - 不内置任何端点 / 密钥，配置读自 LookupConfig（用户私有目录，不进包不进备份）；
/// - 仅 HTTPS、拒绝重定向、输入只传聚合数字不传个人隐私；
/// - 错误一律转成用户可读文案，不暴露底层异常细节。
class RideAdviceException implements Exception {
  final String message;
  const RideAdviceException(this.message);
  @override
  String toString() => message;
}

/// 传给模型的骑行摘要（纯数据，无姓名/位置等隐私）。
class RideSummary {
  final int totalKm;
  final int monthKm;
  final int rideCount;
  final List<({String name, int km})> perBike;

  const RideSummary({
    required this.totalKm,
    required this.monthKm,
    required this.rideCount,
    required this.perBike,
  });

  /// 组装成给模型的紧凑文本。数字做上限裁剪，避免异常大值浪费 token。
  String toPromptText() {
    final bikes = perBike.take(5).map((b) {
      final name = b.name.length > 24 ? '${b.name.substring(0, 24)}…' : b.name;
      return '$name ${b.km}km';
    }).join('、');
    return '累计 ${_cap(totalKm)}km，本月 ${_cap(monthKm)}km，'
        '共 ${_cap(rideCount)} 次骑行。各车：$bikes';
  }

  static int _cap(int v) => v.clamp(0, 1000000);
}

/// 无需联网的本地兜底建议（纯函数、可单测）。
/// 无密钥配置时用它，保证「骑行建议」入口永远有内容可展示，而不是空/error。
String localRideAdvice(RideSummary s) {
  if (s.rideCount == 0) {
    return '还没有骑行记录。先出门骑一趟，数据积累起来才有靠谱的建议。';
  }
  if (s.monthKm == 0) {
    return '这个月还没开张。挑个天气好的日子，先从短途恢复节奏。';
  }
  final perRide = s.monthKm / s.rideCount;
  if (perRide >= 40) {
    return '本月单次平均 ${perRide.round()} km，强度不低。注意补给与恢复，'
        '留出一天轻松骑。';
  }
  if (s.totalKm >= 1000) {
    return '累计里程已过千公里。检查一下链条磨损和刹车皮，别让保养落后于里程。';
  }
  return '保持当前节奏就好。本月 ${s.monthKm} km 分布平稳，'
      '可以试着把单次里程再加一点点。';
}

class RideAdviceService {
  static const String _systemPrompt = '''
你是简洁的骑行教练。根据用户的骑行摘要，给一条 60 字以内的中文建议。
只输出建议正文，不要 markdown、不要解释、不要寒暄。
聚焦安全、节奏或养护时机，不要推销装备。数字不要编造。
''';

  /// 取一条骑行建议。未配置服务时返回 null（调用方据此隐藏入口/展示本地兜底）。
  static Future<String?> fetch({
    required LookupConfig config,
    required RideSummary summary,
  }) async {
    if (!config.isReady) return null;

    final base = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse('$base/chat/completions');
    // 与车型查询同款安全底线：仅 HTTPS，杜绝明文传输密钥
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      throw const RideAdviceException('服务地址必须以 https:// 开头');
    }

    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 45),
      // 关键：禁止自动跟随重定向，防止 Authorization 头外泄到重定向目标
      followRedirects: false,
      validateStatus: (status) => status != null && status < 300,
    ));

    try {
      final resp = await dio.post<Map<String, dynamic>>(
        uri.toString(),
        data: {
          'model': config.model.trim(),
          'messages': [
            {'role': 'system', 'content': _systemPrompt},
            {'role': 'user', 'content': summary.toPromptText()},
          ],
          'stream': false,
          'temperature': 0.7,
          'max_tokens': 200,
        },
        options: Options(headers: {
          'Authorization': 'Bearer ${config.apiKey.trim()}',
          'Content-Type': 'application/json; charset=utf-8',
        }),
      );

      final content = _extractContent(resp.data);
      return content.isEmpty ? null : content;
    } on DioException catch (e) {
      // 显式拦截 3xx：dio 在 followRedirects=false 时会把 3xx 当作成功响应之外的情况，
      // 这里再兜一层，确保任何重定向都不被当成有效结果、也不泄露密钥。
      final status = e.response?.statusCode;
      if (status != null && status >= 300 && status < 400) {
        throw const RideAdviceException('服务返回重定向，已阻止以保护密钥');
      }
      throw RideAdviceException(_friendlyError(e));
    } on RideAdviceException {
      rethrow;
    } catch (_) {
      throw const RideAdviceException('生成建议失败，请稍后重试');
    } finally {
      dio.close();
    }
  }

  static String _extractContent(Map<String, dynamic>? data) {
    final choices = data?['choices'];
    if (choices is! List || choices.isEmpty) return '';
    final first = choices.first;
    if (first is! Map) return '';
    final message = first['message'];
    if (message is! Map) return '';
    final content = message['content'];
    if (content is! String) return '';
    var s = content.trim();
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```(?:markdown|md|text)?\s*'), '');
      s = s.replaceFirst(RegExp(r'\s*```\s*$'), '');
    }
    return s.length > 200 ? s.substring(0, 200) : s;
  }

  static String _friendlyError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '请求超时，稍后再试';
      case DioExceptionType.connectionError:
        return '连不上服务，检查网络';
      default:
        final status = e.response?.statusCode;
        if (status == 401 || status == 403) return '密钥无效或没有权限';
        if (status == 429) return '调用太频繁或额度不足';
        if (status != null && status >= 500) return '服务暂时不可用';
        return '生成建议失败，稍后重试';
    }
  }
}
