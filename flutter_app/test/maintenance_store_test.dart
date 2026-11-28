import 'dart:io';

import 'package:bike_garage/maintenance.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 保养项按车隔离的回归。
///
/// 旧实现 `ensureForBike` 只要「这辆车已有项目」就返回**全量列表**，导致详情页
/// 把别的车的保养项也渲染出来（多车用户每辆车都看到全部项目）；
/// 而 `addKmForBike` 直接把 ensure 的返回值落盘，一旦 ensure 收窄就会写丢别车数据。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_maint_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => docs.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    docs.deleteSync(recursive: true);
  });

  test('ensureForBike 只返回本车的项目', () async {
    final a = await MaintenanceItemStore.ensureForBike('bike_a', bikeOdoKm: 100);
    expect(a, isNotEmpty);
    expect(a.every((it) => it.bikeId == 'bike_a'), isTrue);

    final b = await MaintenanceItemStore.ensureForBike('bike_b', bikeOdoKm: 200);
    expect(b.every((it) => it.bikeId == 'bike_b'), isTrue);

    // 两辆车都有项目后再补 A：仍必须只返回 A 的（旧实现在这里返回全量）
    final aSecond = await MaintenanceItemStore.ensureForBike('bike_a');
    expect(aSecond.every((it) => it.bikeId == 'bike_a'), isTrue,
        reason: 'ensureForBike 的返回值必须是本车的项目，不能夹带别车');

    // 再取 A：不能夹带 B 的项目
    final aAgain = await MaintenanceItemStore.loadForBike('bike_a');
    expect(aAgain.every((it) => it.bikeId == 'bike_a'), isTrue);
    expect(aAgain.length, a.length);
  });

  test('addKmForBike 不会写丢别的车的项目', () async {
    await MaintenanceItemStore.ensureForBike('bike_a');
    await MaintenanceItemStore.ensureForBike('bike_b');
    final beforeB = await MaintenanceItemStore.loadForBike('bike_b');
    expect(beforeB, isNotEmpty);

    await MaintenanceItemStore.addKmForBike('bike_a', 30, bikeOdoKm: 130);

    final all = await MaintenanceItemStore.load();
    expect(all.where((it) => it.bikeId == 'bike_b').length, beforeB.length,
        reason: '摊里程只该动 bike_a，bike_b 的记录必须原样保留');
    final a = await MaintenanceItemStore.loadForBike('bike_a');
    expect(a.any((it) => it.km > 0), isTrue, reason: 'A 的里程应该被摊上');
  });
}
