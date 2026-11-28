import 'dart:io';

import 'package:bike_garage/ride_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 日志容量上限的行为：满 5000 条时应淘汰**最旧**的一条，
/// 而不是「按插入位置截尾」——导入的旧骑行会插到 0 号位，
/// 直接截尾会误删一条既有的较新记录。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_ride_cap_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => docs.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    docs.deleteSync(recursive: true);
  });

  test('满 5000 条时新增一条更旧的：淘汰的是它自己', () async {
    final seed = List.generate(
      5000,
      (i) => RideEntry(
        id: 'r-seed-$i',
        bikeId: 'b',
        km: 1,
        millis: 1000000 + i * 1000,
      ),
    );
    await RideStore.mergeFrom(seed);
    expect((await RideStore.load()).length, 5000);

    // 导入一条 1970 年的旧记录
    await RideStore.add(
      'b',
      5,
      at: DateTime.fromMillisecondsSinceEpoch(1000),
    );

    final all = await RideStore.load();
    expect(all.length, 5000, reason: '上限不能变');
    expect(all.any((e) => e.millis == 1000), isFalse,
        reason: '最旧的应当是这条新来的，被淘汰');
    expect(all.any((e) => e.millis == 1000000), isTrue,
        reason: '原有记录不该被误删');
  });
}
