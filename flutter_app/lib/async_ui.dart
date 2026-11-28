import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 异步状态的渲染判据（全 App 共用，避免各页面各写一份 isLoading 门禁）。
///
/// 背景：写操作会 bump 版本号，所有 `FutureProvider` 随之重算。重算期间
/// `AsyncValue.isLoading` 会变回 true，但**旧值仍然保留**（`hasValue` 为 true，
/// 这是 Riverpod 的 copyWithPrevious 行为，见 test/async_ui_test.dart）。
/// 如果页面用 `isLoading` 做整页门禁，每次保存 / 记账 / 标记保养都会整页
/// 闪一次骨架，并丢失列表滚动位置。
///
/// 因此判据只看「有没有值 / 有没有错」，不看 isLoading：
/// - 还没有任何数据 → 首次加载，显示骨架；
/// - 已有旧值（哪怕正在重算）→ 继续渲染旧值，等新值到了自动替换。

/// 单个 provider 是否仍处于首次加载（无值无错）。
bool isFirstLoad(AsyncValue<Object?> value) =>
    !value.hasValue && !value.hasError;

/// 任一 provider 仍处于首次加载时为 true —— 用于一页依赖多个 provider 的场景：
/// 首屏等数据齐了再画，避免「刚画出来就是空态、下一帧又冒出内容」的抖动；
/// 重算期间所有 provider 都保留旧值，这里恒为 false，页面不再整页刷新。
bool firstLoadPending(Iterable<AsyncValue<Object?>> values) =>
    values.any(isFirstLoad);
