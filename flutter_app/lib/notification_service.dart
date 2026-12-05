import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import 'bike_store.dart';
import 'maintenance.dart';
import 'notification_content.dart';

/// 保养提醒通知服务。
///
/// 设计要点：
/// - 纯通知内容 / 去重逻辑在 [notification_content.dart]，本文件只负责插件与文件 IO；
/// - 用 WorkManager 每天后台跑一次，读本地 JSON 算到期项后发本地通知，全程不联网；
/// - 「每天 + 相同到期组合」只提醒一次，指纹写到应用私有目录的 notification_sent.json，
///   跨天自动清空；用户做了保养导致指纹变化，当天也会再提醒一次（状态确实变了）。
/// - 点击通知把车辆 id 作为 payload 带出，由 main.dart 解析后走 go_router 深链。

const String kMaintenanceTask = 'checkMaintenanceDue';
const String _channelId = 'bike_maintenance';
const String _channelName = '保养提醒';
const String _sentFile = 'notification_sent.json';

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();

/// 供 main.dart 注册点击回调：把 payload 交给调用方处理。
typedef NotificationTapHandler = void Function(String? payload);

/// 通知初始化的第一阶段：**只注册点击回调**。
///
/// 必须从 main() 在 runApp 前调用，且不 await 后台注册：
/// 冷启动时用户点通知，回调若还没注册就会丢事件。这一步只有一次插件初始化，
/// 代价远低于原来的「初始化 + channel + WorkManager 注册」四连 await。
///
/// Re-entrant：多次调用只会真正 initialize 一次，参数里的 onTap 总能更新到最新。
Future<void> registerNotificationTap({
  NotificationTapHandler? onTap,
}) async {
  if (kIsWeb) return;
  try {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();
    await _notifications.initialize(
      settings: const InitializationSettings(
          android: androidSettings, iOS: darwinSettings),
      onDidReceiveNotificationResponse: (response) =>
          onTap?.call(response.payload),
    );
  } catch (e) {
    _log('registerNotificationTap skipped: $e');
  }
}

/// 通知初始化的第二阶段：**通知渠道 + WorkManager 周期任务**。
///
/// 放到首帧后执行，不再阻塞 UI。权限仍由用户主动触发
/// （见 requestNotificationPermission），这里绝不申请。
Future<void> initNotificationScheduler() async {
  if (kIsWeb) return;
  try {
    // Android 8+ 需要 channel；Android 13+ 还需运行时授权。
    const channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: '车辆保养到期与临近提醒',
      importance: Importance.defaultImportance,
    );
    await _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      'bike_maintenance_daily',
      kMaintenanceTask,
      frequency: const Duration(hours: 24),
      initialDelay: const Duration(minutes: 2),
      constraints: Constraints(
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        networkType: NetworkType.notRequired,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (e) {
    // 通知是增强功能，任何平台差异都不能挡住 App 启动。
    _log('initNotificationScheduler skipped: $e');
  }
}

/// 兼容旧调用：完整初始化（回调 + 调度）。仅在不需要拆分启动路径时使用。
Future<void> initNotifications({
  NotificationTapHandler? onTap,
}) async {
  await registerNotificationTap(onTap: onTap);
  await initNotificationScheduler();
}

/// 通知是否已授权（Android 13+ 需要运行时授权；更低版本恒为 true）。
/// 未授权时 App 里只是不弹提醒，其余功能不受影响。
Future<bool> notificationsEnabled() async {
  if (kIsWeb) return false;
  try {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    return await android.areNotificationsEnabled() ?? false;
  } catch (_) {
    return false;
  }
}

/// 由用户主动触发（「我的车库」里的开启入口）才申请权限。
/// 返回是否已获得授权。
Future<bool> requestNotificationPermission() async {
  if (kIsWeb) return false;
  try {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    final granted = await android.requestNotificationsPermission();
    if (granted == true) return true;
    // Android 13+ 的返回值在部分 ROM 上不可靠，回读一次实际状态。
    return await android.areNotificationsEnabled() ?? false;
  } catch (_) {
    return false;
  }
}

/// 后台任务回调必须是顶层函数并标注 entry-point，否则 R8 会裁掉。
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != kMaintenanceTask) return true;
    try {
      await checkAndNotify();
    } catch (e) {
      _log('background check failed: $e');
    }
    return true; // 永远返回成功，避免系统因偶发失败提高重试频率
  });
}

