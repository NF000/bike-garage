import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'theme.dart';

/// 路径校验结果缓存：同一路径只校验一次。
final Map<String, bool> _pathCheckCache = {};

/// 校验本地图片路径是否位于应用私有目录（Documents / Support）内，
/// 防止本地 JSON 被篡改后把任意路径（如系统文件）传给 Image.file。
Future<bool> _isPrivatePath(String path) async {
  final cached = _pathCheckCache[path];
  if (cached != null) return cached;
  bool ok = false;
  try {
    final docs = (await getApplicationDocumentsDirectory()).path;
    final support = (await getApplicationSupportDirectory()).path;
    final norm = Directory(path).path;
    ok = norm.startsWith(docs) || norm.startsWith(support);
  } catch (_) {
    ok = false;
  }
  _pathCheckCache[path] = ok;
  return ok;
}

/// Web 测试模式里 image_picker 返回的是 blob:/http(s): URL，
/// 没有对应的实体文件，改用 NetworkImage 即可显示。
bool _isWebImage(String path) =>
    kIsWeb &&
    (path.startsWith('blob:') ||
        path.startsWith('http:') ||
        path.startsWith('https:'));

/// 统一处理车辆图片：assets 资源、本地文件路径或浏览器 URL，均可正常显示。
class BikeImageWidget extends StatelessWidget {
  final Bike bike;
  final BoxFit fit;

  /// 列表等小尺寸场景传入，避免整图解码浪费内存
  final int? cacheWidth;

  /// 桌面组件离屏渲染专用：预先解码并自适应提亮好的 ui.Image。
  /// 传入后直接同步绘制（RawImage），绕过 FutureBuilder —— 因为
  /// renderFlutterWidget 一次性 build/paint，不等待异步。
  final ui.Image? overrideImage;

  const BikeImageWidget({
    required this.bike,
    this.fit = BoxFit.contain,
    this.cacheWidth,
    this.overrideImage,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final image = bike.image;
    if (image == null || image.isEmpty) {
      return const SizedBox.shrink();
    }
    if (overrideImage != null) {
      return RawImage(image: overrideImage!, fit: fit);
    }
    if (image.startsWith('assets/')) {
      return Image.asset(
        image,
        fit: fit,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => const _BrokenImageHint(),
      );
    }
    if (_isWebImage(image)) {
      return Image.network(
        image,
        fit: fit,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => const _BrokenImageHint(),
      );
    }
    return _LocalImage(path: image, fit: fit, cacheWidth: cacheWidth);
  }
}

/// 本地文件图片：先校验路径在应用私有目录内再加载，
/// 校验失败或文件失效时降级为空白，不整页报错。
class _LocalImage extends StatelessWidget {
  final String path;
  final BoxFit fit;
  final int? cacheWidth;

  const _LocalImage(
      {required this.path, required this.fit, required this.cacheWidth});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isPrivatePath(path),
      builder: (context, snapshot) {
        // 路径校验还没回来时保持空白，避免「先闪一下失效提示再出图」
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        if (snapshot.data != true) return const _BrokenImageHint();
        return Image.file(
          File(path),
          fit: fit,
          cacheWidth: cacheWidth,
          errorBuilder: (_, __, ___) => const _BrokenImageHint(),
        );
      },
    );
  }
}

/// 图片文件丢失 / 解不出来时的显式提示。
/// 以前这里返回 `SizedBox.shrink()`，用户只看到一块空的浅灰底，
/// 分不清「这辆车没设图」和「图坏了」。
class _BrokenImageHint extends StatelessWidget {
  const _BrokenImageHint();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image_outlined,
                  size: 28, color: AppTheme.textHint),
              SizedBox(height: 4),
              Text('图片已丢失',
                  style: TextStyle(fontSize: 11, color: AppTheme.textHint)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 车辆展示图：
/// - 有真实图片（bike.image）时显示图片（透明底或照片均可）；
/// - 否则回退到「主题色渐变 + 图标 + 名称」的离线占位图。
class BikePlaceholder extends StatelessWidget {
  final Bike bike;

  /// 小尺寸缩略图场景传入，避免整图解码浪费内存
  final int? cacheWidth;

  const BikePlaceholder({required this.bike, this.cacheWidth, super.key});

  @override
  Widget build(BuildContext context) {
    final image = bike.image;
    if (image != null && image.isNotEmpty) {
      // 底衬用主题浅主色纯色（与详情页大图、桌面组件同色系），不用渐变
      return Container(
        decoration: const BoxDecoration(color: AppTheme.imageBackdrop),
        padding: const EdgeInsets.all(12),
        child: BikeImageWidget(bike: bike, cacheWidth: cacheWidth),
      );
    }
    return _NoImagePlaceholder(bike: bike);
  }
}

/// 无图占位：中性浅底 + 主色图标 + 次级文字，不抢眼、不使用渐变。
class _NoImagePlaceholder extends StatelessWidget {
  final Bike bike;

  const _NoImagePlaceholder({required this.bike});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: AppTheme.imageBackdrop),
      child: Center(
        // 缩略图场景容器可能很小（如 56×44），内容按容器自适应缩放，
        // 避免图标 + 文字超出容器触发 RenderFlex 溢出。
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.directions_bike_outlined,
                    size: 40, color: AppTheme.primary),
                const SizedBox(height: 6),
                Text(
                  bike.displayName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: AppTheme.fsMeta,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
