import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/notification_content.dart';
import 'package:flutter_test/flutter_test.dart';

Bike _bike(String id, String model) => Bike(
      id: id,
      brand: 'Test',
      model: model,
      category: '公路车',
      year: 2026,
      price: 100,
      color: '#000000',
      description: '',
      specs: const {},
    );

void main() {
  final now = DateTime(2026, 11, 22);

  test('稳定哈希跨调用一致，不同车 id 不同', () {
    expect(stableHash('maintenance|a'), stableHash('maintenance|a'));
    expect(stableHash('maintenance|a') != stableHash('maintenance|b'), isTrue);
  });

  test('没有到期项时不产生通知', () {
    final items = defaultMaintenanceItems('a')
        .first
        .copyWith(km: 0, lastDoneAt: now.millisecondsSinceEpoch);
    expect(
      buildMaintenanceNotices([_bike('a', 'A')], [items], now: now),
      isEmpty,
    );
  });

  test('已退役的部件即使到期也不提醒', () {
    final retired = defaultMaintenanceItems('a').first.copyWith(
          km: 500,
          lastDoneAt: DateTime(2025, 1, 1).millisecondsSinceEpoch,
          retiredAt: now.millisecondsSinceEpoch,
        );
    expect(
      buildMaintenanceNotices([_bike('a', 'A')], [retired], now: now),
      isEmpty,
      reason: '退役件不在车上，与首页/组件口径一致，不该再推通知',
    );
  });

  test('每辆车聚合成一条通知，标题含到期数', () {
    final chain = defaultMaintenanceItems('a').first.copyWith(
          km: 210,
          lastDoneAt: now.millisecondsSinceEpoch,
        );
    final tire = defaultMaintenanceItems('a')[1].copyWith(
      km: 0,
      lastDoneAt: DateTime(2026, 10, 1).millisecondsSinceEpoch,
    );
    final notices = buildMaintenanceNotices(
      [_bike('a', 'A')],
      [chain, tire],
      now: now,
    );
    expect(notices, hasLength(1));
    expect(notices.first.title, contains('2 项保养到期'));
    expect(notices.first.body, contains(chain.name));
    expect(notices.first.body, contains(tire.name));
  });

  test('临近（未到期）用「临近」标题', () {
    final soon = defaultMaintenanceItems('a').first.copyWith(
          km: 195,
          lastDoneAt: now.millisecondsSinceEpoch,
        );
    final notices =
        buildMaintenanceNotices([_bike('a', 'A')], [soon], now: now);
    expect(notices.first.title, contains('1 项保养临近'));
  });

  test('同日相同指纹被过滤，状态变化后重新提醒', () {
    final overdue = defaultMaintenanceItems('a').first.copyWith(
          km: 210,
          lastDoneAt: now.millisecondsSinceEpoch,
        );
    final notices = buildMaintenanceNotices(
      [_bike('a', 'A')],
      [overdue],
      now: now,
    );
    final sent = {notices.first.fingerprint};
    expect(filterNotices(notices, sent), isEmpty);

    final dayChanged = buildMaintenanceNotices(
      [_bike('a', 'A')],
      [overdue],
      now: now.add(const Duration(days: 1)),
    );
    expect(dayChanged.first.fingerprint == notices.first.fingerprint, isFalse);
    expect(filterNotices(dayChanged, sent), hasLength(1));
  });

  test('通知 id 只由车 id 决定，与到期项数量无关', () {
    final a1 = defaultMaintenanceItems('a').first.copyWith(km: 210);
    final a2 = defaultMaintenanceItems('a')[1].copyWith(km: 510);
    final one = buildMaintenanceNotices([_bike('a', 'A')], [a1], now: now);
    final two = buildMaintenanceNotices([_bike('a', 'A')], [a1, a2], now: now);
    expect(two.first.id, one.first.id);
  });
}
