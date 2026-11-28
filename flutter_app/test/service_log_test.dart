import 'dart:convert';
import 'dart:io';

import 'package:bike_garage/backup.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/service_actions.dart';
import 'package:bike_garage/service_log.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

ServiceRecord rec(
  String id,
  int millis, {
  String bikeId = 'b1',
  int odo = 100,
  double cost = 0,
  String note = '',
}) =>
    ServiceRecord(
      id: id,
      bikeId: bikeId,
      itemId: 'b1|chain',
      itemName: '链条清洁上油',
      odoKm: odo,
      costYuan: cost,
      note: note,
      millis: millis,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_service_log_');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getApplicationSupportDirectory') {
        return docs.path;
      }
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  group('保养历史模型', () {
    test('JSON 往返保留里程快照、花费、备注', () {
      final r = rec('b1|service_1000', 1000, odo: 1234, cost: 35.5, note: '换链条');
      final restored = ServiceRecord.fromJson(jsonDecode(jsonEncode(r.toJson())));
      expect(restored.id, r.id);
      expect(restored.odoKm, 1234);
      expect(restored.costYuan, 35.5);
      expect(restored.note, '换链条');
      expect(restored.itemName, '链条清洁上油');
    });

    test('缺 id 时按 bikeId + millis 重建，坏 millis 不抛异常', () {
      final r = ServiceRecord.fromJson({
        'bikeId': 'b9',
        'itemName': '外胎',
        'millis': 'not-a-number',
      });
      expect(r.id, 'b9|service_0');
      expect(r.odoKm, 0);
      expect(r.costYuan, 0);
    });

    test('统计只算指定车辆，花费累加', () {
      final list = [
        rec('a', 1, bikeId: 'b1', cost: 10),
        rec('b', 2, bikeId: 'b2', cost: 20),
        rec('c', 3, bikeId: 'b1', cost: 5.5),
      ];
      expect(ServiceLogStore.totalCost(list), 35.5);
      expect(ServiceLogStore.totalCost(list, 'b1'), 15.5);
      expect(ServiceLogStore.forBike(list, 'b2').length, 1);
    });
  });

  group('登记编排：先历史后清零', () {
    test('writeServiceRecord 用当时里程生成快照，并把保养项清零', () async {
      final bike = Bike(
        id: 'b1',
        brand: 'VOOK',
        model: 'ONE',
        category: '公路车',
        year: 2026,
        price: 0,
        color: '#000000',
        description: '',
        specs: const {},
        odometerKm: 2468,
      );
      final item = defaultMaintenanceItems(bike.id).first.copyWith(km: 180);

      final record = await writeServiceRecord(
        bike: bike,
        item: item,
        costYuan: 28,
        note: '雨天骑后上油',
        now: DateTime(2026, 11, 28),
      );

      expect(record.odoKm, 2468);
      expect(record.costYuan, 28);
      expect(record.millis, DateTime(2026, 11, 28).millisecondsSinceEpoch);
      expect(record.id, '${bike.id}|service_${record.millis}');

      // 用注入的 now 重新判定，里程归零、时间轴从当下起算
      final after = MaintenanceItem.fromJson(item.toJson()).copyWith(
        km: 0,
        lastDoneAt: record.millis,
      );
      final st = maintenanceStatus(after, DateTime(2026, 11, 28));
      expect(st.overdue, isFalse);
      expect(st.progress, lessThan(0.01));

      final persisted = await ServiceLogStore.load();
      expect(persisted.length, 1);
      expect(persisted.first.note, '雨天骑后上油');
    });
  });

  group('备份兼容', () {
    test('保养历史进白名单，解析坏记录跳过', () {
      expect(kBackupAllowedFiles, contains(kBackupServiceLogFile));
      final parsed = parseBackupServiceLog(jsonEncode([
        rec('a', 1000).toJson(),
        {'bad': true},
        rec('b', 2000).toJson(),
      ]));
      expect(parsed.length, 2);
      expect(parseBackupServiceLog(null), isEmpty);
    });

    test('planRestore 按 id 合并不覆盖，旧包没有历史也能导入', () {
      final plan = planRestore(
        localBikes: const [],
        backupBikes: const [],
        backupRides: const [],
        localRides: const [],
        localMaintenance: const {},
        backupMaintenance: const {},
        availableImages: const {},
        documentsPath: '/docs',
        localServiceRecords: [rec('a', 1000)],
        backupServiceRecords: [rec('a', 1000), rec('b', 2000)],
      );
      expect(plan.serviceRecords.length, 1);
      expect(plan.serviceRecords.first.id, 'b');
    });
  });
}
