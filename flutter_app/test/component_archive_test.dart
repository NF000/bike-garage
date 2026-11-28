import 'dart:io';

import 'package:bike_garage/cost.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 部件档案（0.8.0）：累计里程跟件走、退役不再提醒、换新一次落盘、跨车复用不重置。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  MaintenanceItem item({
    String id = 'b|chain',
    String bikeId = 'b',
    int km = 100,
    int totalKm = 300,
    int retiredAt = 0,
    double price = 0,
    String note = '',
  }) =>
      MaintenanceItem(
        id: id,
        bikeId: bikeId,
        name: '链条',
        tip: '',
        intervalKm: 200,
        intervalDays: 90,
        lastDoneAt: 1000,
        km: km,
        totalKm: totalKm,
        installedAt: 500,
        price: price,
        retiredAt: retiredAt,
        note: note,
      );

  group('模型', () {
    test('JSON 往返保留档案字段', () {
      final original = item(totalKm: 456, price: 128.5, note: 'KMC X11');
      final restored = MaintenanceItem.fromJson(original.toJson());
      expect(restored.totalKm, 456);
      expect(restored.price, 128.5);
      expect(restored.note, 'KMC X11');
      expect(restored.installedAt, 500);
      expect(restored.retired, isFalse);
    });

    test('旧数据没有 totalKm：按自上次保养的里程兜底，不丢历史', () {
      final parsed = MaintenanceItem.fromJson(<String, dynamic>{
        'id': 'b|chain',
        'bikeId': 'b',
        'name': '链条',
        'intervalKm': 200,
        'km': 120,
      });
      expect(parsed.totalKm, 120);
      expect(parsed.price, 0);
      expect(parsed.note, '');
      expect(parsed.retired, isFalse);
    });

    test('记骑行：在用件两条里程一起涨，退役件不动', () {
      final next = addRideKmToItems(
        [
          item(km: 100, totalKm: 300),
          item(id: 'b|tire', km: 50, totalKm: 500, retiredAt: 1),
        ],
        'b',
        20,
      );
      expect(next[0].km, 120);
      expect(next[0].totalKm, 320);
      expect(next[1].km, 50, reason: '退役件不在车上，不该继续摊里程');
      expect(next[1].totalKm, 500);
    });

    test('退役件不再计入待保养与「下一项」', () {
      final active = item(km: 500, totalKm: 900);
      final retired = item(id: 'b|tire', km: 500, totalKm: 900, retiredAt: 1);
      expect(pendingMaintenanceCount([active]), 1);
      expect(pendingMaintenanceCount([retired]), 0);
      expect(nextMaintenanceDue([retired]), isNull);
      expect(nextMaintenanceDue([retired, active])?.id, 'b|chain');
    });
  });

  group('存储', () {
    late Directory docs;
    const channel = MethodChannel('plugins.flutter.io/path_provider');

    setUp(() async {
      docs = await Directory.systemTemp.createTemp('bike_component_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => docs.path);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      docs.deleteSync(recursive: true);
    });

    test('退役 → 恢复', () async {
      await MaintenanceItemStore.saveAll([item()]);
      await MaintenanceItemStore.setRetired('b|chain', true);
      expect((await MaintenanceItemStore.load()).single.retired, isTrue);
      await MaintenanceItemStore.setRetired('b|chain', false);
      expect((await MaintenanceItemStore.load()).single.retired, isFalse);
    });

    test('换新：旧件退役 + 新件入库，一次落盘；累计里程从 0 开始', () async {
      await MaintenanceItemStore.saveAll([item(km: 180, totalKm: 900)]);
      final replacement = item(id: 'b|chain-2', km: 0, totalKm: 0);
      await MaintenanceItemStore.replaceWith('b|chain', replacement);

      final all = await MaintenanceItemStore.load();
      final old = all.firstWhere((it) => it.id == 'b|chain');
      final fresh = all.firstWhere((it) => it.id == 'b|chain-2');
      expect(old.retired, isTrue);
      expect(old.totalKm, 900, reason: '旧件的累计档案要留着');
      expect(fresh.retired, isFalse);
      expect(fresh.totalKm, 0);
      expect(fresh.km, 0);
    });

    test('换车：累计里程与自上次保养都不重置', () async {
      await MaintenanceItemStore.saveAll([item(km: 40, totalKm: 800)]);
      await MaintenanceItemStore.moveToBike('b|chain', 'other');
      final moved = (await MaintenanceItemStore.load()).single;
      expect(moved.bikeId, 'other');
      expect(moved.totalKm, 800);
      expect(moved.km, 40);
    });
  });

  group('成本', () {
    const bike = Bike(
      id: 'b',
      brand: 'VOOK',
      model: 'ONE',
      category: '公路车',
      year: 2026,
      price: 5000,
      color: '#000000',
      description: '',
      specs: {},
      odometerKm: 1000,
    );

    test('配件投入计入每公里成本', () {
      final without =
          costBreakdown(bike: bike, rides: const [], services: const []);
      final withParts = costBreakdown(
        bike: bike,
        rides: const [],
        services: const [],
        partsYuan: 1000,
      );
      expect(without.totalSpend, 5000);
      expect(withParts.totalSpend, 6000);
      expect(costPerKm(without), 5.0);
      expect(costPerKm(withParts), 6.0);
    });
  });
}
