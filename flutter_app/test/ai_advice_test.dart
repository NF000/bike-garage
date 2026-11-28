import 'package:flutter_test/flutter_test.dart';

import 'package:bike_garage/ai_advice.dart';
import 'package:bike_garage/lookup_config.dart';

void main() {
  RideSummary summary({
    int total = 0,
    int month = 0,
    int rides = 0,
    List<({String name, int km})>? perBike,
  }) =>
      RideSummary(
        totalKm: total,
        monthKm: month,
        rideCount: rides,
        perBike: perBike ?? const [],
      );

  group('localRideAdvice 本地兜底', () {
    test('无骑行记录时给出启动建议', () {
      final text = localRideAdvice(summary());
      expect(text, contains('还没有骑行记录'));
    });

    test('本月无骑行时给出恢复节奏建议', () {
      final text = localRideAdvice(summary(total: 500, rides: 3));
      expect(text, contains('这个月还没开张'));
    });

    test('高强度时提示恢复', () {
      final text = localRideAdvice(summary(month: 400, rides: 5));
      expect(text, contains('恢复'));
      expect(text, contains('80')); // 平均 80km
    });

    test('过千公里时提示保养', () {
      final text = localRideAdvice(summary(total: 1200, month: 100, rides: 4));
      expect(text, contains('保养'));
    });

    test('平稳节奏给正向反馈', () {
      final text = localRideAdvice(summary(total: 300, month: 120, rides: 6));
      expect(text, contains('保持当前节奏'));
    });
  });

  group('RideSummary.toPromptText', () {
    test('只含聚合数字、超长车名截断、上限裁剪', () {
      final s = summary(
        total: 9999999,
        month: 200,
        rides: 3,
        perBike: [
          (name: '一辆名字非常非常长的自行车型号而且还要再长一点超过二十四个字', km: 100),
        ],
      );
      final text = s.toPromptText();
      expect(text, contains('…')); // 车名被截断
      expect(text, contains('1000000km')); // 总量被裁剪到上限
      expect(text, isNot(contains('9999999')));
    });
  });

  test('未配置服务时 fetch 返回 null（优雅降级，不抛异常）', () async {
    final result = await RideAdviceService.fetch(
      config: const LookupConfig(),
      summary: summary(total: 100),
    );
    expect(result, isNull);
  });

  test('非 https 端点被拒绝', () async {
    final config = LookupConfig(
      baseUrl: 'http://api.example.com/v1',
      apiKey: 'k',
      model: 'm',
    );
    expect(
      () => RideAdviceService.fetch(config: config, summary: summary()),
      throwsA(isA<RideAdviceException>()),
    );
  });
}
