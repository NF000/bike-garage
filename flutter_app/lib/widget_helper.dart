import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'bike_placeholder.dart';
import 'image_lift.dart';
import 'maintenance.dart';
import 'models.dart';
import 'odo_goal.dart';

/// 与 Android 端 receiver 类名保持一致。
/// 两个尺寸的组件是两个独立的 AppWidgetProvider，
/// 必须逐个发 APPWIDGET_UPDATE，否则没被点名的那一个会一直显示旧数据。
const List<String> kWidgetReceivers = <String>[
  'BikeWidgetReceiver', // 标准版 4x2
  'BikeWidgetReceiverSmall', // 紧凑版 2x2
];

/// 内置车的图片走 Android 静态透明资源，不经过离屏渲染。
/// 这样浅色玻璃组件不会踩到渲染产物的白底，也省掉每次解码开销。
const String kBuiltInWidgetImage = 'assets/bikes/vook_one_widget.png';

bool isBuiltInWidgetImage(String? image) =>
    image == kBuiltInWidgetImage ||
    image == 'assets/bikes/vook_one_cutout.png';

Future<void> initHomeWidget() async {
  try {
    await HomeWidget.registerInteractivityCallback(backgroundCallback);
  } catch (e) {
    debugPrint('initHomeWidget error: $e');
  }
}

@pragma('vm:entry-point')
void backgroundCallback(Uri? uri) async {
  // 组件点击由 HomeWidgetLaunchIntent 直接拉起 App 并携带深链，
  // main.dart 通过 HomeWidget.widgetClicked / initiallyLaunchedFromHomeWidget
  // 监听并跳转详情页，这里无需处理。
}

/// 读取当前桌面组件车的 id（从未设置过时返回 null）
Future<String?> getWidgetBikeId() async {
  try {
    return await HomeWidget.getWidgetData<String>('widget_bike_id');
  } catch (_) {
    return null;
  }
}

/// 图片尺寸缓存：同一路径只解码一次，避免每次更新组件都重复解码。
final Map<String, Size?> _sizeCache = {};

/// 渲染结果缓存：bike.id -> (源图片路径, 渲染产物路径)。
/// 源图未变化时直接复用上次渲染结果，跳过解码 + 离屏渲染全过程。
final Map<String, _RenderCacheEntry> _renderCache = {};

class _RenderCacheEntry {
  final String? source;
  final String? renderedPath;
  const _RenderCacheEntry({required this.source, required this.renderedPath});
}

/// 解码图片真实像素尺寸（assets 或本地文件），失败返回 null。
///
/// 使用 ImageDescriptor + ImmutableBuffer：底层在 native 层读取文件/资源，
/// 不把整图读入 Dart 堆；ImageDescriptor 只解析图片头部即可拿到宽高，
/// 无需解码整帧，内存占用极小。结果按路径缓存，同一路径只解析一次。
Future<Size?> _decodeImageSize(String path) async {
  final cached = _sizeCache[path];
  if (cached != null) return cached;
  try {
    final buffer = path.startsWith('assets/')
        ? await ui.ImmutableBuffer.fromAsset(path)
        : await ui.ImmutableBuffer.fromFilePath(path);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size =
        Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    descriptor.dispose();
    buffer.dispose();
    _sizeCache[path] = size;
    return size;
  } catch (_) {
    _sizeCache[path] = null;
    return null;
  }
}

/// 离屏渲染车辆图。冷启动后立刻渲染时，插件的离屏画布可能尚未就绪
/// （repaintBoundary 尺寸为 0，报 "Invalid image dimensions"），
/// 因此失败后延迟重试一次。
Future<String?> _renderBikeImage(Bike bike) async {
  final sourceImage = bike.image;
  if (sourceImage == null || sourceImage.isEmpty) return null;
  // 内置车直接用 Android 的 widget_bike_light.png，不渲染。
  if (isBuiltInWidgetImage(sourceImage)) return null;

  // 用户上传的照片按原样渲染；浅色卡片会把照片自带白底自然融进背景。
  final image = sourceImage;

  // 命中缓存：源图未变则直接复用上次渲染结果
  final cached = _renderCache[bike.id];
  if (cached != null && cached.source == image) {
    return cached.renderedPath;
  }

  // 画布按图片真实宽高比适配到 4:3 目标框内：
  // 竖图/方图不再被 400x300 硬框塞出大量左右留白
  var logicalSize = const Size(400, 300);
  final real = await _decodeImageSize(image);
  if (real != null && real.width > 0 && real.height > 0) {
    final ar = real.width / real.height;
    if (ar >= 4 / 3) {
      logicalSize = Size(400, 400 / ar);
    } else {
      logicalSize = Size(300 * ar, 300);
    }
  }

  // 渲染前先解码 + 自适应提亮，得到可直接同步绘制的 ui.Image。
  // 离屏渲染不等待 FutureBuilder，必须把异步工作提前做完。
  final lifted = await loadLiftedImage(image);

  String? rendered;
  for (var attempt = 1; attempt <= 2; attempt++) {
    try {
      rendered = await HomeWidget.renderFlutterWidget(
        BikeImageWidget(
          bike: bike,
          fit: BoxFit.contain,
          overrideImage: lifted,
        ),
        key: 'bike_image',
        logicalSize: logicalSize,
        pixelRatio: 1,
      ) as String?;
      break;
    } catch (e) {
      debugPrint('渲染桌面组件图片失败（第 $attempt 次）: $e');
      if (attempt == 2) {
        _renderCache.remove(bike.id);
        rethrow;
      }
      await Future.delayed(const Duration(seconds: 2));
    }
  }
  _renderCache[bike.id] =
      _RenderCacheEntry(source: image, renderedPath: rendered);
  return rendered;
}

