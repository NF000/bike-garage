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

  group('删改记录后的里程一致性', () {
    const secondBike = Bike(
      id: 'import_bike_2',
      brand: 'TREK',
      model: 'Domane',
      category: '公路车',
      year: 2026,
      price: 8000,
      color: '#000000',
      description: '',
      specs: {},
      odometerKm: 50,
    );

    test('删除一条导入的骑行：里程与保养项都回退', () async {
      final container = await containerWithBike();
      await container.read(appActionsProvider).importRide(bike, ride());
      final entry = (await RideStore.load()).single;

      await container.read(appActionsProvider).deleteRide(entry);

      final bikes = await BikeStore.load();
      expect(bikes.single.odometerKm, 100, reason: '回到导入前的里程');
      expect(await RideStore.load(), isEmpty);
      final items = await MaintenanceItemStore.loadForBike(bike.id);
      expect(items.every((it) => it.km == 0), isTrue);
    });

    test('改里程：车辆与保养项同步按差额调整', () async {
      final container = await containerWithBike();
      await container.read(appActionsProvider).importRide(bike, ride());
      final entry = (await RideStore.load()).single;

      await container
          .read(appActionsProvider)
          .updateRide(entry, entry.copyWith(km: 30));

      expect((await BikeStore.load()).single.odometerKm, 130);
      final items = await MaintenanceItemStore.loadForBike(bike.id);
      expect(items.every((it) => it.km == 30), isTrue);
      expect((await RideStore.load()).single.km, 30);
    });

    test('换车：原车减、新车加', () async {
      final container = await containerWithBike();
      await container.read(appActionsProvider).saveBike(secondBike);
      await container.read(appActionsProvider).importRide(bike, ride());
      final entry = (await RideStore.load()).single;

      await container.read(appActionsProvider).updateRide(
            entry,
            entry.copyWith(bikeId: secondBike.id),
          );

      final bikes = await BikeStore.load();
      expect(bikes.firstWhere((b) => b.id == bike.id).odometerKm, 100);
      expect(bikes.firstWhere((b) => b.id == secondBike.id).odometerKm, 73);
      expect((await MaintenanceItemStore.loadForBike(bike.id))
          .every((it) => it.km == 0), isTrue);
      expect((await MaintenanceItemStore.loadForBike(secondBike.id))
          .every((it) => it.km == 23), isTrue);
    });

    test('批量导入：逐条去重，只加一次里程', () async {
      final container = await containerWithBike();
      final outcome = await container.read(appActionsProvider).importRides(bike, [
        ride(fingerprint: 'aaa'),
        ride(fingerprint: 'bbb'),
        ride(fingerprint: 'aaa'), // 同一文件重复
      ]);

      expect(outcome.imported, 2);
      expect(outcome.duplicated, 1);
      expect(outcome.km, 46);
      expect(outcome.bike.odometerKm, 146);
      expect((await RideStore.load()).length, 2);
    });

    test('批量导入 50 个文件：骑行日志只落盘一次', () async {
      final container = await containerWithBike();
      RideStore.debugWriteCount = 0;
      MaintenanceItemStore.debugWriteCount = 0;

      final batch = [
        for (var i = 0; i < 50; i++)
          ImportedRide(
            fileName: 'ride_$i.gpx',
            format: 'gpx',
            km: 10 + i.toDouble(),
            startedAt: DateTime(2026, 1, 1).add(Duration(days: i)),
            fingerprint: 'fp$i',
          ),
      ];
      final outcome =
          await container.read(appActionsProvider).importRides(bike, batch);

      expect(outcome.imported, 50);
      expect(outcome.km, batch.fold<int>(0, (s, r) => s + r.roundedKm));
      // 逐条 recordRide 会写 50 次；合并落盘后应只有 1 次
      expect(RideStore.debugWriteCount, 1,
          reason: '50 个文件的骑行日志必须合并成一次落盘');
      expect(MaintenanceItemStore.debugWriteCount, lessThanOrEqualTo(2),
          reason: '一次摊里程 + 可能的模板补齐');

      final rides = await RideStore.load();
      expect(rides.length, 50);
      expect(rides.first.millis, greaterThan(rides.last.millis));
      expect((await BikeStore.load()).single.odometerKm, 100 + outcome.km);
    });
  });
}
