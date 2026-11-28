/// 骑行文件导入（GPX / TCX / FIT）——纯解析层。
///
/// 目标：不申请定位权限、不联网，也能把码表 / Strava / 行者导出的轨迹文件
/// 变成 App 里的一条骑行记录，让「保养里程」不再靠手输。
///
/// 设计取舍：
/// - 不引入码表 SDK、不做账号授权；只读本地文件字节，解析完就丢；
/// - 三个格式各写一个小解析器：GPX / TCX 是 XML（用 xml 包按 local name 找节点，
///   避免命名空间前缀差异），FIT 是二进制协议，这里只实现到"够用"的程度
///   （记录/会话消息里的距离与开始时间），不追求完整 FIT 规范；
/// - 所有判定都返回中文错误信息，UI 直接展示，不把异常细节抛给用户。
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:xml/xml.dart';

/// 导入失败（格式不支持 / 解析不出来 / 距离异常）。
class RideImportException implements Exception {
  final String message;
  const RideImportException(this.message);

  @override
  String toString() => message;
}

/// 解析结果。km 保留两位小数，落库时再取整（App 的里程是整数公里）。
class ImportedRide {
  /// 原始文件名，用于提示与去重指纹的说明。
  final String fileName;

  /// 'gpx' / 'tcx' / 'fit'
  final String format;

  /// 距离（公里，保留原始精度）。
  final double km;

  /// 文件里的开始时间（已转本地时区）；没有就为 null，落库时用当前时间。
  final DateTime? startedAt;

  /// 原始运动类型（'cycling' / 'Biking' 等），仅用于展示。
  final String? sport;

  /// 文件内容指纹：同一条骑行重复导入时用来去重。
  final String fingerprint;

  const ImportedRide({
    required this.fileName,
    required this.format,
    required this.km,
    required this.fingerprint,
    this.startedAt,
    this.sport,
  });

  int get roundedKm => km.round();

  /// 落库时写进 RideEntry.source 的值：格式 + 内容指纹，用于展示与去重。
  String get sourceKey => '$format:$fingerprint';

  String get formatLabel => format.toUpperCase();

  String get sourceLabel => '$formatLabel 导入';
}

/// 文件内容指纹（FNV-1a 32 位双向哈希拼成 16 位十六进制）。
/// 只为去重，不做安全用途；同一份文件在任何设备上都得到同一个值。
String rideFileFingerprint(Uint8List bytes) {
  var a = 0x811c9dc5;
  var b = 0x01000193;
  for (final byte in bytes) {
    a = ((a ^ byte) * 0x01000193) & 0xFFFFFFFF;
    b = ((b + byte) * 0x85ebca6b) & 0xFFFFFFFF;
  }
  return '${a.toRadixString(16).padLeft(8, '0')}'
      '${b.toRadixString(16).padLeft(8, '0')}';
}

/// 单次导入允许的最大文件（GPX 一般几十 KB ~ 几 MB）。
const int kMaxRideFileBytes = 32 * 1024 * 1024;

/// 单条骑行距离上限，超过基本可以判定解析错了（不是骑行文件 / 单位不对）。
const double kMaxSingleRideKm = 1000;

/// 解析骑行文件。
///
/// 格式判定先用扩展名，再按内容嗅探一次——用户把 TCX 改名成 .gpx 也能导入。
ImportedRide parseRideFile({
  required String fileName,
  required Uint8List bytes,
}) {
  if (bytes.isEmpty) {
    throw const RideImportException('文件是空的');
  }
  if (bytes.length > kMaxRideFileBytes) {
    throw const RideImportException('文件超过 32 MB，暂不支持导入');
  }
  final format = _detectFormat(fileName, bytes);
  final fingerprint = rideFileFingerprint(bytes);
  switch (format) {
    case 'gpx':
      return _parseGpx(fileName, bytes, fingerprint);
    case 'tcx':
      return _parseTcx(fileName, bytes, fingerprint);
    case 'fit':
      return _parseFit(fileName, bytes, fingerprint);
    default:
      throw const RideImportException(
          '只支持 GPX / TCX / FIT 文件（从码表或骑行 App 导出）');
  }
}

