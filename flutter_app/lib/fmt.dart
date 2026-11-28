// 界面公共小工具：统一时间与数字格式化，避免各页面各写一份。

/// 时间戳 → "MM-dd HH:mm"
String fmtTime(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
}

/// 日期 → "2026-11-20"
String fmtDay(DateTime d) =>
    '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// 日期 + 时间 → "2026-11-20 08:15"
String fmtDateTime(DateTime d) =>
    '${fmtDay(d)} ${_two(d.hour)}:${_two(d.minute)}';

String _two(int v) => v.toString().padLeft(2, '0');
