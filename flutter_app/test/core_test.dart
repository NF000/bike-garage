import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bike_garage/bike_lookup.dart';
import 'package:bike_garage/local_data.dart';
import 'package:bike_garage/lookup_config.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/odo_goal.dart';
import 'package:bike_garage/ride_store.dart';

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
        final p = odoProgress(km);
        expect(p.fraction, lessThanOrEqualTo(1.0));
        expect(p.fraction, greaterThanOrEqualTo(0.0));
        expect(p.remainingKm, goal - km);
      }
    });

    test('进度按「本周期」算，跨整千重置而不是永远接近满格', () {
      // App hero 与桌面组件共用 odoProgress，两端不再各算一份百分比
      expect(odoProgress(0).fraction, closeTo(0.0, 1e-9));
      expect(odoProgress(4236).cycleStart, 4000);
      expect(odoProgress(4236).fraction, closeTo(0.236, 1e-9));
      expect(odoProgress(4236).percent, 24);
      expect(odoProgress(4999).percent, 100);
      // 关键的「没有意义跳变」：恰好 4000 时是新周期起点，从 0 重新走
      expect(odoProgress(3999).fraction, closeTo(0.999, 1e-9));
      expect(odoProgress(4000).fraction, closeTo(0.0, 1e-9));
      expect(odoProgress(4001).fraction, closeTo(0.001, 1e-9));
      // 旧口径（km / goal）在同一批数据上会永远停在 0.83~1.0，这里显式反证
      expect(odoProgress(4236).fraction, isNot(closeTo(4236 / 5000, 1e-9)));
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
          id: 'x',
          brand: 'A',
          model: 'B',
          category: 'C',
          year: 2024,
          price: 0,
          color: 'not-a-color',
          description: '',
          specs: {},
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
      final parked =
          sample().copyWith(parkedAt: 'B2', parkedAtMillis: 1700000000000);
      final cleared = parked.copyWith(clearParking: true);
      expect(cleared.parkedAt, isEmpty);
      expect(cleared.parkedAtMillis, 0);
      expect(cleared.odometerKm, 4236);
    });
  });

  group('本地车型搜索', () {
    test('内置目录只保留 VOOK ONE', () {
      expect(allBikes.length, 1);
      expect(allBikes.single.id, 'vook_one');
    });

    test('空查询返回目录前 N 辆', () {
      expect(lookupBikes('', limit: 4).length, 1);
      expect(lookupBikes('  ', limit: 4).first.id, allBikes.first.id);
    });

    test('品牌 / 型号 / 类别可命中', () {
      expect(lookupBikes('VOOK').first.brand, 'VOOK');
      expect(lookupBikes('ONE').first.model, 'ONE');
      expect(lookupBikes('公路车').first.category, '公路车');
    });

    test('无结果返回空，交给 UI 引导联网查或手填', () {
      expect(lookupBikes('Trek'), isEmpty);
      expect(lookupBikes('zzzz-not-exist', limit: 3), isEmpty);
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
        '公路车',
        '山地车',
        '电动助力',
        '智能骑行',
        'gravel 碎石车',
        '童车',
        '其他'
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
      const c =
          LookupConfig(baseUrl: 'https://x/v1', model: 'm', apiKey: 'sk-1');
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

  group('部件保养项（本地里程摊分）', () {
    test('规则只含人力自行车项目', () {
      expect(kMaintenanceRules.length, 5);
      for (final r in kMaintenanceRules) {
        expect(r.intervalKm, greaterThan(0));
        expect(r.name.contains('电池'), isFalse);
        expect(r.name.contains('固件'), isFalse);
        expect(r.name.contains('电机'), isFalse);
      }
      final defaults = defaultMaintenanceItems('bike');
      expect(defaults, hasLength(5));
      expect(defaults.first.id, 'bike|chain');
      expect(defaults.every((i) => i.km == 0), isTrue);
    });

    test('记一次骑行只摊到这辆车的所有项目', () {
      var items = [
        ...defaultMaintenanceItems('a'),
        ...defaultMaintenanceItems('b'),
      ];
      items = addRideKmToItems(items, 'a', 120);
      expect(items.where((i) => i.bikeId == 'a').every((i) => i.km == 120),
          isTrue);
      expect(
          items.where((i) => i.bikeId == 'b').every((i) => i.km == 0), isTrue);
      items = addRideKmToItems(items, 'a', 80);
      expect(items.first.km, 200);
      expect(items.first.overdue, isTrue, reason: '达到阈值即到期');
      expect(items.first.remainingDisplay, 0);
    });

    test('旧版完成里程折算为新项目已跑公里', () {
      final items = defaultMaintenanceItems(
        'bike',
        legacyLastDone: {'bike|chain': 1000},
        bikeOdoKm: 1230,
      );
      expect(items.first.km, 230);
      expect(items.first.remaining, -30);
      expect(items.first.state, 'overdue');
      // 里程被改小时不产生负的已跑公里
      final shrunk = defaultMaintenanceItems(
        'bike',
        legacyLastDone: {'bike|chain': 5000},
        bikeOdoKm: 120,
      );
      expect(shrunk.first.km, 0);
    });

    test('临近阈值与最该保养项', () {
      final soon = defaultMaintenanceItems('bike').first.copyWith(km: 190);
      expect(soon.dueSoon, isTrue);
      expect(soon.overdue, isFalse);
      expect(soon.remainingDisplay, 10);
      expect(soon.progress, closeTo(0.95, 0.001));
      final far = defaultMaintenanceItems('bike').first.copyWith(km: 10);
      expect(far.dueSoon, isFalse);
      final next = nextMaintenanceDue([far, soon]);
      expect(next?.name, soon.name);
      expect(pendingMaintenanceCount([far, soon]), 1);
    });

    test('双周期：天数先到就算到期，即使里程远没到', () {
      final now = DateTime(2026, 11, 22);
      // 链条 200km / 90 天：只跑了 10km，但距上次保养已 91 天。
      final item = defaultMaintenanceItems('bike').first.copyWith(
            km: 10,
            lastDoneAt: DateTime(2026, 8, 22).millisecondsSinceEpoch,
          );
      final st = maintenanceStatus(item, now);
      expect(st.overdue, isTrue, reason: '时间轴先撞线');
      expect(st.hint, '已到期');
      expect(st.progress, 1.0);
      // 里程轴还有大把余量，但状态由时间轴决定
      expect(item.remaining, 190);
    });

    test('双周期：里程先到就算到期，即使天数没到', () {
      final now = DateTime(2026, 11, 22);
      final item = defaultMaintenanceItems('bike').first.copyWith(
            km: 205,
            lastDoneAt: DateTime(2026, 11, 20).millisecondsSinceEpoch,
          );
      final st = maintenanceStatus(item, now);
      expect(st.overdue, isTrue);
      expect(st.hint, '已到期');
      expect(maintenanceStatus(item, now).remainingDays, isA<int>());
    });

    test('双周期：谁更接近阈值就显示谁的剩余', () {
      final now = DateTime(2026, 11, 22);
      // 里程剩 10/200（5%），时间剩 3/90（约 3.3%）→ 时间轴更紧急
      final timeWins = defaultMaintenanceItems('bike').first.copyWith(
            km: 190,
            lastDoneAt: DateTime(2026, 8, 27).millisecondsSinceEpoch,
          );
      expect(maintenanceStatus(timeWins, now).hint, '剩 3 天');
      // 里程剩 2/200（1%），时间剩 40/90 → 里程轴更紧急
      final kmWins = defaultMaintenanceItems('bike').first.copyWith(
            km: 198,
            lastDoneAt: DateTime(2026, 10, 13).millisecondsSinceEpoch,
          );
      expect(maintenanceStatus(kmWins, now).hint, '剩 2 km');
    });

    test('时间阈值或起点为 0 时退化为纯里程判定（旧数据兼容）', () {
      final now = DateTime(2026, 11, 22);
      final legacy = defaultMaintenanceItems('bike')
          .first
          .copyWith(km: 10, intervalDays: 0, lastDoneAt: 0);
      final st = maintenanceStatus(legacy, now);
      expect(st.overdue, isFalse);
      expect(st.dueSoon, isFalse);
      expect(st.hint, '剩 190 km');
    });

    test('临近判定覆盖时间轴：剩 20% 天数也算临近', () {
      final now = DateTime(2026, 11, 22);
      // 90 天阈值，已过 73 天 → 剩 17 天（< 18 = 20%）算临近
      final item = defaultMaintenanceItems('bike').first.copyWith(
            km: 0,
            lastDoneAt: DateTime(2026, 9, 10).millisecondsSinceEpoch,
          );
      final st = maintenanceStatus(item, now);
      expect(st.overdue, isFalse);
      expect(st.dueSoon, isTrue);
      expect(pendingMaintenanceCount([item], now: now), 1);
    });

    test('到期优先于临近排序，且进度更满者靠前', () {
      final now = DateTime(2026, 11, 22);
      final template = defaultMaintenanceItems('bike').first;
      final overdue = template.copyWith(
        km: 0,
        lastDoneAt: DateTime(2026, 8, 1).millisecondsSinceEpoch,
      );
      final soon = MaintenanceItem(
        id: 'bike|soon',
        bikeId: template.bikeId,
        name: template.name,
        tip: template.tip,
        intervalKm: template.intervalKm,
        intervalDays: template.intervalDays,
        km: 195,
        lastDoneAt: DateTime(2026, 11, 22).millisecondsSinceEpoch,
      );
      final ok = MaintenanceItem(
        id: 'bike|ok',
        bikeId: template.bikeId,
        name: template.name,
        tip: template.tip,
        intervalKm: template.intervalKm,
        intervalDays: template.intervalDays,
        km: 5,
        lastDoneAt: DateTime(2026, 11, 22).millisecondsSinceEpoch,
      );
      expect(nextMaintenanceDue([ok, soon, overdue], now: now)?.id, overdue.id);
    });

    test('标记完成后只清零当前项', () {
      final a = defaultMaintenanceItems('bike').first.copyWith(km: 180);
      final b = defaultMaintenanceItems('bike')[1].copyWith(km: 300);
      final reset = a.copyWith(km: 0);
      expect(reset.neverDone, isTrue);
      expect(reset.km, 0);
      expect(b.km, 300);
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

    test('monthlyKm 按月升序聚合，跨年与车过滤正确', () {
      final data = <RideEntry>[
        RideEntry(
            bikeId: 'a',
            km: 10,
            millis: DateTime(2026, 11, 3).millisecondsSinceEpoch),
        RideEntry(
            bikeId: 'a',
            km: 25,
            millis: DateTime(2026, 11, 18).millisecondsSinceEpoch),
        RideEntry(
            bikeId: 'b',
            km: 30,
            millis: DateTime(2026, 10, 20).millisecondsSinceEpoch),
        RideEntry(
            bikeId: 'a',
            km: 8,
            millis: DateTime(2025, 12, 5).millisecondsSinceEpoch),
      ];
      final now = DateTime(2026, 11, 22);
      final all = RideStore.monthlyKm(data, now, months: 3);
      expect(all.length, 3);
      expect(all.map((m) => m.month.month), [9, 10, 11]); // 升序，都在窗口内
      expect(all.last.km, 35); // 11 月：10+25
      expect(all[1].km, 30); // 10 月只有 b
      // 跨年：窗口拉到 12 个月时才覆盖去年 12 月
      final year = RideStore.monthlyKm(data, now, months: 12);
      expect(year.first.month.year, 2025);
      expect(year.first.month.month, 12);
      expect(year.first.km, 8);
      final onlyA = RideStore.monthlyKm(data, now, months: 3, bikeIds: {'a'});
      expect(onlyA[1].km, 0); // 10 月只有 b，过滤后归零
      expect(onlyA.last.km, 35);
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

  test('本月花费只统计本月且不做车辆过滤（调用方先 forBikes）', () {
    final now = DateTime(2026, 11, 22);
    final rows = [
      RideEntry(
          bikeId: 'a',
          km: 10,
          millis: DateTime(2026, 11, 3).millisecondsSinceEpoch,
          costYuan: 12.5),
      RideEntry(
          bikeId: 'b',
          km: 20,
          millis: DateTime(2026, 10, 20).millisecondsSinceEpoch,
          costYuan: 99),
      RideEntry(
          bikeId: 'a',
          km: 8,
          millis: DateTime(2025, 12, 5).millisecondsSinceEpoch,
          costYuan: 7),
    ];
    expect(RideStore.monthCost(rows, now), 12.5);
  });
}
