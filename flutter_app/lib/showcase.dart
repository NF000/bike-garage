import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// ============================================================
/// 车库 App · 视觉升级样板（独立入口，不影响现有 App）
///
/// 运行：
///   flutter run -t lib/showcase.dart
///
/// 展示的升级点（全部用 Flutter 内置能力，零新依赖）：
///   1. 深色 hero：水泥黑底 + 青绿强调，制造对比与高级感
///   2. 数字滚动：里程/统计从 0 生长到目标值（CountUp）
///   3. 卡片 stagger 入场：逐个淡入上移，重放按钮可反复看
///   4. 自绘里程趋势图：柱状从底部生长，当月高亮
///   5. 进度条生长 + 亮色胎纹刻度（signature 细节）
///   6. 细线图标（Icons.*_outlined）+ 现有五档字号体系
///
/// 这是「深化现有设计系统」的提案，不是推翻重来。
///  baptized by 飞哥 2026-11-22
/// ============================================================

void main() => runApp(const ShowcaseApp());

class ShowcaseApp extends StatelessWidget {
  const ShowcaseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '车库 · 视觉样板',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: AppTheme.primary),
        scaffoldBackgroundColor: AppTheme.bg,
      ),
      home: const ShowcaseScreen(),
    );
  }
}

class ShowcaseScreen extends StatefulWidget {
  const ShowcaseScreen({super.key});

  @override
  State<ShowcaseScreen> createState() => _ShowcaseScreenState();
}

class _ShowcaseScreenState extends State<ShowcaseScreen> {
  /// 换 key 让整棵子树重建，用于重放所有入场动效。
  int _replay = 0;

