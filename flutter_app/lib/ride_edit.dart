import 'maintenance.dart';
import 'models.dart';
import 'ride_store.dart';

/// 一条骑行被**删除**或**修改**后，车辆里程与保养项「已跑公里」应该怎么变。
///
/// 口径（与「记一次骑行」严格对称）：
/// - 一条记录对「车辆总里程」和「该车每个保养项」各贡献 `km`；
/// - 删除就减回去；改里程就补差额；换车就在两辆车之间各移一次；
/// - 所有结果下限为 0——用户可能手动改过总里程，回退不能把它减成负数，
///   保养项同理（已跑公里没有负值）。
///
/// 纯函数：不碰文件、不依赖 Flutter，方便把「改一条记录」的所有边界都测一遍。
class RideChangeResult {
  final List<Bike> bikes;
  final List<MaintenanceItem> items;

  const RideChangeResult({required this.bikes, required this.items});
}

RideChangeResult applyRideChange({
  required List<Bike> bikes,
  required List<MaintenanceItem> items,
  required RideEntry oldEntry,
  RideEntry? newEntry,
}) {
  // 每辆车的净增减：先减掉旧记录，再加上新记录（删除时 newEntry 为 null）
  final deltas = <String, int>{};
  void addDelta(String bikeId, int delta) {
    if (bikeId.isEmpty || delta == 0) return;
    deltas[bikeId] = (deltas[bikeId] ?? 0) + delta;
  }

  addDelta(oldEntry.bikeId, -oldEntry.km);
  if (newEntry != null) addDelta(newEntry.bikeId, newEntry.km);

  if (deltas.isEmpty) {
    return RideChangeResult(bikes: bikes, items: items);
  }

  final newBikes = bikes.map((bike) {
    final delta = deltas[bike.id] ?? 0;
    if (delta == 0) return bike;
    final odometer = bike.odometerKm + delta;
    return bike.copyWith(odometerKm: odometer < 0 ? 0 : odometer);
  }).toList();

  final newItems = items.map((item) {
    final delta = deltas[item.bikeId] ?? 0;
    if (delta == 0) return item;
    final km = item.km + delta;
    return item.copyWith(km: km < 0 ? 0 : km);
  }).toList();

  return RideChangeResult(bikes: newBikes, items: newItems);
}
