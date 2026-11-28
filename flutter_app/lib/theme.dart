import 'package:flutter/material.dart';

/// 统一设计系统：配色、圆角、间距、字体与通用卡片组件。
/// 所有屏幕共用这套规范，保证视觉一致。
///
/// 设计方向（对齐九号出行 App）：近纯黑底 + 深灰卡片 + 超大数字 hero，
/// 强调色是亮蓝。所有 richness 留给车辆图片与里程数字，chrome 保持安静。
class AppTheme {
  AppTheme._();

  // ---------- 中性 ramp（近纯黑） ----------
  static const Color bg = Color(0xFF0B0B0D);
  static const Color surface = Color(0xFF1A1A1F);
  static const Color surfaceAlt = Color(0xFF141417);
  static const Color border = Color(0xFF2A2A31);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFF9A9AA2);

  /// 第三级文字（单位、提示、辅助说明）。
  /// 原来是 #6E6E78，在 surface(#1A1A1F) 上只有 3.4:1、在 bg 上 3.9:1，
  /// 而它承载的都是 11~13sp 小字，低于 WCAG AA 的 4.5:1。
  /// 提到 #8A8A94 后约 5.2:1（surface）/ 5.8:1（bg），仍然是明显的第三级层次。
  static const Color textHint = Color(0xFF8A8A94);

  // ---------- 唯一强调色：亮蓝 ----------
  /// 只用于主要动作、当前选中项、进度条与一个关键数字。
  static const Color primary = Color(0xFF4DA3FF);
  static const Color primaryDark = Color(0xFF2C7FE0);
  static const Color primaryLight = Color(0xFF1B3050);

  /// 语义色：深底上的高亮色，只承载状态含义。
  static const Color success = Color(0xFF5AD19A);
  static const Color warning = Color(0xFFF5B942);
  static const Color danger = Color(0xFFFF6B5A);

  /// 图片底衬：深灰纯色，让白车身浮出。
  static const Color imageBackdrop = Color(0xFF24242B);

  // ---------- 深色表面 ----------
  /// 深色 hero 底：里程数字的高对比画布。
  static const Color ink = Color(0xFF1A1A1F);
  static const Color inkSoft = Color(0xFF9A9AA2);
  static const Color inkLine = Color(0xFF34343D);

  static const Color primaryOnDark = Color(0xFF4DA3FF);

  // ---------- 动效 token（flutter_animate 统一节奏） ----------
  static const Duration motionFast = Duration(milliseconds: 180);
  static const Duration motionBase = Duration(milliseconds: 420);
  static const Duration motionSlow = Duration(milliseconds: 900);
  static const Duration motionStaggerStep = Duration(milliseconds: 70);
  static const Curve motionCurve = Curves.easeOutCubic;

  // ---------- 圆角（nested：内层 = 外层 - padding） ----------
  static const double rCard = 20;
  static const double rControl = 12;
  static const double rImage = 12;
  static const double rPill = 999;

  // ---------- 间距：全部 4 的倍数 ----------
  static const double spacePage = 16;
  static const double spaceSection = 24;
  static const double spaceControl = 12;
  static const double spaceTitleBefore = 24;
  static const double spaceTitleGap = 12;

  // ---------- 字号：五档 ----------
  static const double fsMeta = 13;
  static const double fsBody = 14;
  static const double fsTitle = 16;
  static const double fsPage = 20;
  static const double fsFigure = 28;

  /// 车控 hero 数字：九号式超大字号。
  static const double fsHero = 56;

  static const TextStyle sectionTitle = TextStyle(
      fontSize: fsTitle, fontWeight: FontWeight.w600, color: textPrimary);

  /// 里程表式等宽数字：全 App 的数字统一走这里。
  static TextStyle figure({
    double size = fsFigure,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w600,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// 千分位整数（里程、价格、次数都用它）。
  static String formatKm(num value) {
    final rounded = value.round();
    final digits = rounded.abs().toString();
    final buf = StringBuffer(rounded < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return buf.toString();
  }

  /// 金额统一写法：`¥` + 千分位整数。
  /// 以前同一屏会出现 `¥4999`、`¥1.2 万`、`4,999` 三种写法，读数成本高。
  static String formatMoney(num value) => '¥${formatKm(value)}';

  /// 带两位小数的金额（骑行花费、保养花费）。
  static String formatMoneyExact(num value) {
    final cents = (value * 100).round();
    final whole = cents ~/ 100;
    final frac = (cents % 100).abs().toString().padLeft(2, '0');
    return '¥${formatKm(whole)}.$frac';
  }
}

/// 胎纹刻度：一道 1px 基线 + 均匀短刻度，第 5 格加长。
/// 只出现在「里程」这个产品核心数字下方，是全 App 唯一的签名细节。
class TreadScale extends StatelessWidget {
  static const int _ticks = 24;
  static const Color _color = AppTheme.inkLine;

  const TreadScale({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 6,
        width: double.infinity,
        child: const CustomPaint(
          painter: _TreadPainter(ticks: _ticks, color: _color),
        ),
      );
}

class _TreadPainter extends CustomPainter {
  final int ticks;
  final Color color;

  const _TreadPainter({required this.ticks, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final y = size.height - 1;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    final step = size.width / (ticks - 1);
    for (var i = 0; i < ticks; i++) {
      final h = i % 5 == 0 ? size.height - 1 : (size.height - 1) * 0.5;
      final x = step * i;
      canvas.drawLine(Offset(x, y), Offset(x, y - h), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TreadPainter old) =>
      old.ticks != ticks || old.color != color;
}

/// 通用深色卡片：统一圆角与内边距，无边框（深灰底色自身区分层次）。
class AppCard extends StatelessWidget {
  final Widget child;
  final Color? color;
  final EdgeInsets? padding;
  final EdgeInsets? margin;
  final double? elevation;

  const AppCard({
    super.key,
    required this.child,
    this.color,
    this.padding,
    this.margin,
    this.elevation,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color ?? AppTheme.surface,
      elevation: elevation ?? 0,
      margin: margin,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rCard),
      ),
      child: Padding(
        padding: padding ??
            const EdgeInsets.symmetric(
                horizontal: AppTheme.spacePage,
                vertical: AppTheme.spaceControl),
        child: child,
      ),
    );
  }
}

/// 统计小卡：标签 + 大数字，不加图标、不加迷你图。
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(
            vertical: AppTheme.spaceControl, horizontal: AppTheme.spaceControl),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.rCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.figure(size: 20),
            ),
            // 单位行始终占位，保证三张统计卡等高（如「本月花费」没有单位）。
            Text(
              (unit != null && unit != '¥') ? unit! : ' ',
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textHint),
            ),
          ],
        ),
      ),
    );
  }
}

/// 提示条：左侧一道细线 + 文字，不做色块、不做发光胶囊。
class NoticeBar extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color iconColor;
  final VoidCallback? onTap;

  const NoticeBar({
    super.key,
    required this.icon,
    required this.text,
    this.iconColor = AppTheme.warning,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spaceControl, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.rControl),
      child: body,
    );
  }
}

/// 主按钮（填充样式）
class PrimaryButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData? icon;
  final String label;
  final bool busy;

  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(icon ?? Icons.check, size: 18),
        label: Text(busy ? '处理中…' : label),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: AppTheme.spaceControl),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.rControl)),
        ),
      ),
    );
  }
}

/// 次级按钮（描边样式）
class OutlineButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData? icon;
  final String label;

  const OutlineButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon ?? Icons.add, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.textPrimary,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rControl)),
      ),
    );
  }
}
