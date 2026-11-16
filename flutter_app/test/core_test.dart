import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bike_showcase/bike_lookup.dart';
import 'package:bike_showcase/local_data.dart';
import 'package:bike_showcase/lookup_config.dart';
import 'package:bike_showcase/maintenance.dart';
import 'package:bike_showcase/models.dart';
import 'package:bike_showcase/odo_goal.dart';
import 'package:bike_showcase/ride_store.dart';

void main() {
  group('里程进度条目标（Dart 单点公式）', () {
    test('常规里程与整千边界', () {
      expect(odoGoal(0), 1000);
      expect(odoGoal(1), 1000);
      expect(odoGoal(999), 1000);
      expect(odoGoal(1000), 2000);
      expect(odoGoal(4000), 5000);
      expect(odoGoal(4236), 5000);
      expect(odoGoal(4999), 5000);
      expect(odoGoal(5000), 6000);
    });

    test('负数按 0 处理，进度永远不超过满格', () {
      expect(odoGoal(-5), 1000);
      for (var km = 0; km <= 12000; km += 137) {
        final goal = odoGoal(km);
        expect(goal, greaterThan(km), reason: '目标必须严格大于当前里程 ($km)');
        expect(km / goal, lessThanOrEqualTo(1.0));
      }
    });

    test('整千公里时不再出现「满格后回落」', () {
      expect(3999 / odoGoal(3999), closeTo(0.9998, 0.0001));
      expect(4000 / odoGoal(4000), closeTo(0.8, 0.0001));
      expect(4001 / odoGoal(4001), closeTo(0.8002, 0.0001));
    });
  });

  group('Bike 序列化', () {
    Bike sample() => const Bike(
          id: 'custom_1',
          brand: 'VOOK',
          model: 'ONE',
          category: '公路车',
          year: 2026,
          price: 4999,
          color: '#2d3436',
          description: '测试车',
          specs: {'车架': '碳纤维', '变速': '1x13'},
          image: 'assets/bikes/vook_one_widget.png',
          isCustom: true,
          location: '小区车棚',
          odometerKm: 4236,
        );

    test('JSON 往返不丢字段', () {
      final restored = Bike.fromJson(sample().toJson());
      expect(restored.id, sample().id);
      expect(restored.displayName, 'VOOK ONE');
      expect(restored.specs, sample().specs);
      expect(restored.image, sample().image);
      expect(restored.isCustom, isTrue);
      expect(restored.location, '小区车棚');
      expect(restored.odometerKm, 4236);
    });

    test('缺字段 / 类型异常都能容错', () {
      final minimal = Bike.fromJson(<String, dynamic>{});
      expect(minimal.id, isEmpty); // 交给 BikeStore.load 过滤
      expect(minimal.category, '公路车');
      expect(minimal.odometerKm, 0);
      expect(minimal.specs, isEmpty);

      final loose = Bike.fromJson(<String, dynamic>{
        'id': 'x',
        'year': '2024',
        'price': '8800',
        'specs': <String, String>{'轮组': '700c'},
      });
      expect(loose.year, 2024);
      expect(loose.price, 8800);
      expect(loose.specs['轮组'], '700c');
    });

    test('copyWith 保留未覆盖字段，clearImage 可清空图片', () {
      final a = sample().copyWith(odometerKm: 5000, location: '公司地库');
      expect(a.odometerKm, 5000);
      expect(a.location, '公司地库');
      expect(a.brand, 'VOOK');
      expect(a.image, isNotNull);

      final b = sample().copyWith(clearImage: true);
      expect(b.image, isNull);
      expect(b.specs, sample().specs);
    });

    test('colorValue 对非法色值回退而非抛异常', () {
      expect(
        const Bike(
          id: 'x', brand: 'A', model: 'B', category: 'C', year: 2024,
          price: 0, color: 'not-a-color', description: '', specs: {},
        ).colorValue,
        const Color(0xFF2d3436),
      );
    });

    test('新增字段往返与默认值', () {
      final plain = Bike.fromJson(<String, dynamic>{'id': 'a'});
      expect(plain.specSource, 'manual');
      expect(plain.parkedAt, isEmpty);
      expect(plain.parkedAtMillis, 0);
      expect(plain.hasParking, isFalse);

      final parked = sample().copyWith(
        specSource: 'ai',
        parkedAt: '商场 B2',
        parkedAtMillis: 1700000000000,
      );
      final restored = Bike.fromJson(parked.toJson());
      expect(restored.specsFromAi, isTrue);
      expect(restored.parkedAt, '商场 B2');
      expect(restored.parkedAtMillis, 1700000000000);
      expect(restored.hasParking, isTrue);
      expect(restored.odometerKm, 4236, reason: '新增字段不能挤掉旧字段');
    });

    test('clearParking 同时清文字与时间戳，不动里程', () {
      final parked = sample().copyWith(
          parkedAt: 'B2', parkedAtMillis: 1700000000000);
      final cleared = parked.copyWith(clearParking: true);
      expect(cleared.parkedAt, isEmpty);
      expect(cleared.parkedAtMillis, 0);
      expect(cleared.odometerKm, 4236);
    });
  });

  group('本地车型搜索', () {
    test('空查询返回目录前 N 辆', () {
      expect(lookupBikes('', limit: 4).length, 4);
      expect(lookupBikes('  ', limit: 4).first.id, allBikes.first.id);
    });

    test('品牌 / 型号 / 类别可命中', () {
      expect(lookupBikes('Trek').first.brand, contains('Trek'));
      expect(lookupBikes('Emonda').first.model, contains('Emonda'));
      expect(lookupBikes('山地车').first.category, '山地车');
    });

    test('无结果时回退展示全部，而不是给一个空页面', () {
      final r = lookupBikes('zzzz-not-exist', limit: 3);
      expect(r.length, 3);
      expect(r.first.id, allBikes.first.id);
    });

    test('findBikeById', () {
      expect(findBikeById('vook_one')?.displayName, 'VOOK ONE');
      expect(findBikeById('nope'), isNull);
    });
  });

  group('联网查车型参数：返回解析容错', () {
    test('正常结构可解析', () {
      final s = BikeSuggestion.fromJson(<String, dynamic>{
        'brand': 'VOOK',
        'model': 'ONE',
        'category': '公路车',
        'year': 2025,
        'price': 4999,
        'description': '轻量公路车',
        'specs': <String, dynamic>{'车架': '碳纤维', '变速': '1x13'},
      });
      expect(s.brand, 'VOOK');
      expect(s.category, '公路车');
      expect(s.price, 4999);
      expect(s.specs.length, 2);
      expect(s.isEmpty, isFalse);
    });

    test('类别必须收敛到下拉框白名单', () {
      String cat(String raw) => BikeSuggestion.fromJson(<String, dynamic>{
            'category': raw,
            'specs': <String, dynamic>{},
          }).category;
      expect(cat('公路车'), '公路车');
      expect(cat('Road Bike'), '公路车');
      expect(cat('山地'), '山地车');
      expect(cat('Gravel'), 'gravel 碎石车');
      expect(cat('电动自行车'), '电动助力');
      expect(cat('火星车'), '其他');
      for (final c in [
        '公路车', '山地车', '电动助力', '智能骑行',
        'gravel 碎石车', '童车', '其他'
      ]) {
        expect(kLookupCategories.contains(cat(c)), isTrue);
      }
    });

    test('价格带货币符号、年份异常、specs 为数组都能容错', () {
      final s = BikeSuggestion.fromJson(<String, dynamic>{
        'price': '¥3,999 元',
        'year': '0000',
        'specs': [
          {'name': '车架', 'value': '铝合金'},
          {'name': '刹车', 'value': '碟刹'},
          {'name': '空值', 'value': ''},
        ],
      });
      expect(s.price, 3999);
      expect(s.year, DateTime.now().year);
      expect(s.specs.length, 2);
      expect(s.specs['车架'], '铝合金');
    });

    test('空结果被识别，避免把幻觉当成功', () {
      final s = BikeSuggestion.fromJson(<String, dynamic>{});
      expect(s.isEmpty, isTrue);
      expect(s.category, '其他');
      expect(s.specs, isEmpty);
    });
  });

  group('联网查询配置', () {
    test('isReady 要求三项齐全', () {
      expect(const LookupConfig().isReady, isFalse);
      expect(const LookupConfig(baseUrl: 'https://x/v1', model: 'm').isReady,
          isFalse);
      expect(
          const LookupConfig(
                  baseUrl: 'https://x/v1', model: 'm', apiKey: 'sk-1')
              .isReady,
          isTrue);
    });

    test('配置 JSON 往返', () {
      const c = LookupConfig(
          baseUrl: 'https://x/v1', model: 'm', apiKey: 'sk-1');
      final restored = LookupConfig.fromJson(c.toJson());
      expect(restored.baseUrl, c.baseUrl);
      expect(restored.apiKey, c.apiKey);
      expect(restored.model, c.model);
    });

    test('预设自带端点但不含密钥', () {
      expect(kLookupPresets.length, greaterThanOrEqualTo(4));
      for (final p in kLookupPresets.take(4)) {
        expect(p.baseUrl.startsWith('https://'), isTrue);
        expect(p.model, isNotEmpty);
      }
    });
  });

  group('按里程保养（自行车规则）', () {
    test('规则只含人力自行车项目', () {
      expect(kMaintenanceRules.length, 5);
      for (final r in kMaintenanceRules) {
        expect(r.intervalKm, greaterThan(0));
        expect(r.name.contains('电池'), isFalse);
        expect(r.name.contains('固件'), isFalse);
        expect(r.name.contains('电机'), isFalse);
      }
    });

    test('整周期边界同样是「严格下一个」，不会出现 0 km 剩余', () {
      final list = maintenanceStatuses(200, 'bike', <String, int>{});
      final chain = list.first;
      expect(chain.rule.intervalKm, 200);
      expect(chain.nextKm, 400);
      expect(chain.remaining, 200);
      expect(chain.neverDone, isTrue);
      for (var km = 0; km <= 6000; km += 37) {
        for (final st in maintenanceStatuses(km, 'bike', <String, int>{})) {
          expect(st.remaining, greaterThan(0));
          expect(st.remaining, lessThanOrEqualTo(st.rule.intervalKm));
        }
      }
    });

    test('标记已保养后从当前里程重新计', () {
      final lastDone = <String, int>{'bike|chain': 1000};
      final st = maintenanceStatuses(1230, 'bike', lastDone).first;
      expect(st.doneAtKm, 1000);
      expect(st.nextKm, 1400);
      expect(st.remaining, 170);
      expect(st.neverDone, isFalse);
    });

    test('里程被改小也不会算出负数或崩掉', () {
      final lastDone = <String, int>{'bike|chain': 5000};
      final st = maintenanceStatuses(120, 'bike', lastDone).first;
      expect(st.remaining, greaterThan(0));
      expect(st.remaining, lessThanOrEqualTo(200));
    });

    test('临近下次保养时 dueSoon 为真', () {
      final st = maintenanceStatuses(190, 'bike', <String, int>{}).first;
      expect(st.dueSoon, isTrue);
      final far = maintenanceStatuses(10, 'bike', <String, int>{}).first;
      expect(far.dueSoon, isFalse);
    });
  });

  group('骑行记录统计', () {
    final entries = <RideEntry>[
      RideEntry(bikeId: 'a', km: 20, millis: 1700000000000),
      RideEntry(bikeId: 'b', km: 30, millis: 1700100000000),
      RideEntry(bikeId: 'a', km: 15, millis: 1700200000000),
    ];

    test('总量 / 次数 / 按车筛选', () {
      expect(RideStore.totalKm(entries), 65);
      expect(RideStore.totalKm(entries, 'a'), 35);
      expect(RideStore.rideCount(entries), 3);
      expect(RideStore.rideCount(entries, 'b'), 1);
    });

    test('本月统计只算当月', () {
      final now = DateTime(2026, 11, 20);
      final data = <RideEntry>[
        RideEntry(
            bikeId: 'a',
            km: 20,
            millis: DateTime(2026, 11, 2).millisecondsSinceEpoch),
        RideEntry(
            bikeId: 'a',
            km: 15,
            millis: DateTime(2026, 11, 18).millisecondsSinceEpoch),
        RideEntry(
            bikeId: 'b',
            km: 30,
            millis: DateTime(2026, 10, 20).millisecondsSinceEpoch),
      ];
      expect(RideStore.monthKm(data, now), 35);
      expect(RideStore.monthKm(data, now, 'b'), 0);
      expect(RideStore.monthKm(data, DateTime(2026, 10, 25)), 30);
    });

    test('recent 按时间倒序并限量', () {
      final sorted = <RideEntry>[...entries]
        ..sort((x, y) => y.millis.compareTo(x.millis));
      expect(RideStore.recent(sorted, limit: 2).length, 2);
      expect(RideStore.recent(sorted, limit: 2).first.km, 15);
      expect(RideStore.recent(sorted, bikeId: 'b').single.km, 30);
    });

    test('JSON 往返与坏记录容错', () {
      final e = RideEntry.fromJson(entries.first.toJson());
      expect(e.bikeId, 'a');
      expect(e.km, 20);
      final bad = RideEntry.fromJson(<String, dynamic>{'km': 'oops'});
      expect(bad.km, 0);
      expect(bad.bikeId, isEmpty);
    });
  });
}