  void _replayAnimations() => setState(() => _replay++);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        title: const Text(
          '车库 · 视觉样板',
          style: TextStyle(
            fontSize: AppTheme.fsTitle,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: _replayAnimations,
            icon: const Icon(Icons.replay_outlined, size: 18),
            label: const Text('重放动效'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.primary),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppTheme.spacePage,
            8,
            AppTheme.spacePage,
            AppTheme.spaceSection,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Reveal(key: ValueKey('h$_replay'), index: 0, child: _heroCard()),
              const SizedBox(height: AppTheme.spaceSection),
              _Reveal(
                key: ValueKey('s$_replay'),
                index: 1,
                child: _statRow(),
              ),
              const SizedBox(height: AppTheme.spaceSection),
              _Reveal(
                key: ValueKey('t$_replay'),
                index: 2,
                child: _trendCard(),
              ),
              const SizedBox(height: AppTheme.spaceSection),
              const _SectionTitle(title: '我的车库', trailing: '共 2 辆'),
              const SizedBox(height: AppTheme.spaceControl),
              _Reveal(
                key: ValueKey('b1$_replay'),
                index: 3,
                child: _bikeCard(
                  name: 'Vook One',
                  sub: '公路车 · 2024 · 常驻城东车棚',
                  odo: 12480,
                  goal: 15000,
                  accent: AppTheme.primary,
                ),
              ),
              const SizedBox(height: AppTheme.spaceControl),
              _Reveal(
                key: ValueKey('b2$_replay'),
                index: 4,
                child: _bikeCard(
                  name: '捷安特 Escape 1',
                  sub: '通勤车 · 2023 · 常驻公司楼下',
                  odo: 3260,
                  goal: 5000,
                  accent: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: AppTheme.spaceSection),
              _Reveal(
                key: ValueKey('a$_replay'),
                index: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PrimaryButton(
                      label: '记一次骑行',
                      icon: Icons.add_circle_outlined,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 8),
                    OutlineButton(
                      label: '设为桌面组件',
                      icon: Icons.dashboard_outlined,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------
// Hero：深色高对比
// ------------------------------------------------------------

Widget _heroCard() {
  const ink = Color(0xFF1E211F);
  const inkSoft = Color(0xFF9B9D95);
  const inkLine = Color(0xFF343834);
  const lime = Color(0xFF2AA9A5); // 深底上提亮的品牌青绿

  return Container(
    padding: const EdgeInsets.all(AppTheme.spaceSection),
    decoration: BoxDecoration(
      color: ink,
      borderRadius: BorderRadius.circular(AppTheme.rCard),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('累计里程',
                style: TextStyle(fontSize: AppTheme.fsMeta, color: inkSoft)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: lime.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppTheme.rPill),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_upward, size: 11, color: lime),
                  SizedBox(width: 2),
                  Text('本月 +328 km',
                      style: TextStyle(fontSize: 11, color: lime)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: const [
            _CountUp(
              value: 15740,
              style: TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.w600,
                color: Color(0xFFF2F1ED),
                letterSpacing: -1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
              formatter: _fmtThousands,
            ),
            SizedBox(width: 6),
            Text('km',
                style: TextStyle(fontSize: AppTheme.fsBody, color: inkSoft)),
          ],
        ),
        const SizedBox(height: 8),
        const _Tread(line: inkLine, tick: lime),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('距 16,000 km 里程碑',
                style: TextStyle(fontSize: AppTheme.fsMeta, color: inkSoft)),
            Text('还差 ${_fmtThousands(260)} km',
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta,
                    color: lime,
                    fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        _GrowingBar(progress: 15740 / 16000, base: inkLine, fill: lime),
      ],
    ),
  );
}

// ------------------------------------------------------------
// 统计三卡
// ------------------------------------------------------------

Widget _statRow() => Row(
      children: [
        Expanded(
          child: _statCard('本月骑行', 328, 'km', AppTheme.primary),
        ),
        const SizedBox(width: 8),
        Expanded(child: _statCard('骑行次数', 18, '次', AppTheme.textPrimary)),
        const SizedBox(width: 8),
        Expanded(
            child: _statCard('下次保养', 260, 'km', AppTheme.warning)),
      ],
    );

Widget _statCard(String label, double value, String unit, Color color) =>
    Container(
      padding: const EdgeInsets.all(AppTheme.spaceControl),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rCard),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta,
                  color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: _CountUp(
                  value: value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Text(unit,
                  style: const TextStyle(
                      fontSize: 11, color: AppTheme.textHint)),
            ],
          ),
        ],
      ),
    );

// ------------------------------------------------------------
// 自绘里程趋势图（带生长动画）
// ------------------------------------------------------------

Widget _trendCard() {
  const values = <double>[
    820, 640, 1100, 980, 1350, 1520, 1240, 1680, 1430, 1290, 1560, 1820
  ];
  const months = <String>[
    '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'
  ];
  return Container(
    padding: const EdgeInsets.all(AppTheme.spaceSection),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.rCard),
      border: Border.all(color: AppTheme.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            const Text('近 12 个月里程',
                style: AppTheme.sectionTitle),
            Text('合计 ${_fmtThousands(values.fold(0, (a, b) => a + b))} km',
                style: const TextStyle(
                    fontSize: AppTheme.fsMeta,
                    color: AppTheme.textSecondary)),
          ],
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 120,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, progress, __) => CustomPaint(
              painter: _TrendPainter(values, progress),
              size: Size.infinite,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: months
              .map((m) => SizedBox(
                    width: 18,
                    child: Text(m,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 10, color: AppTheme.textHint)),
                  ))
              .toList(),
        ),
      ],
    ),
  );
}

class _TrendPainter extends CustomPainter {
  final List<double> values;
  final double progress;
  const _TrendPainter(this.values, this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final max = values.reduce(math.max);
    const gap = 8.0;
    final barW = (size.width - gap * (values.length - 1)) / values.length;
    final chartH = size.height - 2;
    final baseY = size.height;

    // 基线
    canvas.drawLine(
      Offset(0, baseY - 0.5),
      Offset(size.width, baseY - 0.5),
      Paint()..color = AppTheme.border,
    );

    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / max) * chartH * progress;
      final x = i * (barW + gap);
      final rect = Rect.fromLTWH(x, baseY - h, barW, h);
      final isNow = i == values.length - 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = isNow ? AppTheme.primary : AppTheme.primaryLight,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.progress != progress || old.values != values;
}

