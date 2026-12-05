import 'package:flutter/material.dart';

/// 轻量柱状图：取代 fl_chart 在统计页的唯一用法。
///
/// 保留原交互与视觉：等距柱子、最后一根高亮、月份标签、点击出 tooltip。
/// 整段 ~150 行、零依赖；fl_chart 带来的传递依赖与通用坐标轴/触摸引擎
/// 对一个固定 12 根柱子的图表来说是纯开销。
class SimpleBarChart extends StatefulWidget {
  final List<({DateTime month, int km})> months;
  final Color color;
  final Color highlightColor;
  final Color labelColor;
  final String Function(int index, int km) tooltip;
  final double height;
  final double barWidth;
  final double topRadius;
  final Curve curve;
  final Duration duration;

  const SimpleBarChart({
    super.key,
    required this.months,
    required this.color,
    required this.highlightColor,
    required this.labelColor,
    required this.tooltip,
    this.height = 180,
    this.barWidth = 18,
    this.topRadius = 8,
    this.curve = Curves.easeOutCubic,
    this.duration = const Duration(milliseconds: 900),
  });

  @override
  State<SimpleBarChart> createState() => _SimpleBarChartState();
}

class _SimpleBarChartState extends State<SimpleBarChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..forward();

  int? _selected;

  @override
  void didUpdateWidget(SimpleBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.months.length != widget.months.length) {
      _selected = null;
    }
    // 数据变了重播一次动画，让里程变化有反馈（与 fl_chart 的 duration 行为一致）
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final months = widget.months;
    if (months.isEmpty) return SizedBox(height: widget.height);

    final maxKm = months.map((m) => m.km).reduce((a, b) => a > b ? a : b);
    final safeMax = maxKm <= 0 ? 1 : maxKm;
    const labelReserve = 28.0;

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final plotHeight = widget.height - labelReserve;
        final slot = width / months.length;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final i = (d.localPosition.dx / slot).floor();
            if (i >= 0 && i < months.length && months[i].km > 0) {
              setState(() => _selected = i);
            } else {
              setState(() => _selected = null);
            }
          },
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final progress = Curves.easeOutCubic.transform(_controller.value);
              return Stack(
                children: [
                  for (var i = 0; i < months.length; i++)
                    _bar(
                      index: i,
                      slot: slot,
                      x: slot * i + (slot - widget.barWidth) / 2,
                      plotHeight: plotHeight,
                      km: months[i].km,
                      safeMax: safeMax,
                      progress: progress,
                    ),
                  if (_selected != null &&
                      _selected! >= 0 &&
                      _selected! < months.length)
                    Positioned(
                      left: (_selected! * slot).clamp(0.0, width - 120),
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: widget.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          widget.tooltip(_selected!, months[_selected!].km),
                          style: TextStyle(
                              fontSize: 12, color: widget.color),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      }),
    );
  }

  Widget _bar({
    required int index,
    required double slot,
    required double x,
    required double plotHeight,
    required int km,
    required int safeMax,
    required double progress,
  }) {
    final isLast = index == widget.months.length - 1;
    final selected = _selected == index;
    // 留 15% 顶部余量，与 fl_chart 的 maxKm * 1.15 一致
    final ratio = (km / safeMax) * progress / 1.15;
    final barHeight = (plotHeight * ratio).clamp(0.0, plotHeight);
    final color = selected || isLast ? widget.highlightColor : widget.color;

    return Stack(
      children: [
        Positioned(
          left: x,
          top: plotHeight - barHeight,
          child: Container(
            width: widget.barWidth,
            height: barHeight,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.vertical(
                  top: Radius.circular(widget.topRadius)),
            ),
          ),
        ),
        Positioned(
          left: slot * index,
          top: plotHeight + 6,
          width: slot,
          child: Text(
            '${widget.months[index].month.month}月',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: widget.labelColor),
          ),
        ),
      ],
    );
  }
}
