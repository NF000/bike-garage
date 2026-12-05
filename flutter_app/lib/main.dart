import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';

import 'bike_store.dart';
import 'local_data.dart';
import 'models.dart';
import 'notification_service.dart';
import 'providers.dart';
import 'screens/add_bike_screen.dart';
import 'screens/detail_screen.dart';
import 'screens/home_screen.dart';
import 'screens/lookup_settings_screen.dart';
import 'screens/privacy_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/rides_screen.dart';
import 'screens/stats_screen.dart';
import 'theme.dart';
import 'widget_helper.dart';

/// 冷启动通知 payload 的读取结果。
///
/// 在 runApp 前**发起**（不 await），首帧后由 [_MainShell] 取用。
/// 这样读取通知通道与 Flutter 首帧构建并行，不再串行堵在启动路径上。
/// null 有两种含义：没有通知启动 / 还在读；两者都等价于「不跳详情」，安全。
Future<String?>? _pendingNotificationBikeId;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 浏览器测试模式：通知 / WorkManager / HomeWidget 都依赖 Android/iOS 原生实现，
  // 在 Web 上只保留纯 Dart 的 UI 与数据层，避免插件调用让页面起不来。
  if (!kIsWeb) {
    // 只有「通知点击回调」必须在首帧前注册，否则冷启动点通知会丢事件。
    // 它只有一次插件通道调用，代价远低于旧的四连 await。
    await registerNotificationTap(onTap: _onNotificationTap);
    // 下面三件都是「首帧不需要」的重活：并发发起，绝不 await。
    _pendingNotificationBikeId = _restoreNotificationLaunch();
    unawaited(initHomeWidget());
    // 首帧后统一跑：调度注册 + 前台保检查 + 组件刷新，见 [_bootstrapAfterFirstFrame]。
  }
  // ProviderScope 是 Riverpod 的容器根：所有 provider 的状态存这里。
  runApp(const ProviderScope(child: MyApp()));

  if (!kIsWeb) {
    // 所有启动副作用都挂在 main 的首帧后，不放在页面 initState：
    // ① 测试直接 pump MyApp 不走 main，不会触发插件 / 磁盘副作用；
    // ② 页面重建、深链跳转都不会重复执行这些一次性动作。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      bootstrapAfterFirstFrame();
      unawaited(refreshWidgetAfterColdStart());
    });
  }
}

/// 冷启动刷桌面组件：立即一次，失败才退避重试。
///
/// 从 _MainShell.initState 挪到这里，因为它是「每次进程启动只做一次」的
/// 副作用，不该跟页面生命周期绑在一起（页面会因深链 / 热重载反复挂载）。
/// 数据直接读 BikeStore（bikeByIdProvider 底层就是它），不依赖 ref。
Future<void> refreshWidgetAfterColdStart() async {
  try {
    final current = await getWidgetBikeId();
    Bike? target;
    if (current != null && current.isNotEmpty) {
      final bikes = await BikeStore.load();
      for (final b in bikes) {
        if (b.id == current) {
          target = b;
          break;
        }
      }
      target ??= findBikeById(current);
    }
    var result = await updateBikeWidget(target ?? demoBike);
    if (!result.ok) {
      // 冷启动画布未就绪：退避一次再试。旧实现固定白等 3 秒。
      await Future<void>.delayed(const Duration(seconds: 3));
      result = await updateBikeWidget(target ?? demoBike);
    }
    if (!result.ok) debugPrint('冷启动组件刷新失败: ${result.error}');
  } catch (e) {
    debugPrint('冷启动组件刷新失败: $e');
  }
}

/// 首帧后的后台初始化：这些活原来全在 runApp 前串行 await，
/// 拖慢首帧却没有一项参与首屏渲染。现在并行发起、各自吞异常。
void bootstrapAfterFirstFrame() {
  if (kIsWeb) return;
  unawaited(initNotificationScheduler());
  // 前台也检查一次：用户打开 App 就能看到漏掉的到期提醒（后台任务可能被系统冻结）。
  unawaited(checkAndNotify().catchError((Object e) {
    debugPrint('前台保养检查失败（不影响启动）: $e');
  }));
}

