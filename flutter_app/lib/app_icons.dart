import 'package:flutter/widgets.dart';

/// 项目自持的 Lucide 图标子集。
///
/// 原先依赖 lucide_icons_flutter 整个包：它声明了 6 个可变权重字体，
/// 打包后白白占 3.15 MB，而代码里所有 IconData 都指向不带权重的
/// 'Lucide' 家族，实际只用到 2.8 KB 的 lucide.ttf。
///
/// 这里只保留实际用到的 6 个码点 + 一份自持字体。Flutter 构建时的
/// tree-shake-icons 会进一步把它们裁成几 KB，视觉与码点完全一致。
/// 新增图标时：从 lucide.dev 查 codepoint，追加常量即可。
class AppIcons {
  const AppIcons._();

  static const String fontFamily = 'Lucide';

  static const IconData bike = IconData(57810, fontFamily: fontFamily);
  static const IconData circleAlert = IconData(57463, fontFamily: fontFamily);
  static const IconData chartNoAxesCombined =
      IconData(58892, fontFamily: fontFamily);
  static const IconData lightbulb = IconData(57794, fontFamily: fontFamily);
  static const IconData plus = IconData(57661, fontFamily: fontFamily);
  static const IconData wrench = IconData(57777, fontFamily: fontFamily);
}
