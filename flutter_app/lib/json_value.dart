/// JSON 数值容错。
///
/// 本地数据可能来自旧版本、备份包或第三方工具，同一个字段可能是 int、
/// double（`8999.0`）或字符串（`"8999"`）。早期各 store 各写一份
/// `int.tryParse('$value')`，遇到 double 会静默归 0 —— 里程、价格这类字段
/// 一旦归零，用户看到的是数据凭空消失。这里统一收口。
int asInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.round();
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return fallback;
  return int.tryParse(text) ?? double.tryParse(text)?.round() ?? fallback;
}

double asDouble(Object? value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return fallback;
  return double.tryParse(text) ?? fallback;
}