String _detectFormat(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  final byName = lower.endsWith('.gpx')
      ? 'gpx'
      : lower.endsWith('.tcx')
          ? 'tcx'
          : lower.endsWith('.fit')
              ? 'fit'
              : '';
  if (byName.isNotEmpty) {
    // 扩展名可信时也要防「改名的空壳文件」：交给对应解析器报错即可
    return byName;
  }
  // 扩展名不认识：按内容嗅探
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(8, 12)) == '.FIT') {
    return 'fit';
  }
  final head = _textOf(bytes, 2048);
  if (head.contains('<TrainingCenterDatabase')) return 'tcx';
  if (head.contains('<gpx')) return 'gpx';
  return '';
}

String _textOf(Uint8List bytes, int maxBytes) {
  final end = bytes.length < maxBytes ? bytes.length : maxBytes;
  return utf8.decode(bytes.sublist(0, end), allowMalformed: true);
}

XmlDocument _parseXml(Uint8List bytes, String label) {
  try {
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  } catch (_) {
    throw RideImportException('$label 文件内容不是合法的 XML，可能已损坏');
  }
}

Iterable<XmlElement> _elementsNamed(XmlDocument doc, String localName) =>
    doc.descendants.whereType<XmlElement>().where(
          (e) => e.name.local == localName,
        );

double? _attrDouble(XmlElement element, String name) {
  final raw = element.getAttribute(name);
  if (raw == null) return null;
  return double.tryParse(raw.trim());
}

String? _childText(XmlElement element, String localName) {
  for (final child in element.descendants.whereType<XmlElement>()) {
    if (child.name.local == localName) {
      final text = child.innerText.trim();
      if (text.isNotEmpty) return text;
    }
  }
  return null;
}

DateTime? _parseTime(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return null;
  // 文件里通常是 UTC（带 Z）；统一转本地时区再落库
  return parsed.isUtc ? parsed.toLocal() : parsed;
}

// ---------------------------------------------------------------- GPX

ImportedRide _parseGpx(String fileName, Uint8List bytes, String fingerprint) {
  final doc = _parseXml(bytes, 'GPX');
  final segments = _elementsNamed(doc, 'trkseg').toList();
  // 没有 trkseg 的极简 GPX 直接扫整棵树
  final scopes = segments.isEmpty ? <XmlElement>[doc.rootElement] : segments;

  var meters = 0.0;
  var pointCount = 0;
  DateTime? startedAt;

  for (final scope in scopes) {
    ({double lat, double lon})? previous;
    for (final element in scope.descendants.whereType<XmlElement>()) {
      if (element.name.local != 'trkpt') continue;
      final lat = _attrDouble(element, 'lat');
      final lon = _attrDouble(element, 'lon');
      if (lat == null || lon == null) continue;
      if (lat.abs() > 90 || lon.abs() > 180) continue;
      pointCount++;
      startedAt ??= _parseTime(_childText(element, 'time'));
      final current = (lat: lat, lon: lon);
      if (previous != null) {
        // 只在同一段轨迹内累加，不跨 trkseg 连线（跨段直连会凭空多出距离）
        meters += _haversineKm(
              previous.lat, previous.lon, current.lat, current.lon,
            ) *
            1000;
      }
      previous = current;
    }
  }

  if (pointCount == 0) {
    throw const RideImportException('GPX 里没有找到轨迹点（trkpt），无法计算距离');
  }

  return ImportedRide(
    fileName: fileName,
    format: 'gpx',
    km: _sanitizeKm(meters / 1000),
    startedAt: startedAt,
    sport: _gpxSport(doc),
    fingerprint: fingerprint,
  );
}

String? _gpxSport(XmlDocument doc) {
  for (final trk in _elementsNamed(doc, 'trk')) {
    final type = _childText(trk, 'type');
    if (type != null) return type;
  }
  return null;
}

double _rad(double degrees) => degrees * math.pi / 180;

/// 球面距离（公里）。GPX 没有总距离字段，只能按轨迹点累加。
double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const earthRadiusKm = 6371.0088;
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * earthRadiusKm * math.asin(math.min(1, math.sqrt(h)));
}

