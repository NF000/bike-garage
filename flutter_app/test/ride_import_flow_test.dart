import 'dart:io';

import 'package:bike_garage/bike_store.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/providers.dart';
import 'package:bike_garage/ride_import.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 导入落库的契约：
/// 1. 里程加进车辆、写入一条带来源的骑行日志、摊到保养项；
/// 2. 同一份文件（同指纹）再导一次必须跳过，不能把里程翻倍；
/// 3. 日期用文件里的开始时间，而不是「现在」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  const homeWidget = MethodChannel('home_widget');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_import_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => docs.path);
    messenger.setMockMethodCallHandler(homeWidget, (call) async => null);
    BikeStore.invalidateCache();
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(homeWidget, null);
    BikeStore.invalidateCache();
    docs.deleteSync(recursive: true);
  });

  const bike = Bike(
    id: 'import_bike',
    brand: 'VOOK',
    model: 'ONE',
    category: '公路车',
    year: 2026,
    price: 4999,
    color: '#2d3436',
    description: '',
    specs: {},
    odometerKm: 100,
  );

  final startedAt = DateTime(2026, 11, 20, 8, 15);

  ImportedRide ride({String fingerprint = 'abc123'}) => ImportedRide(
        fileName: 'morning.gpx',
        format: 'gpx',
        km: 23.4,
        startedAt: startedAt,
        sport: 'cycling',
        fingerprint: fingerprint,
      );

  Future<ProviderContainer> containerWithBike() async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(appActionsProvider).saveBike(bike);
    return container;
  }

  test('导入一次：加里程 + 写日志 + 摊保养', () async {
    final container = await containerWithBike();
    final before = container.read(garageRevisionProvider);

    final outcome =
        await container.read(appActionsProvider).importRide(bike, ride());

    expect(outcome.duplicated, isFalse);
    expect(outcome.km, 23, reason: '23.4 km 按整数口径记 23');
    expect(outcome.bike.odometerKm, 123);
    expect(container.read(garageRevisionProvider), before + 1);

    final rides = await RideStore.load();
    expect(rides.length, 1);
    expect(rides.first.km, 23);
    expect(rides.first.source, 'gpx:abc123');
    expect(rides.first.isImported, isTrue);
    expect(rides.first.millis, startedAt.millisecondsSinceEpoch,
        reason: '日期应该用文件里的开始时间');

    final items = await MaintenanceItemStore.loadForBike(bike.id);
    expect(items, isNotEmpty);
    expect(items.every((it) => it.km == 23), isTrue,
        reason: '导入的里程要摊到全部保养项');
  });

  test('同一文件再导一次：跳过，里程不变', () async {
    final container = await containerWithBike();
    await container.read(appActionsProvider).importRide(bike, ride());

    final again = await container.read(appActionsProvider).importRide(
          bike.copyWith(odometerKm: 123),
          ride(),
        );

    expect(again.duplicated, isTrue);
    final bikes = await BikeStore.load();
    expect(bikes.single.odometerKm, 123, reason: '重复导入不能加里程');
    expect((await RideStore.load()).length, 1);
  });

  test('不同文件（不同指纹）可以各导一次', () async {
    final container = await containerWithBike();
    await container.read(appActionsProvider).importRide(bike, ride());
    final second = await container.read(appActionsProvider).importRide(
          bike.copyWith(odometerKm: 123),
          ride(fingerprint: 'def456'),
        );

    expect(second.duplicated, isFalse);
    expect(second.bike.odometerKm, 146);
    expect((await RideStore.load()).length, 2);
  });

  test('带来源的骑行记录能随备份 JSON 往返', () {
    final entry = RideEntry(
      bikeId: 'b',
      km: 12,
      millis: startedAt.millisecondsSinceEpoch,
      source: 'fit:0011',
    );
    final restored = RideEntry.fromJson(entry.toJson());
    expect(restored.source, 'fit:0011');
    expect(restored.sourceLabel, 'FIT 导入');
    expect(restored.toJson()['source'], 'fit:0011');
  });
}