/// 读取本地数据 → 算待提醒项 → 去重 → 发通知。前台启动与后台任务共用。
Future<void> checkAndNotify({DateTime? now}) async {
  // Web 测试模式没有本地通知插件；数据层照常工作，只是不弹系统通知。
  if (kIsWeb) return;
  final at = now ?? DateTime.now();
  final bikes = await BikeStore.load();
  final items = await MaintenanceItemStore.load();
  if (bikes.isEmpty || items.isEmpty) return;

  final candidates = buildMaintenanceNotices(bikes, items, now: at);
  if (candidates.isEmpty) {
    await _clearSent();
    return;
  }

  final sent = await _readSent(at);
  final toSend = filterNotices(candidates, sent);
  if (toSend.isEmpty) return;

  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: '车辆保养到期与临近提醒',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      icon: '@mipmap/ic_launcher',
    ),
    iOS: DarwinNotificationDetails(),
  );

  final newSent = <String>{...sent};
  for (final notice in toSend) {
    try {
      // payload 只带车 id，点击后由 main.dart 走 /detail/:id 路由。
      final bikeId = bikes
          .firstWhere(
            (b) => stableHash('maintenance|${b.id}') == notice.id,
            orElse: () => bikes.first,
          )
          .id;
      await _notifications.show(
        id: notice.id,
        title: notice.title,
        body: notice.body,
        notificationDetails: details,
        payload: bikeId,
      );
      newSent.add(notice.fingerprint);
    } catch (e) {
      _log('show notice failed: $e');
    }
  }
  await _writeSent(at, newSent);
}

Future<File> _sentFileHandle() async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/$_sentFile');
}

/// 跨天清空：文件里存的是发送当天的日期；日期不同则从空集合开始。
Future<Set<String>> _readSent(DateTime now) async {
  try {
    final f = await _sentFileHandle();
    if (!await f.exists()) return <String>{};
    final raw = await f.readAsString();
    if (raw.trim().isEmpty) return <String>{};
    final decoded = _decodeSent(raw);
    final day = '${now.year}-${now.month}-${now.day}';
    return (decoded[day] ?? <String>[]).toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<void> _writeSent(DateTime now, Set<String> sent) async {
  try {
    final f = await _sentFileHandle();
    final day = '${now.year}-${now.month}-${now.day}';
    final raw = await f.readAsString().catchError((_) => '{}');
    final decoded = _decodeSent(raw);
    decoded
      ..clear()
      ..[day] = sent.toList();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(_encodeSent(decoded));
    await tmp.rename(f.path);
  } catch (e) {
    _log('write sent state failed: $e');
  }
}

Future<void> _clearSent() async {
  try {
    final f = await _sentFileHandle();
    if (await f.exists()) await f.writeAsString('{}');
  } catch (_) {}
}

Map<String, List<String>> _decodeSent(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return <String, List<String>>{};
    return decoded.map(
      (k, v) => MapEntry(
        '$k',
        v is List ? v.map((e) => '$e').toList() : <String>[],
      ),
    );
  } catch (_) {
    return <String, List<String>>{};
  }
}

String _encodeSent(Map<String, List<String>> data) => jsonEncode(data);

void _log(String message) {
  // 后台 isolate 里没有 Flutter binding，print 是唯一可靠的日志出口。
  // ignore: avoid_print
  print('[bike_notification] $message');
}
