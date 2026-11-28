import 'package:bike_garage/cost.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:bike_garage/service_log.dart';
import 'package:flutter_test/flutter_test.dart';

Bike bikeWith(int price, int odo) => Bike(
      id: 'b1',
      brand: 'VOOK',
      model: 'ONE',
      category: '公路车',
      year: 2026,
      price: price,
      color: '#000000',
      description: '',
      specs: const {},
      odometerKm: odo,
    );

RideEntry ride(int km, DateTime at, {double cost = 0}) => RideEntry(
      bikeId: 'b1',
      km: km,
      millis: at.millisecondsSinceEpoch,
      costYuan: cost,
    );

void main() {
  final now = DateTime(2026, 11, 28);
  group('每公里成本', () {
    test('购价 + 骑行花费 + 保养花费 − 残值，除以里程', () {
      final b = bikeWith(6000, 1000);
      final rides = [ride(600, now, cost: 120)];
      final services = [
        ServiceRecord(
          id: 'b1|service_1',
          bikeId: 'b1',
          itemId: 'b1|chain',
          itemName: '链条',
          odoKm: 500,
          costYuan: 80,
          millis: 1,
        ),
      ];
      final breakdown = costBreakdown(
        bike: b,
        rides: rides,
        services: services,
      );
      expect(breakdown.purchaseYuan, 6000);
      expect(breakdown.rideYuan, 120);
      expect(breakdown.serviceYuan, 80);
      expect(costPerKm(breakdown), closeTo(6.2, 0.001));

      final withResidual = costBreakdown(
        bike: b,
        rides: rides,
        services: services,
        residualYuan: 1000,
      );
      expect(costPerKm(withResidual), closeTo(5.2, 0.001));
    });

    test('只统计本车的花费，别的车不串账', () {
      final b = bikeWith(1000, 500);
      final rides = [
        ride(500, now, cost: 50),
        RideEntry(
            bikeId: 'other',
            km: 500,
            millis: now.millisecondsSinceEpoch,
            costYuan: 999),
      ];
      final services = [
        ServiceRecord(
          id: 'other|service_1',
          bikeId: 'other',
          itemId: '',
          itemName: '别车',
          odoKm: 0,
          costYuan: 999,
          millis: 1,
        ),
      ];
      final breakdown = costBreakdown(
        bike: b,
        rides: rides,
        services: services,
      );
      expect(costPerKm(breakdown), closeTo(2.1, 0.001));
    });

    test('没有里程不编造 0 元，返回 null', () {
      final b = bikeWith(3000, 0);
      expect(costPerKm(costBreakdown(bike: b, rides: [], services: [])), isNull);
    });

    test('格式化：不足 1 元两位小数，超过 1 元一位', () {
      expect(formatCostPerKm(0.87), '¥0.87');
      expect(formatCostPerKm(6.25), '¥6.3');
      expect(formatCostPerKm(null), '—');
    });
  });

  group('到期预测', () {
    test('近 3 个月月均里程推算里程轴到期日', () {
      final rides = [
        ride(150, DateTime(2026, 10, 15)),
        ride(150, DateTime(2026, 11, 15)),
      ];
      final item = defaultMaintenanceItems('b1').first.copyWith(
        km: 150,
        intervalKm: 250,
        intervalDays: 0,
        lastDoneAt: 0,
      );
      // 2 个月 300km → 月均 150；剩 100km → 约 20 天
      final p = predictDueDate(item, rides, now, months: 3);
      expect(p.hasPrediction, isTrue);
      expect(p.driver, 'km');
      expect(p.date, isNotNull);
      expect(
        p.date!.difference(now).inDays,
        closeTo(20, 1),
      );
    });

    test('里程轴与天数轴取先到者', () {
      final rides = [ride(300, DateTime(2026, 11, 1))];
      final item = defaultMaintenanceItems('b1').first.copyWith(
        km: 190,
        intervalKm: 200,
        intervalDays: 90,
        lastDoneAt: DateTime(2026, 11, 1).millisecondsSinceEpoch,
      );
      // 剩 10km / 月均 300km → 1 天；天数还剩 90 → 里程轴赢
      final p = predictDueDate(item, rides, now, months: 3);
      expect(p.driver, 'km');
      expect(p.date!.difference(now).inDays, lessThanOrEqualTo(2));
    });

    test('已到期返回当天，数据不足返回暂无预测', () {
      final overdue = defaultMaintenanceItems('b1').first.copyWith(
        km: 300,
        intervalKm: 200,
        intervalDays: 0,
        lastDoneAt: 0,
      );
      expect(predictDueDate(overdue, [], now).label, '已到期');

      final noData = defaultMaintenanceItems('b1').first.copyWith(
        km: 10,
        intervalKm: 200,
        intervalDays: 0,
        lastDoneAt: 0,
      );
      expect(predictDueDate(noData, [], now).hasPrediction, isFalse);
    });

    test('预计算月均里程（predictDueDateWithRate）与内部计算等价', () {
      final rides = [
        RideEntry(
          bikeId: 'b1',
          km: 120,
          millis: DateTime(now.year, now.month, 1).millisecondsSinceEpoch,
        ),
        RideEntry(
          bikeId: 'b1',
          km: 80,
          millis: DateTime(now.year, now.month - 1, 10).millisecondsSinceEpoch,
        ),
      ];
      final item = defaultMaintenanceItems('b1').first.copyWith(
        km: 50,
        intervalKm: 200,
        intervalDays: 0,
        lastDoneAt: 0,
      );
      final computed = predictDueDate(item, rides, now);
      final withRate = predictDueDateWithRate(
        item,
        now,
        averageMonthlyKm(rides, 'b1', now),
      );
      expect(withRate.label, computed.label);
      expect(withRate.date, computed.date);
      expect(withRate.hasPrediction, isTrue);
    });
  });
}