void _onNotificationTap(String? payload) {
  final id = parseNotificationBikeId(payload);
  if (id == null) return;
  // 运行中点击：push 而不是 go——go 会清空导航栈、把详情变成栈底，
  // 返回时没有首页/我的可回。push 把详情压在 shell 之上，返回自然回到原 Tab。
  _router.push('/detail/$id');
}

Future<String?> _restoreNotificationLaunch() async {
  try {
    final details = await FlutterLocalNotificationsPlugin()
        .getNotificationAppLaunchDetails();
    final payload = details?.notificationResponse?.payload;
    return (payload != null && payload.isNotEmpty) ? payload : null;
  } catch (_) {
    return null;
  }
}

/// 从通知深链解析车辆 id。与桌面组件深链共用同一套白名单校验，
/// 只接受安全 id，避免 payload 被篡改后拼进路由。
String? parseNotificationBikeId(String? payload) {
  if (payload == null || payload.isEmpty || payload.length > 64) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(payload)) return null;
  return payload;
}

/// 从组件深链解析车辆 id。纯函数、可单测。
/// 接受 bikeapp://detail/<id> 与 bikeapp://<id> 两种形式；
/// 只用于本地匹配，故做限长 + 白名单字符集校验，异常 URI 直接丢弃。
String? parseWidgetDeepLinkId(Uri? uri) {
  if (uri == null) return null;
  final id = uri.pathSegments.isNotEmpty
      ? uri.pathSegments.first
      : (uri.host.isNotEmpty ? uri.host : null);
  // bikeapp://detail/ 缺 id 时 pathSegments 为空、host 是路径前缀 detail，
  // 不能把它当车 id；bikeapp://<id> 的 host 才是真正的 id。
  if (id == null || id == 'detail') return null;
  if (id.isEmpty ||
      id.length > 64 ||
      !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
    return null;
  }
  return id;
}

/// 顶层路由表（go_router，阶段三全量迁移后的唯一导航来源）。
///
/// - `/` 与 `/garage` 是 StatefulShellRoute 的两个独立分支，
///   Tab 切换走路由而不是 Navigator/IndexedStack；
/// - 页面跳转全部是具名路径，不再传 Bike 对象或 onChanged 回调：
///   详情页由 `:id` 自己从 bikeByIdProvider 取最新数据；
/// - 桌面组件深链 bikeapp://detail/<id> 解析出 id 后 `go('/detail/<id>')`，
///   与列表点击走同一条路径，冷启动/热点击行为一致。
final GoRouter _router = createAppRouter();

/// 路由表工厂：全局 App 用 [_router]，测试可用同一份配置独立建容器，
/// 避免把「测试写死一份路由」造成的漂移。
GoRouter createAppRouter() => GoRouter(
      initialLocation: '/',
      // 桌面组件点击时 Kotlin 把 bikeapp://detail/<id> 作为 intent data 传给
      // MainActivity。Flutter engine 会把它当成 App 的初始路由交给 go_router；
      // 若不拦截，go_router 拿完整 scheme URI 去匹配只有 /detail/:id 的路由表，
      // 直接抛 GoException 显示 404 页。这里在匹配前统一规范化：
      //   bikeapp://detail/<id> → /detail/<id>（与列表点击走同一路由）
      //   bikeapp://<id>        → /detail/<id>（兼容旧格式）
      //   其它 bikeapp:// 异常形式 → 回首页，避免 404 白屏。
      // 注意：context.go('/detail/$id') 来不及纠正初始匹配，必须在路由层拦。
      // 关键：冷启动深链一律先落到首页 '/'，再由 MyApp 首帧后用 push 打开详情。
      // 若在这里直接返回 '/detail/:id'，详情页会成为整棵导航栈的栈底，
      // 返回时没有首页/我的可回——这正是「从组件进 App 后退不出去」的根因。
      redirect: (context, state) {
        if (state.uri.scheme != 'bikeapp') return null;
        // 非法 scheme 一律回首页，避免 404 白屏；详情由首帧后 push 承接。
        return '/';
      },
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              _MainShell(navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, state) => const HomeScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/garage',
                  builder: (context, state) => const ProfileScreen(),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/detail/:id',
          builder: (context, state) => DetailScreen(
            id: state.pathParameters['id'] ?? '',
            action: state.uri.queryParameters['action'],
          ),
        ),
        GoRoute(
          path: '/add-bike',
          builder: (context, state) => const AddBikeScreen(),
        ),
        GoRoute(
          path: '/bike/:id/edit',
          builder: (context, state) =>
              _EditBikeRoute(id: state.pathParameters['id'] ?? ''),
        ),
        GoRoute(
          path: '/stats',
          builder: (context, state) => const StatsScreen(),
        ),
        GoRoute(
          path: '/rides',
          builder: (context, state) => RidesScreen(
            initialBikeId: state.uri.queryParameters['bike'],
          ),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const LookupSettingsScreen(),
        ),
        GoRoute(
          path: '/settings/privacy',
          builder: (context, state) => const PrivacyScreen(),
        ),
      ],
    );

