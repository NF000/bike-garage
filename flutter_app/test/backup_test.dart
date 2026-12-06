import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:bike_garage/backup.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:bike_garage/service_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 16, 20, 30);

  Archive unpack(List<int> bytes) => ZipDecoder().decodeBytes(bytes);

  String readText(Archive archive, String name) =>
      utf8.decode(archive.findFile(name)!.content as List<int>);

  group('备份包结构', () {
    test('清单带 schemaVersion、导出时间、数据文件列表', () {
      final archive = unpack(buildBackupArchive(
        files: {
          kBackupBikesFile: '[]',
          kBackupRidesFile: '[]',
        },
        images: const {},
        now: now,
      ));

      final manifest = jsonDecode(readText(archive, 'manifest.json'));
      expect(manifest['schemaVersion'], kBackupSchemaVersion);
      expect(manifest['exportedAt'], now.toIso8601String());
      expect(manifest['dataFiles'], [kBackupBikesFile, kBackupRidesFile]);
      expect(manifest['images'], isEmpty);
      expect(archive.findFile(kBackupBikesFile), isNotNull);
      expect(archive.findFile(kBackupRidesFile), isNotNull);
    });

    test('绝不打包联网查询配置（含 API Key）', () {
      final archive = unpack(buildBackupArchive(
        files: {
          kBackupBikesFile: '[]',
          'lookup_config.json':
              '{"apiKey":"sk-SHOULD-NOT-BE-IN-BACKUP","baseUrl":"https://x"}',
        },
        images: const {},
        now: now,
      ));

      // 逐条目检查，任何文件名都不该出现 lookup_config
      for (final file in archive.files) {
        expect(file.name, isNot(contains('lookup_config')));
        if (file.name.endsWith('.json')) {
          expect(utf8.decode(file.content as List<int>),
              isNot(contains('sk-SHOULD-NOT-BE-IN-BACKUP')));
        }
      }
    });

    test('用户图片放进 bike_images/ 且列进清单', () {
      final archive = unpack(buildBackupArchive(
        files: {kBackupBikesFile: '[]'},
        images: {
          '1700000000000.jpg': [1, 2, 3, 4]
        },
        now: now,
      ));

      expect(archive.findFile('bike_images/1700000000000.jpg'), isNotNull);
      expect(archive.findFile('bike_images/1700000000000.jpg')!.content,
          [1, 2, 3, 4]);
      final manifest = jsonDecode(readText(archive, 'manifest.json'));
      expect(manifest['images'], ['1700000000000.jpg']);
    });
  });

  group('图片路径相对化', () {
    test('本机绝对路径改写为 bike_images/ 相对名，换机可用', () {
      final bikes = [
        {
          'id': 'custom_1',
          'image':
              '/data/user/0/com.feige.bikegarage/files/bike_images/abc.jpg',
        },
      ];
      final archive = unpack(buildBackupArchive(
        files: {kBackupBikesFile: jsonEncode(bikes)},
        images: const {},
        now: now,
      ));

      final restored = jsonDecode(readText(archive, kBackupBikesFile));
      expect(restored[0]['image'], 'bike_images/abc.jpg');
    });

    test('内置 assets/ 图片保持原样，Windows 反斜杠路径也能处理', () {
      final bikes = [
        {'id': 'a', 'image': 'assets/bikes/vook_one_widget.png'},
        {'id': 'b', 'image': r'C:\photos\bike_images\xyz.png'},
      ];
      final archive = unpack(buildBackupArchive(
        files: {kBackupBikesFile: jsonEncode(bikes)},
        images: const {},
        now: now,
      ));

      final restored = jsonDecode(readText(archive, kBackupBikesFile));
      expect(restored[0]['image'], 'assets/bikes/vook_one_widget.png');
      expect(restored[1]['image'], 'bike_images/xyz.png');
    });

    test('损坏的 JSON 原样保留，不让一张坏图毁掉整份备份', () {
      const broken = '{not valid json';
      final archive = unpack(buildBackupArchive(
        files: {kBackupBikesFile: broken},
        images: const {},
        now: now,
      ));
      expect(readText(archive, kBackupBikesFile), broken);
    });
  });

  group('导入解析', () {
    List<int> makeZip({
      int version = kBackupSchemaVersion,
      bool withManifest = true,
      Map<String, String>? files,
      Map<String, List<int>>? images,
    }) {
      final archive = Archive();
      if (withManifest) {
        final manifest = jsonEncode({
          'schemaVersion': version,
          'dataFiles': (files ?? {}).keys.toList(),
          'images': (images ?? {}).keys.toList(),
        });
        final manifestBytes = utf8.encode(manifest);
        archive.addFile(
            ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      }
      for (final entry in (files ?? {}).entries) {
        final bytes = utf8.encode(entry.value);
        archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
      }
      for (final entry in (images ?? {}).entries) {
        archive.addFile(ArchiveFile(
            'bike_images/${entry.key}', entry.value.length, entry.value));
      }
      return ZipEncoder().encode(archive);
    }

    test('正常包解析出版本、数据文件与图片', () {
      final contents = parseBackupArchive(makeZip(
        files: {kBackupBikesFile: '[]', kBackupRidesFile: '[]'},
        images: {
          'a.jpg': [1, 2]
        },
      ));
      expect(contents.schemaVersion, kBackupSchemaVersion);
      expect(contents.files.containsKey(kBackupBikesFile), isTrue);
      expect(contents.images['a.jpg'], [1, 2]);
    });

    test('篡改包里塞进密钥文件也读不出来', () {
      final contents = parseBackupArchive(makeZip(
        files: {
          kBackupBikesFile: '[]',
          'lookup_config.json': '{"apiKey":"sk-LEAK"}',
        },
      ));
      expect(contents.files.containsKey('lookup_config.json'), isFalse);
      expect(contents.files.values.join(), isNot(contains('sk-LEAK')));
    });

    test('缺 manifest / 版本过高 → 拒绝导入', () {
      expect(
        () => parseBackupArchive(makeZip(withManifest: false)),
        throwsA(isA<BackupFormatException>()),
      );
      expect(
        () => parseBackupArchive(makeZip(version: kBackupSchemaVersion + 1)),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('合并不覆盖', () {
    Bike bike(String id, {String? image, int odo = 0}) => Bike(
          id: id,
          brand: 'B',
          model: 'M',
          category: '公路车',
          year: 2024,
          price: 0,
          color: '#000000',
          description: '',
          specs: const {},
          image: image,
          odometerKm: odo,
        );

    test('同 id 保留本地版本（里程不回退），只补本地没有的车', () {
      final plan = planRestore(
        localBikes: [bike('a', odo: 500)],
        backupBikes: [bike('a', odo: 100), bike('b', odo: 200)],
        backupRides: const [],
        localRides: const [],
        localMaintenance: const {},
        backupMaintenance: const {},
        availableImages: const {},
        documentsPath: '/docs',
      );
      expect(plan.bikesAdded, 1);
      expect(plan.bikes.length, 2);
      expect(plan.bikes.firstWhere((b) => b.id == 'a').odometerKm, 500);
      expect(plan.bikes.any((b) => b.id == 'b'), isTrue);
    });

    test('备份车图片相对路径还原为本机绝对路径', () {
      final plan = planRestore(
        localBikes: const [],
        backupBikes: [bike('a', image: 'bike_images/x.jpg')],
        backupRides: const [],
        localRides: const [],
        localMaintenance: const {},
        backupMaintenance: const {},
        availableImages: {'x.jpg'},
        documentsPath: '/docs',
      );
      expect(plan.bikes.first.image, '/docs/bike_images/x.jpg');
      expect(plan.imagesRestored, 1);
    });

    test('备份引用的图片不在包里 → 置空走占位图，不留悬空路径', () {
      final plan = planRestore(
        localBikes: const [],
        backupBikes: [bike('a', image: 'bike_images/missing.jpg')],
        backupRides: const [],
        localRides: const [],
        localMaintenance: const {},
        backupMaintenance: const {},
        availableImages: const {},
        documentsPath: '/docs',
      );
      expect(plan.bikes.first.image, isNull);
      expect(plan.imagesRestored, 0);
    });

    test('骑行按三元组去重，保养按 key 去重且本地优先', () {
      final plan = planRestore(
        localBikes: const [],
        backupBikes: const [],
        backupRides: [
          const RideEntry(bikeId: 'a', km: 10, millis: 1000),
          const RideEntry(bikeId: 'a', km: 10, millis: 1000), // 重复
          const RideEntry(bikeId: 'a', km: 20, millis: 2000),
        ],
        localRides: const [RideEntry(bikeId: 'a', km: 10, millis: 1000)],
        localMaintenance: const {'a|chain': 300},
        backupMaintenance: const {'a|chain': 100, 'a|tire': 500},
        availableImages: const {},
        documentsPath: '/docs',
      );
      expect(plan.ridesAdded, 1);
      expect(plan.maintenanceAdded, 1);
      expect(plan.maintenance, {'a|tire': 500});
    });

    test('JSON 解析：坏记录跳过，合法记录保留', () {
      final bikes = parseBackupBikes(jsonEncode([
        {'id': 'ok', 'brand': 'B', 'model': 'M'},
        {'no_id': true},
      ]));
      expect(bikes.length, 1);
      expect(bikes.first.id, 'ok');
      expect(parseBackupBikes('{bad json'), isEmpty);
    });
  });

  group('人类可读明细', () {
    test('CSV 含车辆 / 骑行 / 保养项三类行与到期状态', () {
      final csv = buildGarageReportCsv(
        bikes: const [
          Bike(
            id: 'a',
            brand: 'Trek',
            model: 'Emonda',
            category: '公路车',
            year: 2024,
            price: 100,
            color: '#000000',
            description: '',
            specs: {},
          )
        ],
        rides: [
          RideEntry(
            bikeId: 'a',
            km: 30,
            costYuan: 12.5,
            millis: DateTime(2026, 11, 3).millisecondsSinceEpoch,
          )
        ],
        items: [defaultMaintenanceItems('a').first.copyWith(km: 210)],
        now: now,
      );
      expect(csv, contains('"车辆"'));
      expect(csv, contains('"骑行"'));
      expect(csv, contains('"保养项"'));
      expect(csv, contains('已到期'));
      expect(csv, contains('12.50'));
    });

    test('CSV 含保养历史行的里程快照与花费', () {
      final csv = buildGarageReportCsv(
        bikes: const [],
        rides: const [],
        items: const [],
        services: [
          ServiceRecord(
            id: 'a|service_1',
            bikeId: 'a',
            itemId: 'a|chain',
            itemName: '链条上油',
            odoKm: 888,
            costYuan: 25,
            note: '雨后保养',
            millis: DateTime(2026, 11, 28).millisecondsSinceEpoch,
          ),
        ],
        now: now,
      );
      expect(csv, contains('"保养历史"'));
      expect(csv, contains('888 km'));
      expect(csv, contains('25.00'));
      expect(csv, contains('雨后保养'));
    });

    test('新版保养项 JSON 解析与旧包兼容', () {
      final item = defaultMaintenanceItems('a').first.copyWith(km: 42);
      final raw = jsonEncode([item.toJson()]);
      final parsed = parseBackupMaintenanceItems(raw);
      expect(parsed, hasLength(1));
      expect(parsed.first.km, 42);
      expect(parseBackupMaintenanceItems(null), isEmpty);
    });
  });
}
