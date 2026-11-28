import 'dart:io';

import 'bike_store.dart';
import 'local_data.dart';
import 'maintenance.dart';
import 'models.dart';
import 'widget_helper.dart';

/// 车库读写编排：把原先散落在各 Screen 的「改数据 + 维护桌面组件一致性」
/// 收拢成不依赖 BuildContext 的纯 Dart 函数，UI 只负责收集输入、给反馈、导航。
///
/// 这样这些规则（组件车回退、孤儿图清理、按条件刷新组件）能脱离 Flutter
/// 框架单测，也避免同一套逻辑在多个页面各写一份后漂移。

/// 加入车库的结果。
class AddResult {
  /// 是否真的新增（车库里已有同 id 时为 false）
  final bool added;

  const AddResult({required this.added});
}

/// 把内置车型加入车库；已在车库则不重复添加。
///
/// 加入后立刻补齐保养项模板：读路径（provider）不再写盘，
/// 所以模板必须在写入口创建，否则新车详情页会是空的。
Future<AddResult> addBikeToGarage(Bike bike) async {
  if (await BikeStore.contains(bike.id)) {
    return const AddResult(added: false);
  }
  await BikeStore.addFromCatalog(bike);
  await MaintenanceItemStore.ensureForBike(
    bike.id,
    bikeOdoKm: bike.odometerKm,
  );
  return const AddResult(added: true);
}

/// 从车库删除车辆。
///
/// 若删掉的正是桌面组件车，回退到默认演示车，避免组件残留旧数据。
/// [widgetBikeId] 由调用方传入（页面已加载过），避免这里再读一次组件数据。
Future<void> removeBikeFromGarage(String bikeId, String? widgetBikeId) async {
  if (bikeId == widgetBikeId) {
    try {
      await updateBikeWidget(demoBike);
    } catch (_) {}
  }
  await BikeStore.remove(bikeId);
}

/// 保存一辆车（新增或编辑）后的收尾编排。
///
/// - 删除被替换下来、且已无其他车引用的本地图片；
/// - 若保存的正是桌面组件车，刷新组件让位置/里程即时生效。
///
/// 调用方传入已构造好的 [saved] 与原图路径 [oldImage]；本函数只做收尾，
/// 不碰表单与上下文，便于单测与复用。
Future<void> afterBikeSaved(Bike saved, {String? oldImage}) async {
  if (oldImage != null &&
      oldImage != saved.image &&
      oldImage.contains('bike_images')) {
    final all = await BikeStore.load();
    final stillUsed = all.any((b) => b.image == oldImage);
    if (!stillUsed) {
      try {
        await File(oldImage).delete();
      } catch (_) {}
    }
  }

  if (saved.id == await getWidgetBikeId()) {
    try {
      await updateBikeWidget(saved);
    } catch (_) {}
  }
}

/// 以原记录为底、由表单字段构造保存用的 Bike。
///
/// 以 [base] 为底做 copyWith，保证 Bike 以后新增字段（如停车位置）不会被
/// 表单漏掉而回退成默认值。[now] 注入便于测试生成稳定 id。
Bike buildBikeForSave({
  required Bike? base,
  required String id,
  required String brand,
  required String model,
  required String category,
  required int year,
  required int price,
  required String color,
  required String description,
  required Map<String, String> specs,
  required String? image,
  required String location,
  required int odometerKm,
  required bool fromAi,
  DateTime? now,
}) {
  final fallback = base ??
      const Bike(
        id: '',
        brand: '',
        model: '',
        category: '公路车',
        year: 2026,
        price: 0,
        color: '#2d3436',
        description: '',
        specs: {},
      );
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return fallback.copyWith(
    id: id.isEmpty ? 'custom_$stamp' : id,
    brand: brand,
    model: model,
    category: category,
    year: year,
    price: price,
    color: color,
    description: description,
    specs: Map<String, String>.from(specs),
    image: image,
    clearImage: image == null,
    isCustom: true,
    location: location,
    odometerKm: odometerKm,
    specSource: fromAi ? 'ai' : 'manual',
  );
}
