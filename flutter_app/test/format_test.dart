import 'package:bike_garage/models.dart';
import 'package:bike_garage/theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// 数字显示口径与反序列化容错。
/// 这两块以前各页面各写一份：同一屏能看到 `¥4999`、`¥1.2 万`、`4,999` 三种写法；
/// 而 JSON 里写成 `8999.0` 的价格会被 `int.tryParse` 静默吃成 0。
void main() {
  group('数字格式', () {
    test('里程千分位（含负数与四舍五入）', () {
      expect(AppTheme.formatKm(0), '0');
      expect(AppTheme.formatKm(999), '999');
      expect(AppTheme.formatKm(1234), '1,234');
      expect(AppTheme.formatKm(1234567), '1,234,567');
      expect(AppTheme.formatKm(-1234), '-1,234');
      expect(AppTheme.formatKm(1234.6), '1,235');
    });

    test('金额统一为 ¥ + 千分位，不再出现「万」', () {
      expect(AppTheme.formatMoney(4999), '¥4,999');
      expect(AppTheme.formatMoney(12345.4), '¥12,345');
      expect(AppTheme.formatMoney(0), '¥0');
    });

    test('带小数的花费保留两位', () {
      expect(AppTheme.formatMoneyExact(9.9), '¥9.90');
      expect(AppTheme.formatMoneyExact(1234.5), '¥1,234.50');
      expect(AppTheme.formatMoneyExact(0), '¥0.00');
      expect(AppTheme.formatMoneyExact(0.005), '¥0.01');
    });
  });

  group('Bike.fromJson 数值容错', () {
    test('double 与字符串数字不再被归零', () {
      final bike = Bike.fromJson({
        'id': 'x',
        'brand': 'VOOK',
        'model': 'ONE',
        'price': 8999.0,
        'odometerKm': '1200.6',
        'year': '2026',
        'parkedAtMillis': 1.7e12,
      });
      expect(bike.price, 8999);
      expect(bike.odometerKm, 1201);
      expect(bike.year, 2026);
      expect(bike.parkedAtMillis, 1700000000000);
    });

    test('缺失或非法字段回退默认值', () {
      final bike = Bike.fromJson({'id': 'x', 'price': 'N/A'});
      expect(bike.price, 0);
      expect(bike.odometerKm, 0);
      expect(bike.category, '公路车');
      expect(bike.year, DateTime.now().year);
    });
  });
}