/// 编辑页需要「车库里的当前版本」做表单初值。数据异步就绪前显示 loading，
/// 读不到（比如 id 已失效）给出明确提示，不让表单以空车悄悄打开。
class _EditBikeRoute extends ConsumerWidget {
  final String id;

  const _EditBikeRoute({required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncBike = ref.watch(bikeByIdProvider(id));
    return asyncBike.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('编辑自行车')),
        body: Center(child: Text('读取车辆失败：$e')),
      ),
      data: (bike) {
        if (bike == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('编辑自行车')),
            body: const Center(child: Text('这辆车已不在车库')),
          );
        }
        return AddBikeScreen(initial: bike);
      },
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '自行车车库',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      theme: ThemeData(
        useMaterial3: true,
        // 深色主题：一个亮蓝强调色 + 近纯黑中性 ramp（对齐九号车控页）。
        colorScheme: const ColorScheme.dark(
          primary: AppTheme.primary,
          onPrimary: Colors.white,
          secondary: AppTheme.primary,
          onSecondary: Colors.white,
          surface: AppTheme.surface,
          onSurface: AppTheme.textPrimary,
          surfaceContainerHighest: AppTheme.surfaceAlt,
          outline: AppTheme.border,
          outlineVariant: AppTheme.border,
          error: AppTheme.danger,
        ),
        scaffoldBackgroundColor: AppTheme.bg,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppTheme.bg,
          foregroundColor: AppTheme.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontSize: AppTheme.fsPage,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rCard),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppTheme.surface,
          contentPadding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spaceControl,
              vertical: AppTheme.spaceControl),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.rControl),
            borderSide: const BorderSide(color: AppTheme.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.rControl),
            borderSide: const BorderSide(color: AppTheme.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.rControl),
            borderSide: const BorderSide(color: AppTheme.primary),
          ),
          labelStyle: const TextStyle(
              color: AppTheme.textSecondary, fontSize: AppTheme.fsMeta),
          hintStyle: const TextStyle(
              color: AppTheme.textHint, fontSize: AppTheme.fsMeta),
        ),
        textTheme: const TextTheme(
          titleSmall: TextStyle(
              fontSize: AppTheme.fsTitle,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary),
          bodyLarge:
              TextStyle(fontSize: AppTheme.fsBody, color: AppTheme.textPrimary),
          bodyMedium:
              TextStyle(fontSize: AppTheme.fsMeta, color: AppTheme.textPrimary),
          bodySmall: TextStyle(
              fontSize: AppTheme.fsMeta, color: AppTheme.textSecondary),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppTheme.bg,
          surfaceTintColor: Colors.transparent,
          // 九号是扁平图标 + 标签，无药丸指示器。
          indicatorColor: Colors.transparent,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
                color: states.contains(WidgetState.selected)
                    ? AppTheme.textPrimary
                    : AppTheme.textHint,
                size: 22,
              )),
          labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: AppTheme.fsMeta,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : FontWeight.w400,
              color: states.contains(WidgetState.selected)
                  ? AppTheme.textPrimary
                  : AppTheme.textHint)),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(
                vertical: AppTheme.spaceControl, horizontal: 20),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(
                vertical: AppTheme.spaceControl, horizontal: 20),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.textPrimary,
            side: const BorderSide(color: AppTheme.border),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          ),
        ),
      ),
    );
  }
}

