import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:bike_showcase/backup.dart';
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
        images: {'1700000000000.jpg': [1, 2, 3, 4]},
        now: now,
      ));

      expect(archive.findFile('bike_images/1700000000000.jpg'), isNotNull);
      expect(
          archive.findFile('bike_images/1700000000000.jpg')!.content, [1, 2, 3, 4]);
      final manifest = jsonDecode(readText(archive, 'manifest.json'));
      expect(manifest['images'], ['1700000000000.jpg']);
    });
  });

  group('图片路径相对化', () {
    test('本机绝对路径改写为 bike_images/ 相对名，换机可用', () {
      final bikes = [
        {
          'id': 'custom_1',
          'image': '/data/user/0/com.feige.bikegarage/files/bike_images/abc.jpg',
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
}