/// 组装要写入桌面组件的数据。纯函数、可单测——把「算什么」与「怎么跨平台写」
/// 分开：这里只产出键值对，[updateBikeWidget] 负责通过插件落到原生。
///
/// [imagePath] 为本次渲染结果；为 null 且车本身无图时写空串清掉旧图，
/// 为 null 但车有图时则不写入该键，保留上次渲染图（见下方调用处）。
Map<String, String> buildWidgetData(
  Bike bike, {
  String? imagePath,
  MaintenanceItem? nextService,
}) {
  // 目标与百分比都由 Dart 单点算好（odo_goal.dart 的 odoProgress），
  // Kotlin 只负责把百分比画到 ProgressBar，不再自己算 odo/goal 比例。
  // 两端共用同一份语义：本周期（上一个整千 → 下一个整千）的完成度。
  final odo = odoProgress(bike.odometerKm);
  final data = <String, String>{
    'bike_name': bike.displayName,
    'bike_category': bike.category,
    'bike_location': bike.location,
    'bike_odo_km': '${bike.odometerKm}',
    'bike_odo_goal': '${odo.goal}',
    'bike_odo_progress': '${odo.percent}',
    'widget_bike_id': bike.id,
    // Kotlin 据此选择静态透明车身图（内置车）或渲染图（用户上传）
    'widget_bike_builtin': isBuiltInWidgetImage(bike.image) ? '1' : '0',
  };
  if (nextService != null) {
    final st = nextService.statusNow();
    data
      ..['next_service_name'] = nextService.name
      ..['next_service_remaining'] = '${nextService.remainingDisplay}'
      // 双周期提示：时间轴先到时显示「剩 N 天」，里程轴先到显示「剩 N km」
      ..['next_service_hint'] = st.hint
      ..['next_service_state'] = st.state
      ..['next_service_progress'] = (st.progress * 100).round().toString();
  } else {
    // 没有保养项时清空，避免组件残留上一辆车的提醒
    data
      ..['next_service_name'] = ''
      ..['next_service_remaining'] = ''
      ..['next_service_hint'] = ''
      ..['next_service_state'] = ''
      ..['next_service_progress'] = '';
  }
  return data;
}

/// 把某辆车推送到桌面小组件（图片离线渲染，数据保存在手机本地）
Future<void> updateBikeWidget(
  Bike bike, {
  List<MaintenanceItem>? maintenanceItems,
}) async {
  // 浏览器测试模式没有桌面组件，连离屏渲染都不要尝试（插件会报错并拖慢 2 秒）。
  if (kIsWeb) return;
  final builtin = isBuiltInWidgetImage(bike.image);
  String? imagePath;
  try {
    // 浅色玻璃组件：内置车用 Android 静态透明车身图（深蓝灰），
    // 不走离屏渲染，彻底避开渲染产物可能带白底的问题；
    // 用户上传的照片按原样渲染，白底会和浅卡自然融合。
    imagePath = await _renderBikeImage(bike);
  } catch (e) {
    debugPrint('渲染桌面组件图片失败: $e');
  }

  try {
    // 推组件是写操作：绑定车若是内置车（不在车库），这里顺便把默认保养项建好，
    // 否则组件上永远显示「下次保养 · 未设置」。读路径不再补模板。
    final items = maintenanceItems ??
        await MaintenanceItemStore.ensureForBike(
          bike.id,
          bikeOdoKm: bike.odometerKm,
        );
    final data = buildWidgetData(
      bike,
      nextService: nextMaintenanceDue(items, now: DateTime.now()),
    );
    for (final entry in data.entries) {
      await HomeWidget.saveWidgetData(entry.key, entry.value);
    }
    // 渲染失败时不要把 bike_image 覆盖成空：保留上次的渲染图，
    // 组件上旧车图仍可显示（图只在真正有新渲染结果时才更新）
    final hadImage = bike.image != null && bike.image!.isNotEmpty;
    if (builtin) {
      // 必须清空旧渲染图路径：否则 Kotlin 会继续用上一次的 bitmap，
      // 把本该显示的静态透明车身图盖掉。
      await HomeWidget.saveWidgetData('bike_image', '');
    } else if (imagePath != null || !hadImage) {
      await HomeWidget.saveWidgetData('bike_image', imagePath ?? '');
    }

    // 两个尺寸的组件都要刷新，各自是独立的 Provider
    for (final receiver in kWidgetReceivers) {
      await HomeWidget.updateWidget(
        name: receiver,
        androidName: receiver,
        iOSName: 'BikeWidget',
      );
    }
  } catch (e) {
    debugPrint('更新桌面组件失败（非 Android/iOS 平台可忽略）: $e');
  }
}
