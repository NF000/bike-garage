import 'dart:io';

import 'package:bike_garage/bike_store.dart';
import 'package:bike_garage/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bike_garage/providers.dart';

/// 写操作统一收口后，页面不再手动触发刷新。这里验证「写 → bump → 读端重算」闭环。

void main() {
  test('garageRevisionProvider 初始为 0，bump 后递增', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(garageRevisionProvider), 0);
    container.read(garageRevisionProvider.notifier).bump();
    expect(container.read(garageRevisionProvider), 1);
    container.read(garageRevisionProvider.notifier).bump();
    expect(container.read(garageRevisionProvider), 2);
  });

  test('bump 会让 bikesProvider / ridesProvider 重新取值（invalidate 契约）', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // 监听第一次构建
    final bikesSub = container.listen(bikesProvider, (_, __) {});
    final ridesSub = container.listen(ridesProvider, (_, __) {});
    await container.read(bikesProvider.future);
    await container.read(ridesProvider.future);

    // 记录当前异步值对象，bump 后 provider 应产生新的 AsyncValue 实例
    final beforeBikes = container.read(bikesProvider);
    final beforeRides = container.read(ridesProvider);

    container.read(garageRevisionProvider.notifier).bump();
    await pumpAndSettleProviders(container);

    final afterBikes = container.read(bikesProvider);
    final afterRides = container.read(ridesProvider);
    expect(identical(beforeBikes, afterBikes), isFalse,
        reason: 'bump 后 bikesProvider 应重新构建');
    expect(identical(beforeRides, afterRides), isFalse,
        reason: 'bump 后 ridesProvider 应重新构建');

    bikesSub.close();
    ridesSub.close();
  });
  test('AppActions 写入后自动 bump，读端拿到最新车库数据', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final docs = await Directory.systemTemp.createTemp('bike_actions_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (call) async => docs.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), (call) async => null);
    BikeStore.invalidateCache();

    final container = ProviderContainer();
    addTearDown(() {
      container.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), null);
      BikeStore.invalidateCache();
      docs.deleteSync(recursive: true);
    });

    const bike = Bike(
      id: 'action_test_bike',
      brand: 'Test',
      model: 'Action',
      category: '公路车',
      year: 2026,
      price: 100,
      color: '#000000',
      description: '',
      specs: {'车架': '钢'},
    );

    expect(container.read(garageRevisionProvider), 0);
    final result = await container.read(appActionsProvider).addFromCatalog(bike);
    expect(result.added, isTrue);
    expect(container.read(garageRevisionProvider), 1);

    final bikes = await container.read(bikesProvider.future);
    expect(bikes.map((b) => b.id), contains(bike.id));

    // 重复加入不应产生无谓刷新
    final again = await container.read(appActionsProvider).addFromCatalog(bike);
    expect(again.added, isFalse);
    expect(container.read(garageRevisionProvider), 1);
  });

  test('setWidgetBike 只 bump 绑定版本号，并让 widgetBikeIdProvider 重读', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final docs = await Directory.systemTemp.createTemp('bike_widget_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (call) async => docs.path);
    messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), (call) async => null);
    BikeStore.invalidateCache();

    final container = ProviderContainer();
    addTearDown(() {
      container.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('home_widget'), null);
      BikeStore.invalidateCache();
      docs.deleteSync(recursive: true);
    });

    const bike = Bike(
      id: 'widget_test_bike',
      brand: 'Test',
      model: 'Widget',
      category: '公路车',
      year: 2026,
      price: 100,
      color: '#000000',
      description: '',
      specs: {},
    );

    // 绑定状态读端先取一次，确保它在听这个版本号
    final sub = container.listen(widgetBikeIdProvider, (_, __) {});
    await container.read(widgetBikeIdProvider.future);

    expect(container.read(widgetBindingRevisionProvider), 0);
    expect(container.read(garageRevisionProvider), 0);

    await container.read(appActionsProvider).setWidgetBike(bike);

    // 只动绑定版本，车库版本不动：否则一个 id 变化会连带重算车库/骑行/保养
    expect(container.read(widgetBindingRevisionProvider), 1);
    expect(container.read(garageRevisionProvider), 0);
    await container.read(widgetBikeIdProvider.future);

    sub.close();
  });

}

/// 等待 provider 的异步重建完成。
Future<void> pumpAndSettleProviders(ProviderContainer container) async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final b = container.read(bikesProvider);
    final r = container.read(ridesProvider);
    if (!b.isLoading && !r.isLoading) return;
  }
}
