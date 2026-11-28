import 'package:bike_garage/models.dart';
import 'package:bike_garage/screens/add_bike_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 类别下拉框必须跟随数据变化：
/// `DropdownButtonFormField` 只在首帧读 `initialValue`，联网查参数 / 本地车型库改了
/// 类别之后不带 key 的字段会一直显示旧值，而保存的是新值 —— 界面与结果对不上。
void main() {
  const bike = Bike(
    id: 'custom_1',
    brand: 'VOOK',
    model: 'ONE',
    category: '山地车',
    year: 2026,
    price: 100,
    color: '#2d3436',
    description: '',
    specs: {},
  );

  Future<void> pumpForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(ProviderScope(
      child: const MaterialApp(home: AddBikeScreen(initial: bike)),
    ));
    await tester.pump();
  }

  testWidgets('编辑页初始类别正确显示', (tester) async {
    await pumpForm(tester);
    expect(find.text('山地车'), findsOneWidget);
    expect(find.text('公路车'), findsNothing);
  });

  testWidgets('用本地车型库预填后，下拉框跟着换成新类别', (tester) async {
    await pumpForm(tester);

    await tester.tap(find.text('本地车型库'));
    await tester.pumpAndSettle();
    // 内置车型库只有 VOOK ONE 一辆，点它把品牌/型号/类别一起预填
    await tester.tap(find.text('VOOK ONE'));
    await tester.pumpAndSettle();

    expect(find.text('公路车'), findsOneWidget,
        reason: '下拉框要显示被写入的新类别');
    expect(find.text('山地车'), findsNothing,
        reason: '旧的 FormField 状态不应该残留');
  });
}