// ---------------------------------------------------------------- TCX

ImportedRide _parseTcx(String fileName, Uint8List bytes, String fingerprint) {
  final doc = _parseXml(bytes, 'TCX');
  final activities = _elementsNamed(doc, 'Activity').toList();
  if (activities.isEmpty) {
    throw const RideImportException('TCX 里没有找到 Activity，无法导入');
  }

  var meters = 0.0;
  DateTime? startedAt;
  String? sport;
  for (final activity in activities) {
    sport ??= activity.getAttribute('Sport');
    if (startedAt == null) {
      // Activity 下的 Id 就是这次活动的开始时间
      for (final child in activity.children.whereType<XmlElement>()) {
        if (child.name.local == 'Id') {
          startedAt = _parseTime(child.innerText.trim());
          break;
        }
      }
    }
    for (final lap in activity.descendants.whereType<XmlElement>()) {
      if (lap.name.local != 'Lap') continue;
      for (final child in lap.children.whereType<XmlElement>()) {
        if (child.name.local == 'DistanceMeters') {
          meters += double.tryParse(child.innerText.trim()) ?? 0;
        }
      }
    }
  }

  if (meters <= 0) {
    throw const RideImportException('TCX 里没有 DistanceMeters，无法得到距离');
  }
  return ImportedRide(
    fileName: fileName,
    format: 'tcx',
    km: _sanitizeKm(meters / 1000),
    startedAt: startedAt,
    sport: sport,
    fingerprint: fingerprint,
  );
}

// ---------------------------------------------------------------- FIT

/// FIT 协议里的时间纪元：1989-12-31T00:00:00Z。
const int _fitEpochOffsetSeconds = 631065600;

ImportedRide _parseFit(String fileName, Uint8List bytes, String fingerprint) {
  if (bytes.length < 14) {
    throw const RideImportException('FIT 文件太短，可能已损坏');
  }
  final headerSize = bytes[0];
  if (headerSize != 12 && headerSize != 14) {
    throw const RideImportException('不是有效的 FIT 文件（头部长度异常）');
  }
  if (String.fromCharCodes(bytes.sublist(8, 12)) != '.FIT') {
    throw const RideImportException('不是有效的 FIT 文件（缺少 .FIT 标记）');
  }
  final dataSize = bytes[4] | bytes[5] << 8 | bytes[6] << 16 | bytes[7] << 24;
  final dataEnd = math.min(bytes.length, headerSize + dataSize);

  final definitions = <int, _FitDefinition>{};
  var recordDistance = 0; // record.field5（单位 0.01 m）
  var sessionDistance = -1; // session.field9（单位 0.01 m）
  int? sessionStart; // session.field2（FIT 秒）
  int? firstRecordTime; // record.field0
  String? sport;

  var pos = headerSize;
  while (pos < dataEnd) {
    final header = bytes[pos];
    if (header & 0x80 != 0) {
      // 压缩时间戳头：局部消息类型 0~3，后面直接跟数据字段
      final localType = (header >> 5) & 0x03;
      pos++;
      final def = definitions[localType];
      if (def == null) break;
      final next = _readFitData(
        bytes,
        pos,
        dataEnd,
        def,
        (field, value) {},
      );
      if (next <= pos) break;
      pos = next;
      continue;
    }

    final localType = header & 0x0F;
    final isDefinition = header & 0x40 != 0;
    final hasDeveloperFields = header & 0x20 != 0;
    pos++;

    if (isDefinition) {
      if (pos + 5 > dataEnd) break;
      pos++; // reserved
      final architecture = bytes[pos++];
      final globalNum = bytes[pos] | bytes[pos + 1] << 8;
      pos += 2;
      final fieldCount = bytes[pos++];
      final fields = <_FitField>[];
      for (var i = 0; i < fieldCount; i++) {
        if (pos + 3 > dataEnd) break;
        final num = bytes[pos];
        final size = bytes[pos + 1];
        final base = bytes[pos + 2] & 0x1F;
        pos += 3;
        fields.add(_FitField(num: num, size: size, base: base));
      }
      final devSizes = <int>[];
      if (hasDeveloperFields && pos < dataEnd) {
        final devCount = bytes[pos++];
        for (var i = 0; i < devCount; i++) {
          if (pos + 3 > dataEnd) break;
          devSizes.add(bytes[pos + 1]);
          pos += 3;
        }
      }
      definitions[localType] = _FitDefinition(
        global: globalNum,
        littleEndian: architecture == 0,
        fields: fields,
        devSizes: devSizes,
      );
      continue;
    }

    final def = definitions[localType];
    if (def == null) {
      throw const RideImportException('FIT 结构异常：数据消息前缺少定义消息');
    }
    final next = _readFitData(bytes, pos, dataEnd, def, (field, value) {
      if (def.global == 20) {
        // record
        if (field == 5 && value > recordDistance) recordDistance = value;
        if (field == 0 && value > 0) firstRecordTime ??= value;
      } else if (def.global == 18) {
        // session
        if (field == 9) sessionDistance = value;
        if (field == 2 && value > 0) sessionStart ??= value;
        if (field == 5 && value < 255) sport ??= _fitSportName(value);
      }
    });
    if (next <= pos) break;
    pos = next;
  }

  final rawMeters = sessionDistance >= 0
      ? sessionDistance / 100.0
      : recordDistance / 100.0;
  if (rawMeters <= 0) {
    throw const RideImportException(
        'FIT 里没有找到距离数据（可能是课程/训练计划文件，不是骑行记录）');
  }

  final startSeconds = sessionStart ?? firstRecordTime;
  final startedAt = startSeconds == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          (startSeconds + _fitEpochOffsetSeconds) * 1000,
          isUtc: true,
        ).toLocal();

  return ImportedRide(
    fileName: fileName,
    format: 'fit',
    km: _sanitizeKm(rawMeters / 1000),
    startedAt: startedAt,
    sport: sport,
    fingerprint: fingerprint,
  );
}