/// 主框架：底部双 Tab 由 StatefulShellRoute 管理，每个分支保留自己的导航栈；
/// 页面刷新完全交给 Riverpod，不再有 ValueKey(_bikeVersion) 或 onBikesChanged 回调。
class _MainShell extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const _MainShell({required this.navigationShell});

  @override
  ConsumerState<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<_MainShell> {
  StreamSubscription<Uri?>? _widgetClicks;

  // 原生侧 MainActivity.onNewIntent 在「普通图标启动」时打这个 channel。
  // 组件深链进详情后按 HOME 再点图标，栈还停在详情；这里重置回 shell 首页。
  static const _navChannel = MethodChannel('com.feige.bikegarage/navigation');

  @override
  void initState() {
    super.initState();
    // 桌面组件 / 通知深链都只在原生端有意义；Web 测试模式整段跳过。
    if (kIsWeb) return;
    _navChannel.setMethodCallHandler((call) async {
      if (call.method == 'resetToHome' && mounted) {
        // go 而非 push：要清掉深链压进来的详情路由，回到首页 tab。
        context.go('/');
      }
    });
    // 桌面组件 / 通知深链：冷启动一律延迟到首帧后跳转。
    // initState 阶段 router / shell 可能还没挂载完，此刻 context.go 会抛异常；
    // 之前组件走 initState 直接 go、通知走 postFrame，行为不一致且组件那条易崩。
    _widgetClicks = HomeWidget.widgetClicked.listen(_handleWidgetUri);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // 通知 payload 的读取已在 main() 里并发发起，这里只 await 结果；
      // 组件冷启动深链同样异步读取。两者都不再串行堵住首帧。
      final noticePayload = await _pendingNotificationBikeId;
      final noticeId = parseNotificationBikeId(noticePayload);
      _pendingNotificationBikeId = null;
      String? widgetId;
      String? widgetAction;
      try {
        // 读原生 intent data（不受 go_router redirect 影响，仍是完整 scheme URI），
        // 顺带把圆钮的 action=ride/service 一起取出，push 时拼回路由。
        final uri = await HomeWidget.initiallyLaunchedFromHomeWidget();
        widgetId = parseWidgetDeepLinkId(uri);
        final action = uri?.queryParameters['action'];
        if (action == 'ride' || action == 'service') widgetAction = action;
      } catch (_) {}
      // 只有带 id 才跳详情；普通点击 App 图标（uri 为 null）停在首页。
      _goToDetail(widgetId ?? noticeId, action: widgetAction);
    });
  }

  @override
  void dispose() {
    _navChannel.setMethodCallHandler(null);
    _widgetClicks?.cancel();
    super.dispose();
  }

  /// 所有深链跳转的唯一收口。一律用 push 保留 shell 导航栈——详情页是
  /// shell 之外的独立路由，go 会清空栈让详情成为栈底，返回时回不到首页/我的。
  /// 同样要 mounted + try/catch，避免冷启动竞态或路由未就绪时抛异常导致闪退。
  void _goToDetail(String? id, {String? action}) {
    if (id == null || !mounted) return;
    try {
      if (action == 'ride' || action == 'service') {
        context.push('/detail/$id?action=$action');
      } else {
        context.push('/detail/$id');
      }
    } catch (_) {}
  }

  /// 运行中点击组件：widgetClicked 事件，解析 id 与 action 后走统一收口。
  void _handleWidgetUri(Uri? uri) {
    if (uri == null) return;
    final action = uri.queryParameters['action'];
    _goToDetail(
      parseWidgetDeepLinkId(uri),
      action: (action == 'ride' || action == 'service') ? action : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: widget.navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (i) => widget.navigationShell.goBranch(
          i,
          initialLocation: i == widget.navigationShell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: '首页',
          ),
          NavigationDestination(
            // 自行车，不是汽车：车库页的图标必须是这个产品自己的东西
            icon: Icon(Icons.directions_bike_outlined),
            label: '我的车库',
          ),
        ],
      ),
    );
  }
}
