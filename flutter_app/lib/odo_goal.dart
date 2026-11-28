/// 桌面组件 / 首页 hero 的里程进度（纯 Dart，不依赖 Flutter / 插件，便于单元测试）。
///
/// 这里是全 App **唯一**的进度语义来源：App 内 hero 进度条与 Android 组件
/// ProgressBar 都吃 [odoProgress] 的结果，任何一端都不再自己算百分比。
///
/// 规则：取**严格大于**当前里程的下一个整千公里作为目标（[odoGoal]），
/// 进度 = 本周期（上一个整千 → 目标）已走过的比例，满格即到达目标。
/// - 0 → 目标 1000，进度 0%
/// - 4236 → 目标 5000，起点 4000，进度 23.6%
/// - 4999 → 目标 5000，进度 99.9%
/// - 5000 → 目标 6000，起点 5000，进度 0%（换周期）
///
/// 为什么不用「累计里程 / 目标里程」：那个比例只在 83%~100% 之间来回，
/// 组件上看起来永远是满格，既没信息量也会让「快到 5000」和「刚过 5000」
/// 长得一样。改用本周期比例后，进度条每跨一千公里重置一次，读数才有意义。
library;

/// 里程进度的完整结果：目标、周期起点、周期内比例、剩余里程。
class OdoProgress {
  /// 严格大于当前里程的下一个整千公里。
  final int goal;

  /// 本周期起点 = [goal] - 1000。
  final int cycleStart;

  /// 本周期已走比例，范围 0.0 ~ 1.0。
  final double fraction;

  /// 距目标剩余公里数。
  final int remainingKm;

  const OdoProgress({
    required this.goal,
    required this.cycleStart,
    required this.fraction,
    required this.remainingKm,
  });

  /// 推到 Android 组件的整数百分比（0~100）。
  int get percent => (fraction * 100).round().clamp(0, 100);
}

/// 组件的目标里程（严格大于当前里程的下一个整千公里）。
///
/// 为什么是「严格大于」而不是向上取整 ceil(odo/1000)*1000：
/// 后者在里程恰好是 4000 时目标等于自身，进度条那一瞬间显示满格 100%，
/// 下一公里又掉回 20%，出现一次没有意义的满格 + 回落跳变。
int odoGoal(int odoKm) {
  final km = odoKm < 0 ? 0 : odoKm;
  return (km ~/ 1000 + 1) * 1000;
}

/// 里程进度的单一计算入口（目标 + 百分比 + 剩余）。
OdoProgress odoProgress(int odoKm) {
  final km = odoKm < 0 ? 0 : odoKm;
  final goal = odoGoal(km);
  final cycleStart = goal - 1000;
  return OdoProgress(
    goal: goal,
    cycleStart: cycleStart,
    fraction: ((km - cycleStart) / 1000).clamp(0.0, 1.0),
    remainingKm: goal - km,
  );
}
