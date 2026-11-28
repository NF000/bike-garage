import 'package:bike_garage/main.dart' show parseWidgetDeepLinkId;
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/odo_goal.dart';
import 'package:bike_garage/widget_helper.dart';
import 'package:flutter_test/flutter_test.dart';

Bike _bike({
  String id = 'bike_1',
  String brand = 'VOOK',
  String model = 'ONE',
  String category = '公路车',
  String location = '小区车库',
  int odometerKm = 1246,
  String? image,
}) =>
    Bike(
      id: id,
      brand: brand,
      model: model,
      category: category,
      year: 2024,
      price: 3000,
      color: '#2d3436',
      description: '',
      specs: const {},
      location: location,
      odometerKm: odometerKm,
      image: image,
    );

void main() {
  group('桌面组件数据组装 buildWidgetData', () {
    test('写入车型 / 类别 / 位置 / 里程 / id', () {
      final data = buildWidgetData(_bike());
      expect(data['bike_name'], 'VOOK ONE');
      expect(data['bike_category'], '公路车');
      expect(data['bike_location'], '小区车库');
      expect(data['bike_odo_km'], '1246');
      expect(data['widget_bike_id'], 'bike_1');
    });

    test('进度目标与百分比都来自 odo_goal 单点公式，不是另写一份', () {
      for (final km in [0, 999, 1000, 4236, 5000]) {
        final data = buildWidgetData(_bike(odometerKm: km));
        expect(data['bike_odo_goal'], odoGoal(km).toString());
        // 目标必须严格大于当前里程，进度条不会满格后回落
        expect(int.parse(data['bike_odo_goal']!), greaterThan(km));
        // 百分比与 App hero 同源：odoProgress().percent
        expect(data['bike_odo_progress'], odoProgress(km).percent.toString());
      }
    });

    test('不含 bike_image 键——图片路径由调用方按渲染结果单独决定', () {
      // 渲染失败时保留旧图，因此图片键不进公共数据包，避免被空串覆盖
      expect(buildWidgetData(_bike()).containsKey('bike_image'), isFalse);
    });

    test('内置车打上 builtin 标记，用户上传图不打标记', () {
      final builtin = buildWidgetData(
        _bike(image: kBuiltInWidgetImage),
      );
      final cutout = buildWidgetData(
        _bike(image: 'assets/bikes/vook_one_cutout.png'),
      );
      final uploaded = buildWidgetData(_bike(image: '/docs/bike_images/a.jpg'));
      final noImage = buildWidgetData(_bike());

      expect(builtin['widget_bike_builtin'], '1');
      expect(cutout['widget_bike_builtin'], '1');
      expect(uploaded['widget_bike_builtin'], '0');
      expect(noImage['widget_bike_builtin'], '0');
    });

    test('写入下次保养名称 / 剩余 / 状态 / 刻度', () {
      final item = defaultMaintenanceItems('bike_1').first.copyWith(km: 30);
      final data = buildWidgetData(_bike(), nextService: item);
      expect(data['next_service_name'], item.name);
      expect(data['next_service_remaining'], '170');
      expect(data['next_service_state'], 'ok');
      expect(data['next_service_progress'], '15');

      final overdue = buildWidgetData(
        _bike(),
        nextService: item.copyWith(km: 999),
      );
      expect(overdue['next_service_state'], 'overdue');
      expect(overdue['next_service_remaining'], '0');

      final empty = buildWidgetData(_bike());
      expect(empty['next_service_name'], '');
    });

    test('空品牌型号时 displayName 不带多余空格', () {
      final data = buildWidgetData(_bike(brand: '', model: 'ONE'));
      expect(data['bike_name'], 'ONE');
    });
  });

  group('双 Provider 刷新契约', () {
    test('kWidgetReceivers 含标准版与紧凑版各一个，不重不漏', () {
      expect(kWidgetReceivers, hasLength(2));
      expect(kWidgetReceivers, contains('BikeWidgetReceiver'));
      expect(kWidgetReceivers, contains('BikeWidgetReceiverSmall'));
    });
  });

  group('组件深链 id 白名单校验 parseWidgetDeepLinkId', () {
    test('path 形式 bikeapp://detail/<id> 取到 id', () {
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/bike_1')),
          'bike_1');
    });

    test('host 形式 bikeapp://<id> 回退到 host', () {
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://bike_2')), 'bike_2');
    });

    test('null / 空 id 返回 null', () {
      expect(parseWidgetDeepLinkId(null), isNull);
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/')), isNull);
    });

    test('超长 id 被拒绝', () {
      final longId = 'a' * 65;
      expect(
          parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/$longId')), isNull);
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/${'a' * 64}')),
          isNotNull);
    });

    test('非法字符（空格 / 中文 / 注入串 / 分隔符）被拒绝', () {
      // 用 encodeComponent 构造，避免 Uri.parse 自行处理特殊字符
      for (final bad in ['bad id', '车1', '<script>', 'a@b', 'a.b', 'a+b']) {
        final uri = Uri.parse('bikeapp://detail/${Uri.encodeComponent(bad)}');
        expect(parseWidgetDeepLinkId(uri), isNull, reason: '`$bad` 不应通过白名单');
      }
    });

    test('多段路径只取第一段，后续段忽略', () {
      // bikeapp://detail/bike_1/extra → 第一段 bike_1 是合法 id
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/bike_1/extra')),
          'bike_1');
    });

    test('合法字符集 A-Z a-z 0-9 _ - 全部通过', () {
      const ok = 'Ab09_-xyz';
      expect(parseWidgetDeepLinkId(Uri.parse('bikeapp://detail/$ok')), ok);
    });
  });
}