/// 读一条数据消息，把字段值交给回调，返回下一条消息的起点。
int _readFitData(
  Uint8List bytes,
  int start,
  int end,
  _FitDefinition def,
  void Function(int field, int value) onField,
) {
  var pos = start;
  for (final field in def.fields) {
    if (field.size <= 0) continue;
    if (pos + field.size > end) return end;
    if (field.size <= 4) {
      var value = 0;
      if (def.littleEndian) {
        for (var i = field.size - 1; i >= 0; i--) {
          value = (value << 8) | bytes[pos + i];
        }
      } else {
        for (var i = 0; i < field.size; i++) {
          value = (value << 8) | bytes[pos + i];
        }
      }
      // 无效值（全 0xFF）跳过
      final invalid = field.size == 4
          ? value == 0xFFFFFFFF
          : value == (1 << (8 * field.size)) - 1;
      if (!invalid) onField(field.num, value);
    }
    pos += field.size;
  }
  for (final size in def.devSizes) {
    pos += size;
  }
  return math.min(pos, end);
}

String? _fitSportName(int value) {
  const names = {
    0: 'generic',
    1: 'running',
    2: 'cycling',
    5: 'swimming',
    11: 'walking',
    17: 'hiking',
  };
  return names[value];
}

class _FitField {
  final int num;
  final int size;
  final int base;

  const _FitField({required this.num, required this.size, required this.base});
}

class _FitDefinition {
  final int global;
  final bool littleEndian;
  final List<_FitField> fields;
  final List<int> devSizes;

  const _FitDefinition({
    required this.global,
    required this.littleEndian,
    required this.fields,
    required this.devSizes,
  });
}

// ---------------------------------------------------------------- 共用

double _sanitizeKm(double km) {
  if (!km.isFinite || km <= 0) {
    throw const RideImportException('算出来的距离是 0，文件里可能没有有效轨迹');
  }
  if (km > kMaxSingleRideKm) {
    throw RideImportException(
        '单次骑行 ${km.toStringAsFixed(0)} km 明显超出合理范围，已拒绝导入');
  }
  return double.parse(km.toStringAsFixed(2));
}
