import 'package:bike_garage/ai_advice.dart';
import 'package:bike_garage/lookup_config.dart';
import 'package:bike_garage/providers.dart';
import 'package:bike_garage/widgets/ride_advice_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 隐私契约回归：统计页的骑行建议卡**默认不联网**。
///
/// 旧实现在 `initState` 里直接请求大模型，只要配过 Key，一进统计页就会把里程摘要
/// 发给服务商并计费，与「不点按钮就不联网」的说法冲突。现在只有点「让 AI 分析」
/// 才发请求，卡片先给本地规则结果。
void main() {
  const summary = RideSummary(
    totalKm: 1246,
    monthKm: 320,
    rideCount: 12,
    perBike: [(name: 'VOOK ONE', km: 1246)],
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required LookupConfig config,
  }) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        lookupConfigProvider.overrideWith((ref) async => config),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RideAdviceCard(summary: summary),
          ),
        ),
      ),
    ));
    // 让配置的 Future 落地；不 pumpAndSettle，避免真的等到网络请求超时
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('已配置服务时也不会自动请求大模型', (tester) async {
    await pumpCard(tester,
        config: const LookupConfig(
          baseUrl: 'https://example.com/v1',
          apiKey: 'sk-not-a-real-key',
          model: 'test-model',
        ));

    // 没有请求就意味着不会出现 loading 菊花，也不会出现「由 AI 生成」
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('基于本地规则 · 未联网'), findsOneWidget);
    expect(find.textContaining('由 AI 生成'), findsNothing);
    // 入口在，但必须由用户点
    expect(find.text('让 AI 分析'), findsOneWidget);
  });

  testWidgets('未配置服务时不给按钮，只展示本地建议', (tester) async {
    await pumpCard(tester, config: const LookupConfig());

    expect(find.text('基于本地规则 · 未联网'), findsOneWidget);
    expect(find.text('让 AI 分析'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('本地建议随里程数据变化，不会停留在旧文案', (tester) async {
    await pumpCard(tester, config: const LookupConfig());
    expect(find.textContaining('还没有骑行记录'), findsNothing);

    // 换一份「没有骑行记录」的摘要：卡片必须跟着变，而不是保留上一条
    await tester.pumpWidget(ProviderScope(
      overrides: [
        lookupConfigProvider.overrideWith((ref) async => const LookupConfig()),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RideAdviceCard(
              summary: RideSummary(
                totalKm: 0,
                monthKm: 0,
                rideCount: 0,
                perBike: [],
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('还没有骑行记录'), findsOneWidget);
  });
}
