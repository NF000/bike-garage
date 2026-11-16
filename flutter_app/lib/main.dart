import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import 'bike_store.dart';
import 'local_data.dart';
import 'models.dart';
import 'screens/detail_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart';
import 'theme.dart';
import 'widget_helper.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initHomeWidget();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '自行车车库',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: AppTheme.primary),
        scaffoldBackgroundColor: AppTheme.bg,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppTheme.bg,
          foregroundColor: AppTheme.textPrimary,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rCard),
            side: const BorderSide(color: AppTheme.border),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppTheme.surface,
          contentPadding: const EdgeInsets.symmetric(
              horizontal: 14, vertical: 14),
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
            borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
          ),
          labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
          // hint 是需要读的小字，用 textSecondary 保证对比度达标
          hintStyle: const TextStyle(color: AppTheme.textSecondary),
        ),
        textTheme: const TextTheme(
          titleSmall: TextStyle(
              fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
          bodyLarge: TextStyle(fontSize: 16, color: AppTheme.textPrimary),
          bodyMedium: TextStyle(fontSize: 14, color: AppTheme.textPrimary),
          bodySmall: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.primaryLight,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
                color: states.contains(WidgetState.selected)
                    ? AppTheme.primary
                    : AppTheme.textSecondary,
                size: 24,
              )),
          labelTextStyle: WidgetStateProperty.resolveWith((states) =>
              TextStyle(
                  fontSize: 12,
                  fontWeight: states.contains(WidgetState.selected)
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: states.contains(WidgetState.selected)
                      ? AppTheme.primary
                      : AppTheme.textSecondary)),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rControl)),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
          ),
        ),
      ),
      home: const _MainShell(),
    );
  }
}

/// 主框架：底部双 Tab（首页 / 我的）。
/// [onBikesChanged] 用于在添加/删除车辆后刷新"我的"页面数据。
class _MainShell extends StatefulWidget {
  const _MainShell();

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  int _index = 0;
  int _bikeVersion = 0; // 车库数据版本号，变更时通知各页面刷新

  void _onBikesChanged() => setState(() => _bikeVersion++);

  @override
  void initState() {
    super.initState();
    // 首帧后仅在用户从未设置过桌面组件时，推送默认车（开箱即见）。
    // 否则会把用户在"我的"里选好的组件车覆盖掉。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final current = await getWidgetBikeId();
        if (current == null || current.isEmpty) {
          // 冷启动后离屏渲染画布需要几秒才能就绪，延迟推送更稳
          await Future.delayed(const Duration(seconds: 3));
          await updateBikeWidget(demoBike);
        }
      } catch (_) {}
    });
    // 桌面组件点击深链：冷启动 + 运行中点击两种情况
    _handleInitialWidgetUri();
    HomeWidget.widgetClicked.listen(_handleWidgetUri);
  }

  Future<void> _handleInitialWidgetUri() async {
    try {
      final uri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (uri != null) _handleWidgetUri(uri);
    } catch (_) {}
  }

  /// 解析 bikeapp://detail/<bikeId> 并打开对应详情页。
  /// 优先查"我的车库"（用户编辑过位置/里程的车库版本），
  /// 找不到再回退内置车型目录，保证组件点开的是最新数据。
  Future<void> _handleWidgetUri(Uri? uri) async {
    if (uri == null || !mounted) return;
    final id = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.first
        : (uri.host.isNotEmpty ? uri.host : null);
    // 深链 id 只用于本地匹配，做防御性校验：限长 + 白名单字符集，
    // 避免异常 URI 带来无效查询或意外行为。
    if (id == null || id.isEmpty || id.length > 64 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      return;
    }
    Bike? bike;
    for (final b in await BikeStore.load()) {
      if (b.id == id) {
        bike = b;
        break;
      }
    }
    bike ??= findBikeById(id);
    if (bike != null && mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DetailScreen(bike: bike!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(onBikesChanged: _onBikesChanged),
          ProfileScreen(
            key: ValueKey(_bikeVersion),
            onBikesChanged: _onBikesChanged,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.garage_outlined),
            selectedIcon: Icon(Icons.garage),
            label: '我的车库',
          ),
        ],
      ),
    );
  }
}
