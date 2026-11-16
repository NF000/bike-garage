import 'dart:convert';
import 'dart:io';

import 'package:bike_garage/backup.dart';
import 'package:bike_garage/backup_io.dart';
import 'package:bike_garage/bike_store.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 真·文件 IO 往返测试：不 mock store，只在临时目录里写真实 JSON、真实图片，
/// 走完 createBackupZip → 清空 → importBackupZip 的完整链路。
/// 补上此前「高危 IO 路径零测试」的缺口。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_backup_io_');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getApplicationSupportDirectory') {
        return docs.path;
      }
      return null;
    });
    BikeStore.invalidateCache();
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    BikeStore.invalidateCache();
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  Bike bike(String id, {String? image, int odo = 0}) => Bike(
        id: id,
        brand: 'B',
        model: id,
        category: '公路车',
        year: 2024,
        price: 1000,
        color: '#000000',
        description: '',
        specs: const {},
        image: image,
        odometerKm: odo,
      );

  Future<void> writeGarage({
    required List<Bike> bikes,
    List<Map<String, dynamic>> rides = const [],
    Map<String, int> maintenance = const {},
    Map<String, List<int>> images = const {},
  }) async {
    await File('${docs.path}/$kBackupBikesFile')
        .writeAsString(jsonEncode(bikes.map((b) => b.toJson()).toList()));
    await File('${docs.path}/$kBackupRidesFile')
        .writeAsString(jsonEncode(rides));
    await File('${docs.path}/$kBackupMaintenanceFile')
        .writeAsString(jsonEncode(maintenance));
    if (images.isNotEmpty) {
      final dir = Directory('${docs.path}/$kBackupImagesDir');
      if (!await dir.exists()) await dir.create(recursive: true);
      for (final entry in images.entries) {
        await File('${dir.path}/${entry.key}').writeAsBytes(entry.value);
      }
    }
  }

  test('导出 → 清空 → 导入：车辆 / 里程 / 骑行 / 保养 / 图片完整恢复', () async {
    final imgPath = '${docs.path}/$kBackupImagesDir/photo.jpg';
    await writeGarage(
      bikes: [bike('b1', image: imgPath, odo: 1200)],
      rides: [
        {'bikeId': 'b1', 'km': 1200, 'millis': 1700000000000},
      ],
      maintenance: {'b1|chain': 1000},
      images: {
        'photo.jpg': [1, 2, 3, 4]
      },
    );

    // 导出：真的写 zip 到磁盘
    final result = await createBackupZip();
    expect(await result.zipFile.exists(), isTrue);
    expect(result.entries, contains('$kBackupImagesDir/photo.jpg'));

    // 模拟换机：清空所有数据与图片
    await writeGarage(bikes: const []);
    await File(imgPath).delete();
    BikeStore.invalidateCache();

    // 导入：真的读 zip、真的写回文件
    final summary = await importBackupZip(result.zipFile.path);

    expect(summary.bikesAdded, 1);
    expect(summary.ridesAdded, 1);
    expect(summary.maintenanceAdded, 1);
    expect(summary.imagesRestored, 1);

    final restored = await BikeStore.load();
    expect(restored.length, 1);
    expect(restored.first.odometerKm, 1200);
    expect(restored.first.image, imgPath);
    expect(await File(imgPath).readAsBytes(), [1, 2, 3, 4]);
    expect((await RideStore.load()).first.km, 1200);
    expect(await File('${docs.path}/$kBackupMaintenanceFile').readAsString(),
        contains('1000'));
  });

  test('合并不覆盖：本地较新里程保留，只补进备份里没有的车', () async {
    await writeGarage(
      bikes: [bike('b1', odo: 5000)],
      rides: const [],
      images: const {},
    );
    final foreign = bike('b2', odo: 300);
    final zipBytes = buildBackupArchive(
      files: {
        kBackupBikesFile: jsonEncode(
            [bike('b1', odo: 100), foreign].map((b) => b.toJson()).toList()),
      },
      images: const {},
      now: DateTime(2026, 11, 16),
    );
    final zip = await File('${docs.path}/foreign.zip').writeAsBytes(zipBytes);

    BikeStore.invalidateCache();
    final summary = await importBackupZip(zip.path);

    expect(summary.bikesAdded, 1);
    final restored = await BikeStore.load();
    expect(restored.length, 2);
    expect(restored.firstWhere((b) => b.id == 'b1').odometerKm, 5000);
    expect(restored.any((b) => b.id == 'b2'), isTrue);
  });

  test('孤儿图不进备份包：删除车辆后残留的图片被剔除', () async {
    await writeGarage(
      bikes: [bike('b1', image: '${docs.path}/$kBackupImagesDir/keep.jpg')],
      images: {
        'keep.jpg': [1],
        'orphan.jpg': [2],
      },
    );

    final result = await createBackupZip();
    expect(result.entries, contains('$kBackupImagesDir/keep.jpg'));
    expect(result.entries, isNot(contains('$kBackupImagesDir/orphan.jpg')));
  });

  test('超大备份包在解包前就被拒绝', () {
    final huge = Uint8List(kMaxBackupFileBytes + 1);
    expect(
      () => parseBackupArchive(huge),
      throwsA(isA<BackupFormatException>()),
    );
  });

  test('篡改包塞进密钥：导入端解析结果里仍无密钥', () async {
    final zipBytes = buildBackupArchive(
      files: {
        kBackupBikesFile: '[]',
        'lookup_config.json': '{"apiKey":"sk-LEAK"}',
      },
      images: const {},
      now: DateTime(2026, 11, 16),
    );
    final contents = parseBackupArchive(zipBytes);
    expect(contents.files.containsKey('lookup_config.json'), isFalse);
    expect(contents.files.values.join(), isNot(contains('sk-LEAK')));
  });
}
