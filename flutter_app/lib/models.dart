import 'package:flutter/material.dart';

/// 容错取整数：JSON 里的数字可能是 int、double（8999.0）或字符串（"8999"）。
///
/// 早期直接用 `int.tryParse('${json['price']}')`，遇到 `8999.0` 会解析失败并静默
/// 归 0——价格、里程这类字段一旦变成 0，用户看到的是数据凭空消失，而不是一个
/// 可以修的错误。这里统一收口。
int _asInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return fallback;
  final asInt = int.tryParse(text);
  if (asInt != null) return asInt;
  final asDouble = double.tryParse(text);
  if (asDouble != null) return asDouble.round();
  return fallback;
}

class Bike {
  final String id;
  final String brand;
  final String model;
  final String category;
  final int year;
  final int price;
  final String color;
  final String description;
  final Map<String, String> specs;

  /// 车辆图片路径：
  /// - `assets/...`：内置资源（抠图/官方图）
  /// - 其他（绝对路径）：用户手动上传的本地图片
  /// 为空时回退到渐变色占位图
  final String? image;

  /// 是否为用户手动配置的车辆（会持久化到本地，可在"我的"中管理）
  final bool isCustom;

  /// 常驻位置（如小区/车库名），推送到桌面组件展示
  final String location;

  /// 已行驶里程（km），桌面组件进度条指标
  final int odometerKm;

  /// 配置参数来源：'manual' 手动录入 / 'ai' 大模型查询填充。
  /// AI 结果可能与实车有出入，详情页据此显示核对提示。
  final String specSource;

  /// 最近一次「停车位置」（临时打点），区别于常驻位置 [location]。
  /// 只在 App 内展示，不推送到桌面组件。
  final String parkedAt;
  final int parkedAtMillis;

  const Bike({
    required this.id,
    required this.brand,
    required this.model,
    required this.category,
    required this.year,
    required this.price,
    required this.color,
    required this.description,
    required this.specs,
    this.image,
    this.isCustom = false,
    this.location = '',
    this.odometerKm = 0,
    this.specSource = 'manual',
    this.parkedAt = '',
    this.parkedAtMillis = 0,
  });

  String get displayName => '$brand $model'.trim();
  bool get specsFromAi => specSource == 'ai';
  bool get hasParking => parkedAt.trim().isNotEmpty;

  /// 复制并覆盖部分字段。
  /// 注意 [image] 传 null 表示「保持原值」（image 本身可空），需要清空时请用 [clearImage]。
  /// [clearParking] 用于同时清空停车文字与时间戳。
  Bike copyWith({
    String? id,
    String? brand,
    String? model,
    String? category,
    int? year,
    int? price,
    String? color,
    String? description,
    Map<String, String>? specs,
    String? image,
    bool clearImage = false,
    bool? isCustom,
    String? location,
    int? odometerKm,
    String? specSource,
    String? parkedAt,
    int? parkedAtMillis,
    bool clearParking = false,
  }) =>
      Bike(
        id: id ?? this.id,
        brand: brand ?? this.brand,
        model: model ?? this.model,
        category: category ?? this.category,
        year: year ?? this.year,
        price: price ?? this.price,
        color: color ?? this.color,
        description: description ?? this.description,
        specs: specs ?? this.specs,
        image: clearImage ? null : (image ?? this.image),
        isCustom: isCustom ?? this.isCustom,
        location: location ?? this.location,
        odometerKm: odometerKm ?? this.odometerKm,
        specSource: specSource ?? this.specSource,
        parkedAt: clearParking ? '' : (parkedAt ?? this.parkedAt),
        parkedAtMillis:
            clearParking ? 0 : (parkedAtMillis ?? this.parkedAtMillis),
      );

  /// 颜色解析缓存：同一 hex 字符串只解析一次，避免每次 build 重复解析。
  static final Map<String, Color> _colorCache = {};

  /// 由十六进制颜色（如 #0a3d62）解析出 Flutter Color，解析失败回退深灰蓝
  Color get colorValue {
    final cached = _colorCache[color];
    if (cached != null) return cached;
    Color parsed;
    try {
      final hex = color.replaceFirst('#', '');
      parsed = Color(int.parse('ff$hex', radix: 16));
    } catch (_) {
      parsed = const Color(0xFF2d3436);
    }
    _colorCache[color] = parsed;
    return parsed;
  }

  /// 反序列化容错：任何单条记录缺字段 / 类型异常都不应拖垮整个车库。
  /// id 缺失时返回空串，由 BikeStore.load 过滤掉该条记录。
  factory Bike.fromJson(Map<String, dynamic> json) => Bike(
        id: json['id'] as String? ?? '',
        brand: json['brand'] as String? ?? '',
        model: json['model'] as String? ?? '',
        category: json['category'] as String? ?? '公路车',
        year: _asInt(json['year'], fallback: DateTime.now().year),
        price: _asInt(json['price']),
        color: json['color'] as String? ?? '#2d3436',
        description: json['description'] as String? ?? '',
        specs: (json['specs'] as Map?)?.map(
              (k, v) => MapEntry('$k', '$v'),
            ) ??
            {},
        image: json['image'] as String?,
        isCustom: json['isCustom'] as bool? ?? false,
        location: json['location'] as String? ?? '',
        odometerKm: _asInt(json['odometerKm']),
        specSource: json['specSource'] as String? ?? 'manual',
        parkedAt: json['parkedAt'] as String? ?? '',
        parkedAtMillis: _asInt(json['parkedAtMillis']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand,
        'model': model,
        'category': category,
        'year': year,
        'price': price,
        'color': color,
        'description': description,
        'specs': specs,
        'image': image,
        'isCustom': isCustom,
        'location': location,
        'odometerKm': odometerKm,
        'specSource': specSource,
        'parkedAt': parkedAt,
        'parkedAtMillis': parkedAtMillis,
      };
}
