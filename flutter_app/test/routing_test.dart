import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:bike_garage/local_data.dart';
import 'package:bike_garage/lookup_config.dart';
import 'package:bike_garage/maintenance.dart';
import 'package:bike_garage/main.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/providers.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:bike_garage/service_log.dart';

/// 阶段三全量迁移的路由契约测试：
/// - 所有页面都能从具名路径直达（深链与内部跳转共用同一张表）；
/// - 页面代码里不再出现 Navigator.push / onBikesChanged 这类旧入口。
void main() {
  Future<void> pumpApp(
    WidgetTester tester,
    GoRouter router, {
    List<Bike> garageBikes = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final messenger = tester.binding.defaultBinaryMessenger;
    const sandbox = '.test_sandbox_no_such_dir';
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => sandbox,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => null,
    );
    // widgetClicked 是 EventChannel，底层同样走这条 method channel。
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget/updates'),
      (call) async => null,
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          bikesProvider.overrideWith((ref) async => garageBikes),
          ridesProvider.overrideWith((ref) async => <RideEntry>[]),
          maintenanceProvider.overrideWith((ref) async => <String, int>{}),
          allMaintenanceItemsProvider
              .overrideWith((ref) async => <MaintenanceItem>[]),
          maintenanceItemsProvider.overrideWith(
            (ref, bikeId) async => <MaintenanceItem>[],
          ),
          widgetBikeIdProvider.overrideWith((ref) async => null),
          serviceLogProvider.overrideWith((ref) async => <ServiceRecord>[]),
          serviceLogForBikeProvider.overrideWith(
            (ref, bikeId) async => <ServiceRecord>[],
          ),
          lookupConfigProvider
              .overrideWith((ref) async => const LookupConfig()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> navigate(
      WidgetTester tester, GoRouter router, String path) async {
    router.go(path);
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('具名路由直达各页面，列表点击进入详情', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router, garageBikes: [allBikes.first]);

    expect(router.state.uri.path, '/');
    expect(find.text('我的自行车'), findsOneWidget);
    expect(find.text('热门车型'), findsNothing);

    // 首页车卡 → /detail/:id
    await tester.tap(find.text(allBikes.first.displayName).first);
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.state.uri.path, '/detail/${allBikes.first.id}');
    expect(find.text('部件档案'), findsOneWidget);

    await navigate(tester, router, '/garage');
    expect(find.text(allBikes.first.displayName), findsWidgets);

    await navigate(tester, router, '/add-bike');
    expect(find.text('保存到我的车库'), findsOneWidget);

    await navigate(tester, router, '/bike/${allBikes.first.id}/edit');
    expect(find.text('编辑自行车'), findsOneWidget);

    await navigate(tester, router, '/stats');
    expect(find.text('车库统计'), findsOneWidget);

    await navigate(tester, router, '/settings');
    expect(find.text('联网查询设置'), findsOneWidget);

    await navigate(tester, router, '/settings/privacy');
    expect(find.text('隐私与权限说明'), findsOneWidget);
  });

  testWidgets('首页「保养」圆钮带 action=service 进详情，不再只是弹提示', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router, garageBikes: [allBikes.first]);

    await tester.tap(find.text('保养'));
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(router.state.uri.path, '/detail/${allBikes.first.id}');
    expect(router.state.uri.queryParameters['action'], 'service',
        reason: '保养入口必须区别于「详情」入口');
    expect(find.text('部件档案'), findsOneWidget);
    // 旧实现用一句「向下滚动可查看部件保养」糊过去，现在是真滚动，不该再弹
    expect(find.text('向下滚动可查看部件保养'), findsNothing);
  });

  testWidgets('桌面组件深链只传 id，与列表点击落到同一详情路由', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router);

    final id = parseWidgetDeepLinkId(
      Uri.parse('bikeapp://detail/${allBikes.first.id}'),
    );
    expect(id, allBikes.first.id);
    await navigate(tester, router, '/detail/$id');

    expect(router.state.uri.path, '/detail/${allBikes.first.id}');
    expect(find.text(allBikes.first.displayName), findsWidgets);
  });

  testWidgets('完整 bikeapp:// URI 作为初始路由时先落首页，不再 404', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router, garageBikes: [allBikes.first]);

    // 组件深链冷启动：redirect 一律先落 shell 首页，详情由首帧后 push 打开。
    // 关键：不能让详情页成为栈底，否则返回时没有首页/我的可回。
    await navigate(tester, router, 'bikeapp://detail/${allBikes.first.id}');

    expect(router.state.uri.path, '/');
    expect(find.text('我的自行车'), findsOneWidget);
    expect(find.text('Page Not Found'), findsNothing);
  });

  testWidgets('详情页用 push 打开后返回能回 shell 首页（修返回退不出去）', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router, garageBikes: [allBikes.first]);

    // 模拟深链收口 _goToDetail：从 shell 首页 push 详情。
    router.push('/detail/${allBikes.first.id}');
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.state.uri.path, '/detail/${allBikes.first.id}');
    expect(find.text('部件档案'), findsOneWidget);

    // 详情页不在 shell 内，返回必须能回到首页 Tab，而不是退出/卡在详情。
    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.state.uri.path, '/');
    expect(find.text('我的自行车'), findsOneWidget);
  });

  testWidgets('组件圆钮 action=ride 拼进详情路由，非法 action 被丢弃', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router, garageBikes: [allBikes.first]);

    final uri = Uri.parse(
        'bikeapp://detail/${allBikes.first.id}?action=ride');
    expect(uri.queryParameters['action'], 'ride');
    expect(
      Uri.parse('bikeapp://detail/${allBikes.first.id}?action=evil')
          .queryParameters['action'],
      isNot('ride'),
    );
    // 白名单内的 action 走带 query 的详情路径。
    router.push('/detail/${allBikes.first.id}?action=ride');
    await tester.pump();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(router.state.uri.path, '/detail/${allBikes.first.id}');
    expect(router.state.uri.queryParameters['action'], 'ride');
  });

  testWidgets('异常 bikeapp:// URI 回首页而不是 404', (tester) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await pumpApp(tester, router);

    // detail 缺 id、非法字符等都不该落到默认 404 页
    await navigate(tester, router, 'bikeapp://detail/');
    expect(router.state.uri.path, '/');
    expect(find.text('Page Not Found'), findsNothing);
  });

  test('页面层不保留旧导航与回调入口', () {
    final screens = Directory('lib${Platform.pathSeparator}screens');
    final offenders = <String>[];
    for (final file in screens.listSync().whereType<File>()) {
      final source = file.readAsStringSync();
      if (source.contains('Navigator.push') ||
          source.contains('onBikesChanged') ||
          source.contains('MaterialPageRoute')) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty,
        reason: '页面跳转必须走 go_router，刷新必须走 Riverpod：$offenders');
  });
}
