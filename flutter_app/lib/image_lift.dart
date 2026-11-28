import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;

/// 自适应提亮：让深色车在近黑桌面组件底上依然清晰。
///
/// 原理（与 tools/prepare_bike_art.py 的 adaptive_lift 完全一致）：
/// 取主体像素（alpha > 128）的平均亮度 mean，mean 低于 [floor] 时按
/// gamma = log(mean/255)/log(floor/255) 做幂曲线提亮；只提亮不压暗，
/// 亮车 gamma=1 原样返回，避免统一倍率把白车搞过曝。
///
/// 这是「组件渲染前」的预处理：离屏渲染 renderFlutterWidget 一次性
/// build/paint，不等待 FutureBuilder，所以图片必须先解码提亮成 ui.Image，
/// 再交给 RawImage 同步绘制。

const double kLiftFloor = 108;
const double kLiftCap = 1.9;
const int _alphaThreshold = 128;

/// 按主体平均亮度算 gamma —— 纯函数，便于单测。
/// 返回值在 [1.0, cap] 区间；mean >= floor 或 mean <= 0 时返回 1.0。
double computeLiftGamma(double mean, {double floor = kLiftFloor, double cap = kLiftCap}) {
  if (mean <= 0 || mean >= floor) return 1.0;
  final raw = math.log(mean / 255) / math.log(floor / 255);
  if (!raw.isFinite) return 1.0;
  return raw.clamp(1.0, cap);
}

/// 从 RGBA 像素统计主体（alpha > 阈值）平均亮度 —— 纯函数，便于单测。
double averageLumaOfOpaque(Uint8List rgba) {
  double sum = 0;
  int count = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i + 3] <= _alphaThreshold) continue;
    // Rec.709 亮度权重，与 Python 端一致
    sum += 0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2];
    count++;
  }
  return count == 0 ? 0 : sum / count;
}

/// 预计算 256 项 gamma 查找表，避免逐像素 pow（百万像素下快一个数量级）。
Uint8List _buildGammaLut(double gamma) {
  final lut = Uint8List(256);
  if (gamma == 1.0) {
    for (var i = 0; i < 256; i++) {
      lut[i] = i;
    }
    return lut;
  }
  for (var i = 0; i < 256; i++) {
    final v = 255.0 * _pow(i / 255.0, 1.0 / gamma);
    lut[i] = v < 0 ? 0 : (v > 255 ? 255 : v.round());
  }
  return lut;
}

// dart:math 的 pow 对 int 有优化路径，这里统一走 double
double _pow(double base, double exp) {
  // 避免引入 dart:math 时与 UI 的 Color 类型冲突，用指数对数手算
  return math.exp(exp * math.log(base));
}

/// 对 RGBA 像素原地应用 gamma（alpha 不变）—— 纯函数，便于单测。
void applyGammaLut(Uint8List rgba, Uint8List lut) {
  for (var i = 0; i < rgba.length; i += 4) {
    rgba[i] = lut[rgba[i]];
    rgba[i + 1] = lut[rgba[i + 1]];
    rgba[i + 2] = lut[rgba[i + 2]];
  }
}

/// 解码 + 提亮缓存：同一路径只处理一次。
final Map<String, ui.Image?> _liftedCache = {};

/// 加载图片（assets 或本地文件），按需提亮，返回可直接 RawImage 渲染的 ui.Image。
/// 调用方负责在不再使用时 dispose —— 但本函数返回的是缓存实例，请勿 dispose。
Future<ui.Image?> loadLiftedImage(String path) async {
  if (_liftedCache.containsKey(path)) return _liftedCache[path];
  ui.Image? result;
  try {
    Uint8List bytes;
    if (path.startsWith('assets/')) {
      bytes = (await rootBundle.load(path)).buffer.asUint8List();
    } else if (kIsWeb) {
      // Web 测试模式没有桌面组件，走不到这里；返回 null 让调用方降级
      return null;
    } else {
      bytes = await File(path).readAsBytes();
    }
    result = await _liftBytes(bytes);
  } catch (e) {
    debugPrint('loadLiftedImage 失败 $path: $e');
    result = null;
  }
  _liftedCache[path] = result;
  return result;
}

Future<ui.Image?> _liftBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (byteData == null) return image;
  final pixels = Uint8List.fromList(byteData.buffer.asUint8List());
  final mean = averageLumaOfOpaque(pixels);
  final gamma = computeLiftGamma(mean);
  if (gamma == 1.0) return image; // 亮车：原样返回，零额外开销

  applyGammaLut(pixels, _buildGammaLut(gamma));
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    image.width,
    image.height,
    ui.PixelFormat.rgba8888,
    (lifted) => completer.complete(lifted),
  );
  final lifted = await completer.future;
  image.dispose();
  return lifted;
}
