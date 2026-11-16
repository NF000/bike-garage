import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'bike_placeholder.dart';
import 'models.dart';
import 'odo_goal.dart';

/// 与 Android 端 receiver 类名保持一致。
/// 两个尺寸的组件是两个独立的 AppWidgetProvider，
/// 必须逐个发 APPWIDGET_UPDATE，否则没被点名的那一个会一直显示旧数据。
const List<String> kWidgetReceivers = <String>[
  'BikeWidgetReceiver', // 标准版 4x2
  'BikeWidgetReceiverSmall', // 紧凑版 2x2
];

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
  final image = bike.image;
  if (image == null || image.isEmpty) return null;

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

  String? rendered;
  for (var attempt = 1; attempt <= 2; attempt++) {
    try {
      rendered = await HomeWidget.renderFlutterWidget(
        BikeImageWidget(bike: bike, fit: BoxFit.contain),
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
  _renderCache[bike.id] = _RenderCacheEntry(source: image, renderedPath: rendered);
  return rendered;
}

/// 把某辆车推送到桌面小组件（图片离线渲染，数据保存在手机本地）
Future<void> updateBikeWidget(Bike bike) async {
  String? imagePath;
  try {
    // 渲染车辆图（支持内置透明抠图 / 用户上传的本地照片），
    // 透明底的车直接浮在组件卡片背景上（带烘焙好的落地投影，
    // 见 assets/bikes/vook_one_widget.png）。
    imagePath = await _renderBikeImage(bike);
  } catch (e) {
    debugPrint('渲染桌面组件图片失败: $e');
  }

  try {
    await HomeWidget.saveWidgetData('bike_name', bike.displayName);
    await HomeWidget.saveWidgetData('bike_category', bike.category);
    // 渲染失败时不要把 bike_image 覆盖成空：保留上次的渲染图，
    // 组件上旧车图仍可显示（图只在真正有新渲染结果时才更新）
    final hadImage = bike.image != null && bike.image!.isNotEmpty;
    if (imagePath != null || !hadImage) {
      await HomeWidget.saveWidgetData('bike_image', imagePath ?? '');
    }
    await HomeWidget.saveWidgetData('bike_location', bike.location);
    await HomeWidget.saveWidgetData('bike_odo_km', '${bike.odometerKm}');
    // 进度条目标由 Dart 单点计算后一并推送，Kotlin 侧不再重复实现公式
    await HomeWidget.saveWidgetData(
        'bike_odo_goal', '${odoGoal(bike.odometerKm)}');
    // 记录当前组件车 id：用于启动时判断是否需要自动推送默认车，
    // 以及"我的"页面正确显示"桌面组件中"
    await HomeWidget.saveWidgetData('widget_bike_id', bike.id);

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
