// 界面公共小工具：统一时间与数字格式化，避免各页面各写一份。

/// 时间戳 → "MM-dd HH:mm"
String fmtTime(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
}

/// 日期 → "2026-11-20"
String fmtDay(DateTime d) =>
    '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// 解析 `YYYY-MM-DD`（也接受 `2026-1-5`），返回当天 0 点。
/// 非法日期返回 null——`2026-02-31` 会被 `DateTime` 归一化，必须回头核对。
DateTime? parseDay(String raw) {
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}

/// 日期 + 时间 → "2026-11-20 08:15"
String fmtDateTime(DateTime d) =>
    '${fmtDay(d)} ${_two(d.hour)}:${_two(d.minute)}';

String _two(int v) => v.toString().padLeft(2, '0');
