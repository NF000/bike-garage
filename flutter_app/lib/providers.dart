import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup.dart';
import 'backup_io.dart';
import 'bike_store.dart';
import 'garage_actions.dart';
import 'local_data.dart';
import 'lookup_config.dart';
import 'maintenance.dart';
import 'models.dart';
import 'ride_actions.dart';
import 'ride_edit.dart';
import 'ride_import.dart';
import 'ride_store.dart';
import 'service_actions.dart';
import 'service_log.dart';
import 'widget_helper.dart';

/// 应用状态层（阶段三：全量迁移后的单一数据入口）。
///
/// 规则：
/// - 页面只 `ref.watch` 这里的 provider 读数据，只 `ref.read(appActionsProvider)`
///   调写操作；页面不再直接 BikeStore/RideStore.load，也不再互传 onChanged 回调。
/// - 底层静态 store 的原子写、损坏隔离等能力原样保留，provider 只做响应式包装。
/// - 所有写操作统一经 [AppActions] 收口并 bump 版本号，读端自动重算，
///   替代旧的 ValueKey(_bikeVersion) 强制重建机制。

/// 车库数据版本号。任意车库写操作后 bump()，所有 watch 端同步刷新。
class GarageRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() {
    // 只改 state。依赖本 provider 的 FutureProvider 会自动重算；
    // 在 Notifier 内 invalidate 依赖方会触发 CircularDependencyError。
    state++;
  }
}

final garageRevisionProvider =
    NotifierProvider<GarageRevisionNotifier, int>(GarageRevisionNotifier.new);

/// 联网配置版本号。密钥变更与车库数据无关，单独一条链路避免无谓刷新。
class ConfigRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final configRevisionProvider =
    NotifierProvider<ConfigRevisionNotifier, int>(ConfigRevisionNotifier.new);

/// 桌面组件绑定版本号。
///
/// 「设为桌面组件」只改原生 SharedPreferences 里的 widget_bike_id，不属于车库数据，
/// 所以单独一条链路：bump 它 → widgetBikeIdProvider 重读绑定车 → 首页 hero、
/// 「桌面组件中」角标立即跟上。若混用 garageRevision，会把车库 / 骑行 / 保养
/// 全部无谓重算一遍，只为了一个 id 变化。
class WidgetBindingNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final widgetBindingRevisionProvider =
    NotifierProvider<WidgetBindingNotifier, int>(WidgetBindingNotifier.new);

/// 响应式车库列表。包装 BikeStore.load()，保留其原子写/损坏隔离行为。
final bikesProvider = FutureProvider<List<Bike>>((ref) async {
  ref.watch(garageRevisionProvider);
  return BikeStore.load();
});

/// 响应式骑行记录。
final ridesProvider = FutureProvider<List<RideEntry>>((ref) async {
  ref.watch(garageRevisionProvider);
  return RideStore.load();
});

/// 响应式保养完成记录（旧版字段，仅供导入兼容测试）。
final maintenanceProvider = FutureProvider<Map<String, int>>((ref) async {
  ref.watch(garageRevisionProvider);
  return MaintenanceStore.load();
});

/// 响应式保养 / 换件历史（只增不改，清零不会丢）。
final serviceLogProvider = FutureProvider<List<ServiceRecord>>((ref) async {
  ref.watch(garageRevisionProvider);
  return ServiceLogStore.load();
});

/// 单辆车的保养历史，详情页按 id 读取。
final serviceLogForBikeProvider =
    FutureProvider.family<List<ServiceRecord>, String>((ref, bikeId) async {
  ref.watch(garageRevisionProvider);
  final all = await ref.watch(serviceLogProvider.future);
  return ServiceLogStore.forBike(all, bikeId);
});

/// 响应式保养项（新版：每条项目独立里程与阈值）。
final allMaintenanceItemsProvider = FutureProvider<List<MaintenanceItem>>((ref) async {
  ref.watch(garageRevisionProvider);
  return MaintenanceItemStore.load();
});

/// 单辆车的保养项。详情页按 id 读取。
///
/// 纯读：模板补齐放在写入口（加入车库 / 保存车 / 推组件），provider 里不再写盘——
/// 一次 UI 渲染触发磁盘写，多页面同时 watch 时还会重复写。
final maintenanceItemsProvider =
    FutureProvider.family<List<MaintenanceItem>, String>((ref, bikeId) async {
  ref.watch(garageRevisionProvider);
  return MaintenanceItemStore.loadForBike(bikeId);
});