// ------------------------------------------------------------
// 车库卡片
// ------------------------------------------------------------

Widget _bikeCard({
  required String name,
  required String sub,
  required int odo,
  required int goal,
  required Color accent,
}) =>
    Container(
      padding: const EdgeInsets.all(AppTheme.spaceControl),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rCard),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.rImage),
            child: Container(
              width: 88,
              height: 88,
              color: AppTheme.imageBackdrop,
              child: Image.asset(
                'assets/bikes/vook_one_widget.png',
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: AppTheme.spaceControl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        fontSize: AppTheme.fsBody,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary)),
                const SizedBox(height: 4),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: AppTheme.fsMeta,
                        color: AppTheme.textSecondary)),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    _CountUp(
                      value: odo.toDouble(),
                      formatter: _fmtThousands,
                      style: AppTheme.figure(size: 18, color: accent),
                    ),
                    const SizedBox(width: 3),
                    const Text('km',
                        style: TextStyle(
                            fontSize: 11, color: AppTheme.textHint)),
                  ],
                ),
                const SizedBox(height: 6),
                _GrowingBar(
                  progress: (odo / goal).clamp(0.0, 1.0),
                  base: AppTheme.border,
                  fill: accent,
                  height: 4,
                ),
              ],
            ),
          ),
        ],
      ),
    );

// ------------------------------------------------------------
// 通用小组件
// ------------------------------------------------------------

class _SectionTitle extends StatelessWidget {
  final String title;
  final String trailing;
  const _SectionTitle({required this.title, required this.trailing});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: AppTheme.sectionTitle),
          Text(trailing,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textHint)),
        ],
      );
}

/// 数字滚动：从 0 生长到目标值。
class _CountUp extends StatelessWidget {
  final double value;
  final TextStyle style;
  final String Function(double)? formatter;

  const _CountUp({
    required this.value,
    required this.style,
    this.formatter,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text(
          formatter != null ? formatter!(v) : v.round().toString(),
          style: style,
        ),
      );
}

/// 进度条生长。
class _GrowingBar extends StatelessWidget {
  final double progress;
  final Color base;
  final Color fill;
  final double height;
  const _GrowingBar({
    required this.progress,
    required this.base,
    required this.fill,
    this.height = 6,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress),
        duration: const Duration(milliseconds: 1000),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.rPill),
          child: SizedBox(
            height: height,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: v.clamp(0.0, 1.0),
                child: Container(color: fill),
              ),
            ),
          ),
        ),
      );
}

/// 胎纹刻度（亮色版，用于深色 hero）。
class _Tread extends StatelessWidget {
  final Color line;
  final Color tick;
  const _Tread({required this.line, required this.tick});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 6,
        child: CustomPaint(painter: _TreadPainter(line, tick)),
      );
}

class _TreadPainter extends CustomPainter {
  final Color line;
  final Color tick;
  const _TreadPainter(this.line, this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    const n = 32;
    final y = size.height - 1;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()..color = line,
    );
    final step = size.width / (n - 1);
    for (var i = 0; i < n; i++) {
      final h = i % 5 == 0 ? size.height : size.height * 0.45;
      canvas.drawLine(
        Offset(step * i, y),
        Offset(step * i, y - h),
        Paint()..color = i % 5 == 0 ? tick : line,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TreadPainter old) =>
      old.line != line || old.tick != tick;
}

/// 卡片 stagger 入场：淡入 + 上移。
class _Reveal extends StatefulWidget {
  final int index;
  final Widget child;
  const _Reveal({super.key, required this.index, required this.child});

  @override
  State<_Reveal> createState() => _RevealState();
}

class _RevealState extends State<_Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    Future<void>.delayed(Duration(milliseconds: 70 * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = Curves.easeOutCubic.transform(_c.value);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, 18 * (1 - t)),
              child: child,
            ),
          );
        },
        child: widget.child,
      );
}

String _fmtThousands(double v) {
  final s = v.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}
