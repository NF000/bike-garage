import 'package:flutter/material.dart';

/// 一次性入场动画：淡入 + 轻微上移。
///
/// 取代 flutter_animate 在首页的两处用法。用 FadeTransition / SlideTransition
/// 直接操作渲染层 transform/opacity，动画期间不 rebuild 子树；
/// flutter_animate 的 `.animate()` 会在每帧重建被包装的 widget。
/// 因此这里不仅零依赖，运行时开销也更低。
class Entrance extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double beginY;
  final Curve curve;

  const Entrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 420),
    this.beginY = 0.04,
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: widget.curve,
  );

  late final Animation<Offset> _slide = Tween<Offset>(
    begin: Offset(0, widget.beginY),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _opacity,
        child: SlideTransition(
          position: _slide,
          child: widget.child,
        ),
      );
}

/// 链式语法糖：沿用原来 flutter_animate 的 `.animate().fadeIn().slideY()`
/// 写法，调用方改一行 import 即可，不需要重写每处调用。
extension EntranceExt on Widget {
  Widget animateIn({
    Duration delay = Duration.zero,
    Duration duration = const Duration(milliseconds: 420),
    double beginY = 0.04,
    Curve curve = Curves.easeOutCubic,
  }) =>
      Entrance(
        delay: delay,
        duration: duration,
        beginY: beginY,
        curve: curve,
        child: this,
      );
}