/// 桌面组件当前绑定的车 id。
/// 同时依赖车库版本（删车会让绑定回退到演示车）与绑定版本（主动设为组件）。
final widgetBikeIdProvider = FutureProvider<String?>((ref) async {
  ref.watch(garageRevisionProvider);
  ref.watch(widgetBindingRevisionProvider);
  return getWidgetBikeId();
});

/// 联网查询配置（密钥只在应用私有目录，不进备份包）。
final lookupConfigProvider = FutureProvider<LookupConfig>((ref) async {
  ref.watch(configRevisionProvider);
  return LookupConfigStore.load();
});

/// 按 id 解析详情页/编辑页要展示的车：
/// 优先车库版本（用户改过里程/位置/图片），找不到再回退内置车型目录。
/// 这是一个纯读取编排，详情页与编辑页共用，深链和内部跳转因此得到同一份数据。
final bikeByIdProvider = FutureProvider.family<Bike?, String>((ref, id) async {
  final bikes = await ref.watch(bikesProvider.future);
  for (final b in bikes) {
    if (b.id == id) return b;
  }
  return findBikeById(id);
});

/// 一次文件导入的结果。
class RideImportOutcome {
  /// 导入后的车辆（含新里程）；重复导入时就是原车辆。
  final Bike bike;

  /// 实际写入的公里数。
  final int km;

  /// 该文件之前已经导入过，本次跳过。
  final bool duplicated;

  const RideImportOutcome({
    required this.bike,
    this.km = 0,
    this.duplicated = false,
  });
}

/// 一次批量导入的结果。
class RideBatchOutcome {
  /// 导入后的车辆（含新增里程）。
  final Bike bike;

  /// 新导入的条数。
  final int imported;

  /// 因为「同一个文件已经导过」而跳过的条数。
  final int duplicated;

  /// 因为「不足 1 km」而跳过的条数。
  final int invalid;

  /// 实际写入的总公里数。
  final int km;

  const RideBatchOutcome({
    required this.bike,
    this.imported = 0,
    this.duplicated = 0,
    this.invalid = 0,
    this.km = 0,
  });

  bool get duplicatedOnly => imported == 0 && duplicated > 0;

  int get skipped => duplicated + invalid;
}

/// 写操作收口。每个方法内部完成「落盘 + 必要副作用 + bump」，
/// 调用方不需要知道版本号机制，也不会漏 bump。
class AppActions {
  AppActions(this._ref);

  final Ref _ref;

  void _bumpGarage() => _ref.read(garageRevisionProvider.notifier).bump();
  void _bumpConfig() => _ref.read(configRevisionProvider.notifier).bump();

  /// 相册图片落到应用私有目录（纯 IO，不涉及车库版本号）。
  Future<String> importImage(String sourcePath) =>
      BikeStore.importImage(sourcePath);

  Future<AddResult> addFromCatalog(Bike bike) async {
    final result = await addBikeToGarage(bike);
    if (result.added) _bumpGarage();
    return result;
  }

  Future<void> removeFromGarage(String bikeId, String? widgetBikeId) async {
    await removeBikeFromGarage(bikeId, widgetBikeId);
    _bumpGarage();
  }

  /// 新增或编辑保存。清孤儿图 / 刷新桌面组件由 afterBikeSaved 统一负责。
  ///
  /// 保养项模板在这里补齐（读入口不再写盘）：新车加入车库后，详情页 / 统计页
  /// 立刻能读到 5 条按车型给的默认项目。
  Future<void> saveBike(Bike bike, {String? oldImage}) async {
    await BikeStore.add(bike);
    await afterBikeSaved(bike, oldImage: oldImage);
    await MaintenanceItemStore.ensureForBike(
      bike.id,
      bikeOdoKm: bike.odometerKm,
    );
    _bumpGarage();
  }

  /// 记录一次骑行。弹窗输入属于 UI，见 [askRideKm]；这里只负责落盘。
  /// 里程会同时摊到这辆车的所有保养项，花费记入本月统计。
  Future<Bike> logRide(
    Bike bike,
    int km, {
    double costYuan = 0,
  }) async {
    final updated = await recordRide(bike, km, costYuan: costYuan);
    _bumpGarage();
    return updated;
  }

