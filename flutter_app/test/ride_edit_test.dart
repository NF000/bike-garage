import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/ride_edit.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「删改一条骑行」对车辆里程与保养项的折算。
/// 这里是数据一致性的唯一收口：日志改了、总里程没改，用户会直接不信这个 App。
void main() {
  Bike bike(String id, int odo) => Bike(
        id: id,
        brand: id.toUpperCase(),
        model: '1',
        category: '公路车',
        year: 2026,
        price: 100,
        color: '#000000',
        description: '',
        specs: const {},
        odometerKm: odo,
      );

  MaintenanceItem item(String bikeId, int km) => MaintenanceItem(
        id: '$bikeId|chain',
        bikeId: bikeId,
        name: '链条',
        tip: '',
        intervalKm: 3000,
        intervalDays: 90,
        lastDoneAt: 0,
        km: km,
      );

  RideEntry ride(String bikeId, int km, {int millis = 1000}) =>
      RideEntry(id: 'r-$millis-$bikeId', bikeId: bikeId, km: km, millis: millis);

  test('删除：车辆里程与保养项各回退这条骑行的公里数', () {
    final result = applyRideChange(
      bikes: [bike('a', 120), bike('b', 50)],
      items: [item('a', 120), item('b', 50)],
      oldEntry: ride('a', 20),
    );
    expect(result.bikes.firstWhere((b) => b.id == 'a').odometerKm, 100);
    expect(result.bikes.firstWhere((b) => b.id == 'b').odometerKm, 50);
    expect(result.items.firstWhere((i) => i.bikeId == 'a').km, 100);
    expect(result.items.firstWhere((i) => i.bikeId == 'b').km, 50,
        reason: '别的车的保养项不能被动');
  });

  test('删除：不会把里程减成负数', () {
    final result = applyRideChange(
      bikes: [bike('a', 10)],
      items: [item('a', 5)],
      oldEntry: ride('a', 30),
    );
    expect(result.bikes.single.odometerKm, 0);
    expect(result.items.single.km, 0);
  });

  test('改里程：只补差额', () {
    final old = ride('a', 20);
    final result = applyRideChange(
      bikes: [bike('a', 120)],
      items: [item('a', 120)],
      oldEntry: old,
      newEntry: old.copyWith(km: 30),
    );
    expect(result.bikes.single.odometerKm, 130);
    expect(result.items.single.km, 130);
  });

  test('改小里程：往回减', () {
    final old = ride('a', 20);
    final result = applyRideChange(
      bikes: [bike('a', 120)],
      items: [item('a', 120)],
      oldEntry: old,
      newEntry: old.copyWith(km: 5),
    );
    expect(result.bikes.single.odometerKm, 105);
    expect(result.items.single.km, 105);
  });

  test('换车：A 减、B 加，保养项跟着各自的车', () {
    final old = ride('a', 20);
    final result = applyRideChange(
      bikes: [bike('a', 120), bike('b', 50)],
      items: [item('a', 120), item('b', 50)],
      oldEntry: old,
      newEntry: old.copyWith(bikeId: 'b'),
    );
    expect(result.bikes.firstWhere((b) => b.id == 'a').odometerKm, 100);
    expect(result.bikes.firstWhere((b) => b.id == 'b').odometerKm, 70);
    expect(result.items.firstWhere((i) => i.bikeId == 'a').km, 100);
    expect(result.items.firstWhere((i) => i.bikeId == 'b').km, 70);
  });

  test('只改日期 / 花费 / 备注：里程完全不动', () {
    final old = ride('a', 20);
    final result = applyRideChange(
      bikes: [bike('a', 120)],
      items: [item('a', 120)],
      oldEntry: old,
      newEntry: old.copyWith(millis: 9999, costYuan: 12.5, note: '补记'),
    );
    expect(result.bikes.single.odometerKm, 120);
    expect(result.items.single.km, 120);
  });

  test('车辆已被删除时：找不到车也不崩，保养项照常按 bikeId 回退', () {
    final result = applyRideChange(
      bikes: [bike('b', 50)],
      items: [item('b', 50), item('gone', 30)],
      oldEntry: ride('gone', 10),
    );
    expect(result.bikes.single.odometerKm, 50);
    expect(result.items.firstWhere((i) => i.bikeId == 'gone').km, 20);
  });
}
