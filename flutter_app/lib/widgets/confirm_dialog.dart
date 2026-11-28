import 'package:flutter/material.dart';

import '../theme.dart';

/// 统一的二次确认弹窗。
///
/// 原来 13 个 `AlertDialog` 各写一遍「取消 / 危险色确认」，文案风格与按钮顺序
/// 容易漂移。这里只处理「确认一件事」的场景，带表单输入的弹窗仍各自实现。
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: AppTheme.danger)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}