  /// 标记某条保养项完成：先追加一条不可变历史，再清零这一条的里程。
  /// 别的项不受影响；历史保留当时的里程/花费/备注，供详情页时间线展示。
  Future<ServiceRecord> markMaintenanceDone(
    Bike bike,
    MaintenanceItem item, {
    double costYuan = 0,
    String note = '',
  }) async {
    final record = await writeServiceRecord(
      bike: bike,
      item: item,
      costYuan: costYuan,
      note: note,
    );
    if (await getWidgetBikeId() == bike.id) {
      await updateBikeWidget(bike);
    }
    _bumpGarage();
    return record;
  }

  /// 新增 / 修改 / 删除自定义保养项。
  Future<void> saveMaintenanceItem(MaintenanceItem item) async {
    await MaintenanceItemStore.upsert(item);
    _bumpGarage();
  }

  Future<void> removeMaintenanceItem(Bike bike, String itemId) async {
    await MaintenanceItemStore.remove(itemId);
    if (await getWidgetBikeId() == bike.id) {
      await updateBikeWidget(bike);
    }
    _bumpGarage();
  }

  /// 部件退役 / 恢复：不再摊里程、不再提醒，档案保留。
  Future<void> setComponentRetired(
    String bikeId,
    MaintenanceItem item,
    bool retired,
  ) async {
    await MaintenanceItemStore.setRetired(item.id, retired);
    await _refreshWidgetsFor([bikeId]);
    _bumpGarage();
  }

  /// 部件换新：一次落盘里退役旧件 + 写入新件。
  Future<void> swapComponent({
    required MaintenanceItem oldItem,
    required MaintenanceItem replacement,
  }) async {
    await MaintenanceItemStore.replaceWith(oldItem.id, replacement);
    await _refreshWidgetsFor([oldItem.bikeId, replacement.bikeId]);
    _bumpGarage();
  }

  /// 部件换车（跨车复用）：累计里程与自上次保养都不重置。
  Future<void> moveComponent(MaintenanceItem item, String targetBikeId) async {
    await MaintenanceItemStore.moveToBike(item.id, targetBikeId);
    await _refreshWidgetsFor([item.bikeId, targetBikeId]);
    _bumpGarage();
  }

  /// 组件绑定的车在给定列表里时，重推一次组件。
  Future<void> _refreshWidgetsFor(List<String> bikeIds) async {
    final bound = await getWidgetBikeId();
    if (bound == null || bound.isEmpty || !bikeIds.contains(bound)) return;
    final bikes = await BikeStore.load();
    for (final bike in bikes) {
      if (bike.id != bound) continue;
      try {
        await updateBikeWidget(bike);
      } catch (_) {
        // 组件刷新失败不影响数据
      }
      return;
    }
  }

  /// 导入一条骑行（GPX / TCX / FIT）。
  ///
  /// 去重：同一份文件（内容指纹相同）只导一次，避免重复点导致里程翻倍。
  /// 里程按 App 的整数公里口径取整；日期用文件里的开始时间。
  Future<RideImportOutcome> importRide(Bike bike, ImportedRide ride) async {
    final batch = await importRides(bike, [ride]);
    if (batch.duplicatedOnly) {
      return RideImportOutcome(duplicated: true, bike: bike);
    }
    return RideImportOutcome(
      bike: batch.bike,
      km: batch.km,
      duplicated: false,
    );
  }

