import 'package:flutter/material.dart';

/// 统一设计系统：配色、圆角、间距、字体与通用卡片组件。
/// 所有屏幕共用这套规范，保证视觉一致。
class AppTheme {
  AppTheme._();

  // ---------- 配色 ----------
  /// 主色：深青绿，沉稳且有运动感
  static const Color primary = Color(0xFF0E7C7B);
  static const Color primaryDark = Color(0xFF0A5E5D);
  static const Color primaryLight = Color(0xFFE0F2F1);
  static const Color primarySoft = Color(0xFFF0F9F8);

  /// 辅助色：琥珀色，用于 AI 提示 / 强调
  static const Color accent = Color(0xFFF59E0B);
  static const Color accentSoft = Color(0xFFFEF3C7);
  static const Color accentDark = Color(0xFFB45309);

  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color danger = Color(0xFFDC2626);

  static const Color bg = Color(0xFFF5F7FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE2E8F0);

  static const Color textPrimary = Color(0xFF1E293B);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textHint = Color(0xFF94A3B8);

  /// 图片底衬：浅主色纯色（与桌面组件卡片同色系）。
  /// 不用渐变——界面保持中性，色彩来自内容本身，渐变底衬是模板感的主要来源。
  static const Color imageBackdrop = Color(0xFFF0F9F8);

  // ---------- 圆角 ----------
  static const double rCard = 16;
  static const double rControl = 12;
  static const double rImage = 16;
  static const double rPill = 999;

  // ---------- 间距 ----------
  static const double spacePage = 16;
  static const double spaceSection = 20;
  static const double spaceControl = 12;
  /// 区块标题上方的留白，标题与正文之间用 [spaceTitleGap]
  static const double spaceTitleBefore = 24;
  static const double spaceTitleGap = 12;

  // ---------- 标题 ----------
  /// 区块标题统一样式：所有页面标题都走这里，字号与字重不再各写一份
  static const TextStyle sectionTitle = TextStyle(
      fontSize: 16, fontWeight: FontWeight.w700, color: textPrimary);
}

/// 通用白色卡片：统一圆角、边框与内边距。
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
        side: const BorderSide(color: AppTheme.border),
      ),
      child: Padding(
        padding: padding ??
            const EdgeInsets.symmetric(
                horizontal: AppTheme.spacePage, vertical: 14),
        child: child,
      ),
    );
  }
}

/// 统计小卡：白底 + 细边框，数字用主色。
/// 界面保持中性，色彩只来自数据本身，不用渐变块。
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final IconData? icon;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.rCard),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null)
              Icon(icon, size: 16, color: AppTheme.primary),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              unit == '¥' ? '¥$value' : value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary),
            ),
            if (unit != null && unit != '¥')
              Text(
                unit!,
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

/// 提示条：用于 AI 提示、状态提醒等。
class NoticeBar extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color iconColor;
  final Color bgColor;
  final VoidCallback? onTap;

  const NoticeBar({
    super.key,
    required this.icon,
    required this.text,
    this.iconColor = AppTheme.primary,
    this.bgColor = AppTheme.primarySoft,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return AppCard(color: bgColor, child: body);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.rCard),
      child: AppCard(color: bgColor, child: body),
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
                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(icon ?? Icons.check, size: 18),
        label: Text(busy ? '处理中…' : label),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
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
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rControl)),
      ),
    );
  }
}
