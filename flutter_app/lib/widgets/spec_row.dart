import 'package:flutter/material.dart';

import '../theme.dart';

/// 配置参数一行：左标签定宽，右值自适应并可折行。
///
/// 不用 `ListTile.trailing` 的原因：trailing 没有宽度约束，遇到长参数值
/// （「Shimano 105 R7100 12 速」「700×25C 真空胎」）会挤压标题，
/// 窄屏直接触发 RenderFlex 溢出。这里两侧都有约束，最多两行后省略。
class SpecRow extends StatelessWidget {
  final String label;
  final String value;

  /// 行尾附加控件（编辑页的删除按钮等）。
  final Widget? trailing;

  const SpecRow({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  fontSize: AppTheme.fsMeta,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textPrimary),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 2),
            trailing!,
          ],
        ],
      ),
    );
  }
}
