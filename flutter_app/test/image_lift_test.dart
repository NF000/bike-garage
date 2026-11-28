import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bike_garage/image_lift.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('自适应提亮 gamma 算法', () {
    test('亮车不提亮（mean >= floor）', () {
      expect(computeLiftGamma(200), 1.0);
      expect(computeLiftGamma(108), 1.0);
      expect(computeLiftGamma(150), 1.0);
    });

    test('暗车按亮度自适应提亮，越暗 gamma 越大', () {
      final g90 = computeLiftGamma(90);
      final g44 = computeLiftGamma(44);
      expect(g90, greaterThan(1.0));
      expect(g44, greaterThan(g90));
    });

    test('gamma 有上限，极暗图不会无限放大噪点', () {
      expect(computeLiftGamma(5), kLiftCap);
      expect(computeLiftGamma(0), 1.0); // 无主体：不提亮
    });

    test('非有限值安全返回 1.0', () {
      expect(computeLiftGamma(double.nan), 1.0);
      expect(computeLiftGamma(double.infinity), 1.0);
    });
  });

  group('主体平均亮度统计', () {
    test('只统计不透明像素，忽略透明背景', () {
      // 2 像素：一个白(255)不透明，一个黑(0)全透明
      final rgba = Uint8List.fromList([
        255, 255, 255, 255, // 主体白
        0, 0, 0, 0, // 透明背景
      ]);
      expect(averageLumaOfOpaque(rgba), closeTo(255, 0.5));
    });

    test('全透明返回 0', () {
      final rgba = Uint8List.fromList([10, 20, 30, 0, 40, 50, 60, 100]);
      // 100 <= 128 阈值，视为透明
      expect(averageLumaOfOpaque(rgba), 0);
    });

    test('Rec.709 权重正确', () {
      // 纯红 (255,0,0) 亮度 = 0.2126*255 ≈ 54.2
      final rgba = Uint8List.fromList([255, 0, 0, 255]);
      expect(averageLumaOfOpaque(rgba), closeTo(54.2, 0.5));
    });
  });

  group('gamma LUT 应用', () {
    test('gamma=1 时像素不变', () {
      final lut = Uint8List(256);
      for (var i = 0; i < 256; i++) {
        lut[i] = i;
      }
      final px = Uint8List.fromList([10, 20, 30, 255, 200, 100, 50, 128]);
      applyGammaLut(px, lut);
      expect(px, [10, 20, 30, 255, 200, 100, 50, 128]);
    });

    test('提亮 gamma>1 时暗像素变亮，alpha 保持不变', () {
      // 构造 gamma=1.9 的 LUT（用模块的公开路径间接验证单调性）
      final lut = Uint8List(256);
      for (var i = 0; i < 256; i++) {
        lut[i] = (255 * _powForTest(i / 255, 1 / 1.9)).round().clamp(0, 255);
      }
      final px = Uint8List.fromList([10, 20, 30, 255]);
      applyGammaLut(px, lut);
      expect(px[0], greaterThan(10)); // 暗部被提亮
      expect(px[1], greaterThan(20));
      expect(px[3], 255); // alpha 不变
    });
  });
}

double _powForTest(double base, double exp) => math.exp(exp * (base == 0 ? 0 : math.log(base)));
