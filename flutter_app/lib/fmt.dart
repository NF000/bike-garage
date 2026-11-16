// 界面公共小工具：统一时间与数字格式化，避免各页面各写一份。

/// 时间戳 → "MM-dd HH:mm"
String fmtTime(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}