  /// 批量导入（多选文件）。
  ///
  /// 一次读、一次写：早期实现逐个调 `recordRide`，N 个文件就是 N 次
  /// 「整份骑行日志读 + 整份重写」+ N 次「整份保养项重写」，导入几年数据会明显卡。
  /// 现在先在内存里筛出去重 / 无效项，然后合并成一次落盘。
  Future<RideBatchOutcome> importRides(
    Bike bike,
    List<ImportedRide> rides,
  ) async {
    final existing = await RideStore.load();
    final known = existing
        .map((e) => e.source)
        .where((s) => s.isNotEmpty)
        .toSet();

    final accepted = <ImportedRide>[];
    var duplicated = 0;
    var invalid = 0;
    var km = 0;
    for (final ride in rides) {
      if (known.contains(ride.sourceKey)) {
        duplicated++;
        continue;
      }
      final rounded = ride.roundedKm;
      if (rounded <= 0) {
        invalid++;
        continue;
      }
      known.add(ride.sourceKey);
      accepted.add(ride);
      km += rounded;
    }
    if (accepted.isEmpty) {
      return RideBatchOutcome(
        bike: bike,
        duplicated: duplicated,
        invalid: invalid,
      );
    }

    final updatedBike = bike.copyWith(odometerKm: bike.odometerKm + km);
    final now = DateTime.now().millisecondsSinceEpoch;
    await BikeStore.add(updatedBike);
    await RideStore.addBatch([
      for (final ride in accepted)
        RideEntry(
          // 指纹保证唯一，同一毫秒的两条也不会撞 id
          id: '${ride.sourceKey}@${(ride.startedAt?.millisecondsSinceEpoch) ?? now}',
          bikeId: bike.id,
          km: ride.roundedKm,
          millis: ride.startedAt?.millisecondsSinceEpoch ?? now,
          source: ride.sourceKey,
        ),
    ]);
    await MaintenanceItemStore.addKmForBike(
      bike.id,
      km,
      bikeOdoKm: updatedBike.odometerKm,
    );
    await _refreshWidgetsFor([bike.id]);
    _bumpGarage();
    return RideBatchOutcome(
      bike: updatedBike,
      imported: accepted.length,
      duplicated: duplicated,
      invalid: invalid,
      km: km,
    );
  }

  /// 删除一条骑行：把它的里程从车辆总里程与保养项「已跑公里」里减回去。
  Future<void> deleteRide(RideEntry entry) async {
    final bikes = await BikeStore.load();
    final items = await MaintenanceItemStore.load();
    final result = applyRideChange(bikes: bikes, items: items, oldEntry: entry);
    await RideStore.remove(entry.key);
    await BikeStore.save(result.bikes);
    await MaintenanceItemStore.saveAll(result.items);
    await _refreshWidgetsFor([entry.bikeId]);
    _bumpGarage();
  }

  /// 修改一条骑行（车辆 / 里程 / 日期 / 花费 / 备注）。
  /// 里程差额与换车都会同步回退到车辆与保养项，不会出现「日志改了、总里程没改」。
  Future<void> updateRide(RideEntry oldEntry, RideEntry updated) async {
    final bikes = await BikeStore.load();
    final items = await MaintenanceItemStore.load();
    final result = applyRideChange(
      bikes: bikes,
      items: items,
      oldEntry: oldEntry,
      newEntry: updated,
    );
    await RideStore.update(updated);
    await BikeStore.save(result.bikes);
    await MaintenanceItemStore.saveAll(result.items);
    await _refreshWidgetsFor([oldEntry.bikeId, updated.bikeId]);
    _bumpGarage();
  }

  /// 保存/清除停车位置。若这辆车正显示在桌面组件上，同步刷新组件。
  Future<void> saveParking(Bike bike) async {
    await saveBike(bike);
  }

  /// 把某辆车设为桌面组件。
  ///
  /// 必须走这里而不是在页面里直接调 updateBikeWidget：写进原生的是
  /// widget_bike_id，只有 bump 绑定版本号，读端才会重新取绑定车，
  /// 否则首页 hero 与「桌面组件中」角标会一直停在旧车，直到下次车库写入。
  ///
  /// 返回同步结果：界面据此区分「已刷新 N 个组件」「桌面上还没添加组件」
  /// 「刷新失败」，不再一律弹「已更新」。
  Future<WidgetUpdateResult> setWidgetBike(Bike bike) async {
    final result = await updateBikeWidget(bike);
    _ref.read(widgetBindingRevisionProvider.notifier).bump();
    return result;
  }

  /// 备份导入：底层会重建缓存，这里额外 bump 让各页面重取。
  Future<ImportSummary> importBackup(String path) async {
    final summary = await importBackupZip(path);
    _bumpGarage();
    return summary;
  }

  Future<void> saveLookupConfig(LookupConfig config) async {
    await LookupConfigStore.save(config);
    _bumpConfig();
  }

  Future<void> clearLookupConfig() async {
    await LookupConfigStore.clear();
    _bumpConfig();
  }
}

final appActionsProvider = Provider<AppActions>((ref) => AppActions(ref));
