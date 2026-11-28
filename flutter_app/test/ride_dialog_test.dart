import 'package:bike_garage/local_data.dart';
import 'package:bike_garage/ride_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「记一次骑行」弹窗的校验契约：
/// 输入非法时**不能**静默关窗（以前输 12.5 会 int.tryParse 失败 → 直接关掉，
/// 用户以为卡了或点了取消），错误要挂回对应输入框；输入合法才返回结果。
void main() {
  late RideLogInput? captured;
  late bool returned;

  Future<void> openDialog(WidgetTester tester) async {
    captured = null;
    returned = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              captured = await askRideKm(ctx, allBikes.first);
              returned = true;
            },
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('记一次骑行'), findsOneWidget);
  }

  testWidgets('小数公里：弹窗保持打开并提示改成整数', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField).first, '12.5');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(returned, isFalse, reason: '非法输入不应结束弹窗流程');
    expect(find.text('记一次骑行'), findsOneWidget, reason: '弹窗必须还在');
    expect(find.textContaining('只能填整数公里'), findsOneWidget);
  });

  testWidgets('空公里：提示必填而不是当作取消', (tester) async {
    await openDialog(tester);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('记一次骑行'), findsOneWidget);
    expect(find.text('请填本次骑行公里数'), findsOneWidget);
  });

  testWidgets('花费填了非数字：提示错误，公里保留', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField).first, '23');
    await tester.enterText(find.byType(TextField).at(1), 'abc');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('记一次骑行'), findsOneWidget);
    expect(find.text('请填数字，或留空'), findsOneWidget);
    expect(find.text('23'), findsOneWidget, reason: '已输入的公里数不该被清掉');
  });

  testWidgets('合法输入：返回公里与花费，弹窗关闭', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextField).first, '23');
    await tester.enterText(find.byType(TextField).at(1), '9.9');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('记一次骑行'), findsNothing);
    expect(returned, isTrue);
    expect(captured?.km, 23);
    expect(captured?.costYuan, closeTo(9.9, 1e-9));
  });

  testWidgets('取消返回 null', (tester) async {
    await openDialog(tester);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(returned, isTrue);
    expect(captured, isNull);
  });
}
