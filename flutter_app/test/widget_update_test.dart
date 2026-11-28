import 'dart:io';

import 'package:bike_garage/models.dart';
import 'package:bike_garage/widget_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 组件刷新链路的回归。
///
/// 真实故障：用户填完位置后桌面组件不再更新，点「更新 / 设为桌面组件」也没反应。
/// 根因是 home_widget 的 updateWidget 只给接收器发广播，而接收器是
/// `exported="false"`，在 MagicOS / EMUI 上这种自我广播会被吞——首次显示正常
/// 是因为系统自己调了 onUpdate。
///
/// 现在主路径是直刷通道 `com.feige.bikegarage/widget`，这里把它钉住：
/// 1. 必须调用 `refresh` 并带上最新数据（含停车位置）；
/// 2. 通道返回的实例数要如实回报给界面；
/// 3. 通道不可用时才回退插件广播。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  late List<MethodCall> pluginCalls;
  late List<MethodCall> widgetCalls;

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  const homeWidget = MethodChannel('home_widget');
  const widgetChannel = MethodChannel('com.feige.bikegarage/widget');

  const bike = Bike(
    id: 'bike_1',
    brand: 'VOOK',
    model: 'ONE',
    category: '公路车',
    year: 2026,
    price: 4999,
    color: '#2d3436',
    description: '',
    specs: {},
    image: kBuiltInWidgetImage,
    location: '小区车棚',
    odometerKm: 1246,
    parkedAt: '商场B2',
  );

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_widget_');
    pluginCalls = [];
    widgetCalls = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProvider, (call) async => docs.path);
    messenger.setMockMethodCallHandler(homeWidget, (call) async {
      pluginCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProvider, null);
    messenger.setMockMethodCallHandler(homeWidget, null);
    messenger.setMockMethodCallHandler(widgetChannel, null);
    docs.deleteSync(recursive: true);
  });

  test('主路径：直刷通道收到 refresh 与最新数据，并回报实例数', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (call) async {
      widgetCalls.add(call);
      return 2; // 桌面上有 4x2 与 2x2 各一个
    });

    final result = await updateBikeWidget(bike);

    expect(result.ok, isTrue);
    expect(result.placed, 2);
    expect(result.message, contains('已更新'));
    expect(widgetCalls.single.method, 'refresh');

    final data = (widgetCalls.single.arguments as Map)['data'] as Map;
    expect(data['bike_name'], 'VOOK ONE');
    expect(data['bike_location'], '小区车棚');
    expect(data['bike_parked_at'], '商场B2',
        reason: '停车位置必须一起推，组件状态行优先显示它');
    expect(data['bike_odo_km'], '1246');

    // 主路径走通时不再依赖插件广播
    expect(
      pluginCalls.where((c) => c.method == 'updateWidget'),
      isEmpty,
      reason: '直刷成功就不该再发那条会被吞掉的广播',
    );
  });

  test('桌面上没有组件时如实回报 0，提示去添加', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (call) async => 0);

    final result = await updateBikeWidget(bike);

    expect(result.ok, isTrue);
    expect(result.placed, 0);
    expect(result.message, contains('还没添加组件'));
  });

  test('通道不可用时回退插件广播', () async {
    // 不注册 widgetChannel 的 handler → MissingPluginException
    final result = await updateBikeWidget(bike);

    expect(result.ok, isTrue);
    final updateCalls =
        pluginCalls.where((c) => c.method == 'updateWidget').toList();
    expect(updateCalls.length, kWidgetReceivers.length,
        reason: '两个尺寸各发一次，不能漏');
    expect(updateCalls.first.arguments['android'], 'BikeWidgetReceiver');
  });

  test('直刷抛错时把原因带回界面，而不是静默成功', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (call) async {
      throw PlatformException(code: 'boom', message: 'updateAppWidget failed');
    });

    final result = await updateBikeWidget(bike);

    expect(result.ok, isFalse);
    expect(result.error, isNotNull);
    expect(result.message, contains('组件更新失败'));
  });
}
