import 'dart:typed_data';

import 'package:bike_garage/ride_import.dart';
import 'package:flutter_test/flutter_test.dart';

/// GPX / TCX / FIT 解析契约。
/// 这些格式是「里程自动进来」的唯一入口，解析错了会直接把车公里数做错，
/// 所以每种格式都要有正例 + 反例。
void main() {
  group('GPX', () {
    String gpx(List<(double lat, double lon, String? time)> points) {
      final body = points
          .map((p) => '<trkpt lat="${p.$1}" lon="${p.$2}">'
              '${p.$3 == null ? '' : '<time>${p.$3}</time>'}'
              '</trkpt>')
          .join();
      return '<?xml version="1.0" encoding="UTF-8"?>'
          '<gpx version="1.1" creator="test">'
          '<trk><type>cycling</type><trkseg>$body</trkseg></trk></gpx>';
    }

    test('按轨迹点累加距离（赤道 1° 约 111.19 km）', () {
      final ride = parseRideFile(
        fileName: 'ride.gpx',
        bytes: Uint8List.fromList(gpx([
          (0.0, 0.0, '2026-11-20T08:15:00Z'),
          (1.0, 0.0, null),
        ]).codeUnits),
      );
      expect(ride.format, 'gpx');
      expect(ride.km, closeTo(111.19, 0.5));
      expect(ride.sport, 'cycling');
      expect(ride.startedAt, isNotNull);
      // 文件里是 UTC，落库前应转成本地时间
      expect(ride.startedAt!.isUtc, isFalse);
    });

    test('跨 trkseg 不连线：两段相隔很远也不该多算距离', () {
      const xml = '<?xml version="1.0"?><gpx><trk>'
          '<trkseg><trkpt lat="0" lon="0"/><trkpt lat="0" lon="0.001"/></trkseg>'
          '<trkseg><trkpt lat="40" lon="116"/><trkpt lat="40" lon="116.001"/></trkseg>'
          '</trk></gpx>';
      final ride = parseRideFile(
        fileName: 'segments.gpx',
        bytes: Uint8List.fromList(xml.codeUnits),
      );
      // 每段约 0.111 km，合计约 0.22 km；若把两段首尾相连会多出几千公里
      expect(ride.km, closeTo(0.22, 0.05));
    });

    test('没有轨迹点时报错而不是返回 0', () {
      expect(
        () => parseRideFile(
          fileName: 'empty.gpx',
          bytes: Uint8List.fromList('<gpx><trk/></gpx>'.codeUnits),
        ),
        throwsA(isA<RideImportException>().having(
            (e) => e.message, 'message', contains('轨迹点'))),
      );
    });
  });

  group('TCX', () {
    test('用 DistanceMeters 求和，Id 作为开始时间', () {
      const xml = '<?xml version="1.0"?>'
          '<TrainingCenterDatabase><Activities>'
          '<Activity Sport="Biking">'
          '<Id>2026-11-20T08:15:00Z</Id>'
          '<Lap><TotalTimeSeconds>1800</TotalTimeSeconds>'
          '<DistanceMeters>5000</DistanceMeters></Lap>'
          '<Lap><DistanceMeters>2500</DistanceMeters></Lap>'
          '</Activity></Activities></TrainingCenterDatabase>';
      final ride = parseRideFile(
        fileName: 'ride.tcx',
        bytes: Uint8List.fromList(xml.codeUnits),
      );
      expect(ride.format, 'tcx');
      expect(ride.km, 7.5);
      expect(ride.roundedKm, 8);
      expect(ride.sport, 'Biking');
      expect(ride.startedAt, isNotNull);
    });

    test('没有 DistanceMeters 时提示无法得到距离', () {
      expect(
        () => parseRideFile(
          fileName: 'x.tcx',
          bytes: Uint8List.fromList(
              '<TrainingCenterDatabase><Activities/></TrainingCenterDatabase>'
                  .codeUnits),
        ),
        throwsA(isA<RideImportException>()),
      );
    });
  });

  group('FIT', () {
    /// 构造一个最小 FIT：12 字节头 + record 定义 + record 数据。
    Uint8List fit({required int distanceRaw, int? timestamp}) {
      final data = <int>[
        0x40, 0x00, // 定义消息头 + reserved
        0x00, // 小端
        20, 0x00, // global message number = 20 (record)
        0x02, // 字段数 = 2
        0x00, 0x04, 0x86, // field 0 timestamp, uint32
        0x05, 0x04, 0x86, // field 5 distance, uint32 (scale 100)
        0x00, // 数据消息头（local type 0）
        ..._le32(timestamp ?? 0),
        ..._le32(distanceRaw),
      ];
      final header = <int>[
        12, 0x10, 0x21, 0x0E, ..._le32(data.length),
        ...'.FIT'.codeUnits,
      ];
      return Uint8List.fromList([...header, ...data]);
    }

    test('读 record 里的距离（raw / 100 = 米）', () {
      final ride = parseRideFile(
        fileName: 'ride.fit',
        bytes: fit(distanceRaw: 1200000),
      );
      expect(ride.format, 'fit');
      expect(ride.km, 12.0);
      expect(ride.roundedKm, 12);
    });

    test('时间戳按 FIT 纪元换算', () {
      // 2026-11-20T08:15:00Z 的 FIT 秒数
      final unix = DateTime.utc(2026, 11, 20, 8, 15).millisecondsSinceEpoch ~/
          1000;
      final ride = parseRideFile(
        fileName: 'ride.fit',
        bytes: fit(distanceRaw: 500000, timestamp: unix - 631065600),
      );
      expect(ride.startedAt, isNotNull);
      expect(ride.startedAt!.toUtc().year, 2026);
      expect(ride.startedAt!.toUtc().month, 11);
      expect(ride.startedAt!.toUtc().day, 20);
    });

    test('伪装成 FIT 的垃圾字节被拒绝', () {
      expect(
        () => parseRideFile(
          fileName: 'bad.fit',
          bytes: Uint8List.fromList(List.filled(32, 0x41)),
        ),
        throwsA(isA<RideImportException>()),
      );
    });
  });

  group('通用', () {
    test('不支持的类型给出明确提示', () {
      expect(
        () => parseRideFile(
          fileName: 'ride.json',
          bytes: Uint8List.fromList('{"hello":1}'.codeUnits),
        ),
        throwsA(isA<RideImportException>().having(
            (e) => e.message, 'message', contains('GPX'))),
      );
    });

    test('改名的 TCX 也能按内容识别', () {
      const xml = '<?xml version="1.0"?>'
          '<TrainingCenterDatabase><Activities><Activity Sport="Biking">'
          '<Id>2026-11-20T08:15:00Z</Id>'
          '<Lap><DistanceMeters>3000</DistanceMeters></Lap>'
          '</Activity></Activities></TrainingCenterDatabase>';
      final ride = parseRideFile(
        fileName: 'weird.bin',
        bytes: Uint8List.fromList(xml.codeUnits),
      );
      expect(ride.format, 'tcx');
      expect(ride.km, 3.0);
    });

    test('空文件与超长距离被拒绝', () {
      expect(
        () => parseRideFile(fileName: 'a.gpx', bytes: Uint8List(0)),
        throwsA(isA<RideImportException>()),
      );
      const huge = '<?xml version="1.0"?><gpx><trk><trkseg>'
          '<trkpt lat="0" lon="0"/><trkpt lat="80" lon="0"/>'
          '</trkseg></trk></gpx>';
      expect(
        () => parseRideFile(
            fileName: 'huge.gpx', bytes: Uint8List.fromList(huge.codeUnits)),
        throwsA(isA<RideImportException>().having(
            (e) => e.message, 'message', contains('超出'))),
      );
    });

    test('内容指纹：同字节同值，改一个字节就不同', () {
      final a = Uint8List.fromList([1, 2, 3, 4]);
      final b = Uint8List.fromList([1, 2, 3, 4]);
      final c = Uint8List.fromList([1, 2, 3, 5]);
      expect(rideFileFingerprint(a), rideFileFingerprint(b));
      expect(rideFileFingerprint(a), isNot(rideFileFingerprint(c)));
    });
  });
}

List<int> _le32(int value) => [
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ];
