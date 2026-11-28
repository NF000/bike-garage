import 'package:bike_garage/garage_actions.dart';
import 'package:bike_garage/models.dart';
import 'package:flutter_test/flutter_test.dart';

Bike _sample() => Bike(
      id: 'old_id',
      brand: 'VOOK',
      model: 'ONE',
      category: '公路车',
      year: 2024,
      price: 3000,
      color: '#2d3436',
      description: '原描述',
      specs: const {'车架': '碳纤维'},
      image: 'bike_images/old.png',
      isCustom: true,
      location: '老位置',
      odometerKm: 500,
      specSource: 'manual',
      parkedAt: '公司车棚',
      parkedAtMillis: 123456,
    );

Bike _build({
  Bike? base,
  String id = 'new_id',
  String brand = 'VOOK',
  String model = 'ONE',
  int odometerKm = 600,
}) =>
    buildBikeForSave(
      base: base,
      id: id,
      brand: brand,
      model: model,
      category: '公路车',
      year: 2025,
      price: 3200,
      color: '#0a3d62',
      description: '新描述',
      specs: const {'轮组': '铝合金'},
      image: null,
      location: '新位置',
      odometerKm: odometerKm,
      fromAi: true,
      now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );

void main() {
  group('buildBikeForSave 以原记录为底保全字段', () {
    test('表单未覆盖的字段（停车位置/时间）不被回退成默认值', () {
      final saved = _build(base: _sample());
      expect(saved.parkedAt, '公司车棚');
      expect(saved.parkedAtMillis, 123456);
      expect(saved.image, isNull); // 表单传 null + clearImage → 清空
      expect(saved.isCustom, isTrue);
    });

    test('表单字段正确写入', () {
      final saved = _build(base: _sample());
      expect(saved.brand, 'VOOK');
      expect(saved.model, 'ONE');
      expect(saved.year, 2025);
      expect(saved.price, 3200);
      expect(saved.color, '#0a3d62');
      expect(saved.description, '新描述');
      expect(saved.category, '公路车');
      expect(saved.location, '新位置');
      expect(saved.odometerKm, 600);
    });

    test('specs 与 specSource 按入参写入，且 specs 是独立副本', () {
      final source = <String, String>{'轮组': '铝合金'};
      final saved = buildBikeForSave(
        base: _sample(),
        id: 'x',
        brand: 'A',
        model: 'B',
        category: '山地车',
        year: 2024,
        price: 1,
        color: '#fff',
        description: '',
        specs: source,
        image: 'x.png',
        location: '',
        odometerKm: 0,
        fromAi: true,
      );
      expect(saved.specs, {'轮组': '铝合金'});
      expect(saved.specsFromAi, isTrue);
      source['轮组'] = '改了';
      expect(saved.specs['轮组'], '铝合金', reason: '不应共享同一 Map');
    });

    test('fromAi=false 时来源标记为 manual', () {
      final saved = buildBikeForSave(
        base: _sample(),
        id: 'x',
        brand: 'A',
        model: 'B',
        category: '山地车',
        year: 2024,
        price: 1,
        color: '#fff',
        description: '',
        specs: const {},
        image: null,
        location: '',
        odometerKm: 0,
        fromAi: false,
      );
      expect(saved.specSource, 'manual');
    });

    test('新增模式（base 为 null）空 id 生成 custom_ 前缀 id', () {
      final saved = _build(base: null, id: '');
      expect(saved.id, startsWith('custom_'));
      expect(saved.id, 'custom_1700000000000');
    });

    test('显式 id 时原样使用', () {
      expect(_build(base: null, id: 'given').id, 'given');
    });
  });
}
