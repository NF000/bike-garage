import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bike_garage/local_data.dart';
import 'package:bike_garage/models.dart';
import 'package:bike_garage/providers.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:bike_garage/screens/rides_screen.dart';
import 'package:bike_garage/screens/add_bike_screen.dart';
import 'package:bike_garage/screens/detail_screen.dart';
import 'package:bike_garage/screens/home_screen.dart';
import 'package:bike_garage/screens/lookup_settings_screen.dart';
import 'package:bike_garage/screens/profile_screen.dart';
import 'package:bike_garage/screens/privacy_screen.dart';
import 'package:bike_garage/screens/stats_screen.dart';

/// 页面渲染冒烟测试：
/// 模拟器（核显 + SwiftShader）连续段错误无法实测，改用 widget 测试
/// 在无 GPU 环境下渲染全部页面，验证 UI 构建与关键元素无异常。
/// 各存储层（BikeStore / RideStore / LookupConfigStore / HomeWidget）
/// 均有容错，测试环境下按空数据 / 默认值渲染，不会触碰真实数据。
void main() {
  /// 渲染一页并完成其异步加载。三件事必须配合，缺一个就会误报：
  /// 1. 视口设得足够高——统计页 / 添加表单是长 ListView，默认 800×600
  ///    视口外的条目不构建，断言会误报「找不到」。
  /// 2. 通道打桩——测试环境没有原生插件，path_provider / home_widget 的
  ///    MethodChannel 会 pending。返回不存在的目录，让各 store 走
  ///    「文件不存在 → 空数据」分支，不触碰真实车库数据。
  /// 3. pumpWidget 放进 runAsync——store 的 load 走真实 dart:io
  ///    (File.exists / readAsString)，initState 一触发就在真实 IO 上等；
  ///    若 pumpWidget 在 FakeAsync 里跑，IO 永远 pending，页面卡在 loading。
  ///    CircularProgressIndicator 是无限动画，不能用 pumpAndSettle。
  Future<void> pumpPage(
    WidgetTester tester,
    Widget page, {
    Widget Function(Widget child)? wrap,
  }) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final messenger = tester.binding.defaultBinaryMessenger;
    const sandbox = '.test_sandbox_no_such_dir';
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async {
        if (call.method == 'getApplicationDocumentsDirectory' ||
            call.method == 'getApplicationSupportDirectory') {
          return sandbox;
        }
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => null,
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: wrap == null ? ProviderScope(child: page) : wrap(page),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('首页 HomeScreen', () {
    testWidgets('空车库展示空态与添加入口，不再出现内置目录', (tester) async {
      await pumpPage(tester, const HomeScreen());

      expect(find.text('自行车车库'), findsOneWidget);
      expect(find.text('我的自行车'), findsOneWidget);
      expect(find.text('车库还是空的'), findsOneWidget);
      // 空车库只留空态里这一个入口：有车时才是 FAB，两处并存 = 同一动作两个入口
      expect(find.text('添加自行车'), findsOneWidget);
      expect(find.text('热门车型'), findsNothing);
      expect(find.text('搜索车型'), findsNothing);
    });

    testWidgets('有车时只展示用户自己的车库车辆', (tester) async {
      await pumpPage(
        tester,
        const HomeScreen(),
        wrap: (child) => ProviderScope(
          overrides: [
            bikesProvider.overrideWith((ref) async => [allBikes.first])
          ],
          child: child,
        ),
      );

      expect(find.text('共 1 辆'), findsOneWidget);
      expect(find.text(allBikes.first.displayName), findsOneWidget);
      expect(find.text('热门车型'), findsNothing);
      // 有车时入口收在 FAB 上，AppBar 不再重复一个「+」
      expect(find.text('添加自行车'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });
  });

  group('我的车库 ProfileScreen', () {
    testWidgets('无数据时展示空态与添加入口，而不是报错', (tester) async {
      await pumpPage(tester, const ProfileScreen());

      expect(find.text('我的车库'), findsOneWidget);
      expect(find.text('车库还是空的'), findsOneWidget);
      // 文案不再指向一个不存在的「右上角 + 」，入口就是这颗按钮
      expect(find.text('添加自行车'), findsOneWidget);
      expect(find.textContaining('右上角'), findsNothing);
    });
  });

  group('车辆详情 DetailScreen', () {
    testWidgets('加载完成后展示里程、保养、参数与操作区', (tester) async {
      await pumpPage(tester, DetailScreen(id: allBikes.first.id));

      expect(find.text(allBikes.first.displayName), findsOneWidget);
      expect(find.text('累计骑行'), findsOneWidget);
      expect(find.text('部件档案'), findsOneWidget);
      expect(find.text('配置参数'), findsOneWidget);
      expect(find.text('设为桌面组件'), findsOneWidget);
      // 不在车库时展示「加入我的车库」
      expect(find.text('加入我的车库'), findsOneWidget);
    });
  });

  group('车库统计 StatsScreen', () {
    testWidgets('各统计区块与车辆列表正常渲染', (tester) async {
      await pumpPage(
        tester,
        const StatsScreen(),
        wrap: (child) => ProviderScope(
          overrides: [bikesProvider.overrideWith((ref) async => allBikes)],
          child: child,
        ),
      );

      expect(find.text('车库统计'), findsOneWidget);
      expect(find.text('车辆总览'), findsOneWidget);
      expect(find.text('最近骑行'), findsOneWidget);
      expect(find.text('类别分布'), findsOneWidget);
      expect(find.text('价格 TOP 3'), findsOneWidget);
      expect(find.text('全部车辆'), findsOneWidget);
      // 内置目录首辆车出现在全部车辆列表
      expect(find.text(allBikes.first.displayName), findsWidgets);
    });
  });

  group('添加 / 编辑车辆 AddBikeScreen', () {
    testWidgets('新建模式渲染表单各分区与保存按钮', (tester) async {
      await pumpPage(tester, const AddBikeScreen());

      expect(find.text('添加自行车'), findsOneWidget);
      expect(find.text('上传自行车图片'), findsOneWidget);
      expect(find.text('基础信息'), findsOneWidget);
      expect(find.text('配置参数'), findsOneWidget);
      expect(find.text('保存到我的车库'), findsOneWidget);
    });

    testWidgets('编辑模式标题切换为编辑自行车并预填品牌型号', (tester) async {
      await pumpPage(tester, AddBikeScreen(initial: allBikes.first));

      expect(find.text('编辑自行车'), findsOneWidget);
      expect(find.text('品牌 *'), findsOneWidget);
      expect(find.text('型号 *'), findsOneWidget);
    });
  });

  group('联网查询设置 LookupSettingsScreen', () {
    testWidgets('渲染使用说明、预设与表单控件', (tester) async {
      await pumpPage(tester, const LookupSettingsScreen());

      expect(find.text('联网查询设置'), findsOneWidget);
      expect(find.text('怎么用'), findsOneWidget);
      expect(find.text('服务预设'), findsOneWidget);
      expect(find.text('服务地址 (base url)'), findsOneWidget);
      expect(find.text('模型名'), findsOneWidget);
      expect(find.text('API Key'), findsOneWidget);
      expect(find.text('测试连接'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('隐私与权限说明'), findsOneWidget);
    });
  });

  group('隐私说明 PrivacyScreen', () {
    testWidgets('渲染隐私要点与权限清单', (tester) async {
      await pumpPage(tester, const PrivacyScreen());

      expect(find.text('隐私与权限说明'), findsOneWidget);
      expect(find.text('一句话'), findsOneWidget);
      expect(find.text('唯一的联网点'), findsNothing);
      expect(find.text('会联网的两处，都必须你主动点'), findsOneWidget);
      expect(find.text('系统备份与换机迁移'), findsOneWidget);
      expect(find.text('申请了哪些权限'), findsOneWidget);
      // 正文是纯 Text，不解析 Markdown：出现过裸 `**不进导出的备份包**`
      expect(find.textContaining('**'), findsNothing);
    });
  });

  group('骑行记录 RidesScreen', () {
    testWidgets('列表展示记录、来源标签与合计', (tester) async {
      await pumpPage(
        tester,
        const RidesScreen(),
        wrap: (child) => ProviderScope(
          overrides: [
            bikesProvider.overrideWith((ref) async => [allBikes.first]),
            ridesProvider.overrideWith((ref) async => [
                  RideEntry(
                    id: 'r1',
                    bikeId: allBikes.first.id,
                    km: 23,
                    millis: DateTime(2026, 11, 20, 8, 15)
                        .millisecondsSinceEpoch,
                  ),
                  RideEntry(
                    id: 'r2',
                    bikeId: allBikes.first.id,
                    km: 12,
                    millis: DateTime(2026, 11, 21, 7, 30)
                        .millisecondsSinceEpoch,
                    source: 'gpx:abc',
                    note: '早骑',
                  ),
                ]),
          ],
          child: child,
        ),
      );

      expect(find.text('2 条 · 35 km'), findsOneWidget);
      expect(find.text('23 km'), findsOneWidget);
      expect(find.text('手动录入'), findsOneWidget);
      expect(find.text('GPX 导入'), findsOneWidget);
      // 备注会出现在副标题里
      expect(find.textContaining('早骑'), findsOneWidget);
      // 筛选条
      expect(find.text('全部车辆'), findsOneWidget);
      expect(find.text('导入'), findsOneWidget);
    });

    testWidgets('按来源筛选后只剩导入记录', (tester) async {
      await pumpPage(
        tester,
        const RidesScreen(),
        wrap: (child) => ProviderScope(
          overrides: [
            bikesProvider.overrideWith((ref) async => [allBikes.first]),
            ridesProvider.overrideWith((ref) async => [
                  RideEntry(
                    id: 'r1',
                    bikeId: allBikes.first.id,
                    km: 23,
                    millis: DateTime(2026, 11, 20).millisecondsSinceEpoch,
                  ),
                  RideEntry(
                    id: 'r2',
                    bikeId: allBikes.first.id,
                    km: 12,
                    millis: DateTime(2026, 11, 21).millisecondsSinceEpoch,
                    source: 'gpx:abc',
                  ),
                ]),
          ],
          child: child,
        ),
      );

      await tester.tap(find.text('导入'));
      await tester.pump();

      expect(find.text('1 条 · 12 km'), findsOneWidget);
      expect(find.text('手动录入'), findsNothing);
    });
  });

  group('异步刷新（写操作不再整页闪骨架）', () {
    testWidgets('版本号 bump 触发重算时，列表保持可见且不出现整页菊花', (tester) async {
      var calls = 0;
      final gate = Completer<List<Bike>>();
      await pumpPage(
        tester,
        const HomeScreen(),
        wrap: (child) => ProviderScope(
          overrides: [
            bikesProvider.overrideWith((ref) async {
              calls++;
              ref.watch(garageRevisionProvider); // 跟随版本号重算
              if (calls == 1) return <Bike>[allBikes.first];
              // 第二次取数（重算）挂起不回：模拟「正在重算」的那一帧
              return gate.future;
            }),
          ],
          child: child,
        ),
      );

      expect(find.text(allBikes.first.displayName), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      container.read(garageRevisionProvider.notifier).bump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      // 修复前：isLoading 门禁会把整页换成「居中菊花」，列表与滚动位置一起消失
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(allBikes.first.displayName), findsOneWidget);
      expect(find.text('共 1 辆'), findsOneWidget);
      expect(calls, greaterThan(1), reason: '重算确实发生，只是不再阻塞渲染');
    });
  });
}
