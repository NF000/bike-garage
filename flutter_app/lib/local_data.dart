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

/// 内置车型目录：只保留 demoBike（VOOK ONE）。
///
/// 原目录里的 9 款示例车（含电动车 / 骑行台）已清理：
/// - 用户自己的车一律走车库（bikesProvider / BikeStore），不靠内置目录；
/// - 这里只做桌面组件默认车、深链兜底与添加页一键预填；
/// - 其他车型通过「联网查参数」或手动填写添加，不再维护一份会过时的本地价目表。
const List<Bike> allBikes = [demoBike];

/// 按车型 / 品牌做模糊匹配；无匹配返回空，由 UI 引导联网查或手动填写。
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
  return results.take(limit).toList();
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
