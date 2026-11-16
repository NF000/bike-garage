import 'models.dart';

/// Demo 指定车辆（VOOK-ONE）：首页写死展示，并推送到桌面组件。
/// 后续接入真实数据时，把这里换成用户提供的配置即可。
const Bike demoBike = Bike(
  id: 'vook_one',
  brand: 'VOOK',
  model: 'ONE',
  category: '公路车',
  year: 2026,
  price: 4999,
  color: '#2d3436',
  image: 'assets/bikes/vook_one_widget.png',
  description: 'VOOK ONE 碳纤维公路车，UCI 认证车架，气动管型设计，兼顾轻量与刚性。',
  specs: {
    '车架': '碳纤维 · UCI 认证 (45173)',
    '变速系统': '顺泰 Sensah 1×13 速',
    '刹车': '液压碟刹',
    '车把': '弯把',
    '轮组': '700c 碟刹轮组',
  },
);

/// 内置自行车目录（原后端 mock_data.py 的本地化版本）。
/// 不依赖任何后端 / 网络，可直接离线使用。
const List<Bike> allBikes = [
  demoBike,
  Bike(
    id: 'trek_emonda_sl6',
    brand: 'Trek',
    model: 'Emonda SL 6',
    category: '公路车',
    year: 2024,
    price: 32800,
    color: '#0a3d62',
    description: '超轻碳纤维公路车架，适合爬坡与长距离骑行，综合刚性与舒适。',
    specs: {
      '车架': '500 Series OCLV Carbon',
      '整车重量': '7.9 kg',
      '变速系统': 'Shimano Ultegra 2x11',
      '轮组': '700c 碳纤维开口胎',
    },
  ),
  Bike(
    id: 'specialized_tarmac_sl7',
    brand: 'Specialized',
    model: 'Tarmac SL7',
    category: '公路车',
    year: 2023,
    price: 45800,
    color: '#b71540',
    description: '气动与轻量兼顾的竞赛级公路车，世巡赛常胜战车。',
    specs: {
      '车架': 'FACT 12r Carbon',
      '整车重量': '7.2 kg',
      '变速系统': 'Shimano Dura-Ace 2x12',
      '轮组': 'Roval Rapide CLX',
    },
  ),
  Bike(
    id: 'giant_talon_1',
    brand: 'Giant',
    model: 'Talon 1',
    category: '山地车',
    year: 2024,
    price: 6998,
    color: '#079992',
    description: '入门到进阶的山地硬尾车，27.5 轮径操控灵活，适合林道越野。',
    specs: {
      '车架': 'ALUXX 铝合金',
      '整车重量': '13.5 kg',
      '变速系统': 'Shimano Deore 1x12',
      '轮组': '27.5 线碟',
    },
  ),
  Bike(
    id: 'ninebot_c80',
    brand: 'Ninebot 九号',
    model: 'C80 电动车',
    category: '电动助力',
    year: 2025,
    price: 5999,
    color: '#3867d6',
    description: '智能锂电电动车，App 互联、定速巡航、长续航通勤利器。',
    specs: {
      '电池': '48V 24Ah 锂电池',
      '续航': '约 70-90 km',
      '最高时速': '25 km/h',
      '智能': 'App 定位 / 防盗 / OTA',
    },
  ),
  Bike(
    id: 'xiaomi_qicycle',
    brand: 'Xiaomi 小米',
    model: 'QiCycle 骑行台',
    category: '智能骑行',
    year: 2024,
    price: 2999,
    color: '#f7b731',
    description: '折叠智能助力自行车，城市通勤与健身兼顾，支持数据同步。',
    specs: {
      '车架': '铝合金折叠',
      '助力': '后轮毂电机',
      '续航': '约 45 km',
      '智能': 'App 骑行数据',
    },
  ),
  Bike(
    id: 'cannondale_topstone',
    brand: 'Cannondale',
    model: 'Topstone 2',
    category: 'gravel 碎石车',
    year: 2024,
    price: 15800,
    color: '#e15f41',
    description: '全地形 gravel 车，长途旅行与越野铺装路面皆宜。',
    specs: {
      '车架': 'SmartForm C2 Alloy',
      '整车重量': '10.4 kg',
      '变速系统': 'Shimano GRX 2x11',
      '轮组': '700c 齿胎',
    },
  ),
  Bike(
    id: 'merida_scultura',
    brand: 'Merida 美利达',
    model: 'Scultura 400',
    category: '公路车',
    year: 2023,
    price: 11980,
    color: '#0fb9b1',
    description: '高性价比铝合金公路车，轻快好上手，适合新手进阶。',
    specs: {
      '车架': 'Scultura Lite 铝合金',
      '整车重量': '9.1 kg',
      '变速系统': 'Shimano 105 2x11',
      '轮组': '700c 铝合金',
    },
  ),
  Bike(
    id: 'boss_trek_kids',
    brand: 'Boss',
    model: '儿童自行车 16寸',
    category: '童车',
    year: 2025,
    price: 599,
    color: '#fa8231',
    description: '轻便童车，辅助轮可拆，适合 4-6 岁小朋友入门骑行。',
    specs: {
      '轮径': '16 寸',
      '车架': '高碳钢',
      '重量': '8.2 kg',
      '配置': '辅助轮 / 全包链罩',
    },
  ),
];

/// 按车型 / 品牌做模糊匹配，返回命中车辆列表（本地实现，等价于原后端 lookup）。
List<Bike> lookupBikes(String query, {int limit = 12}) {
  final q = query.trim();
  if (q.isEmpty) return allBikes.take(limit).toList();

  final tokens = q
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  final scored = <_Scored>[];
  for (final b in allBikes) {
    final hay = '${b.brand} ${b.model} ${b.category}'.toLowerCase();
    double score = 0;
    for (final t in tokens) {
      if (hay.contains(t)) {
        score += 1.0;
      } else if (hay.split(' ').any((w) => w.contains(t))) {
        score += 0.4;
      }
    }
    scored.add(_Scored(score, b));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  final results = scored.where((e) => e.score > 0).map((e) => e.bike).toList();
  return (results.isEmpty ? allBikes : results).take(limit).toList();
}

Bike? findBikeById(String id) {
  for (final b in allBikes) {
    if (b.id == id) return b;
  }
  return null;
}

class _Scored {
  final double score;
  final Bike bike;
  _Scored(this.score, this.bike);
}
