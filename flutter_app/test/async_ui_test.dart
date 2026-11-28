import 'package:bike_garage/async_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 守护 U1 修复的前提：Riverpod 重算期间 AsyncValue 保留旧值。
///
/// 这条不变量一旦变化（例如升级 Riverpod 后重算变成「先清空再加载」），
/// 页面用 isFirstLoad 判据就会退回成「整页闪骨架」，所以必须钉住。
class _Rev extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final _revProvider = NotifierProvider<_Rev, int>(_Rev.new);

final _slowProvider = FutureProvider<int>((ref) async {
  ref.watch(_revProvider);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return 42;
});

void main() {
  test('重算期间 isLoading 为 true 但旧值仍在（hasValue 保持 true）', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(_slowProvider, (_, __) {});
    await container.read(_slowProvider.future);
    expect(container.read(_slowProvider).hasValue, isTrue);

    container.read(_revProvider.notifier).bump();
    await Future<void>.delayed(const Duration(milliseconds: 5));

    final state = container.read(_slowProvider);
    expect(state.isLoading, isTrue, reason: '重算应处于 loading 态');
    expect(state.hasValue, isTrue, reason: '重算期间旧值必须保留');
    expect(state.value, 42);
  });

  test('isFirstLoad：只有无值无错才算是首屏加载', () {
    expect(isFirstLoad(const AsyncLoading<int>()), isTrue);
    expect(isFirstLoad(const AsyncData<int>(1)), isFalse);
    expect(
      isFirstLoad(AsyncError<int>(Exception('x'), StackTrace.empty)),
      isFalse,
    );
  });

  test('firstLoadPending：任一 provider 首屏未就绪即阻塞，全有值后放行', () {
    const ready = AsyncData<int>(1);
    const pending = AsyncLoading<int>();
    expect(firstLoadPending([ready, pending]), isTrue);
    expect(firstLoadPending([ready, ready]), isFalse);
    expect(firstLoadPending(const <AsyncValue<Object?>>[]), isFalse);
  });

  test('重算中的 provider 有旧值，不再被判定为首屏阻塞', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(_slowProvider, (_, __) {});
    await container.read(_slowProvider.future);

    container.read(_revProvider.notifier).bump();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final refreshing = container.read(_slowProvider);
    expect(refreshing.isLoading, isTrue,
        reason: '前提：这一帧确实在重算');

    expect(firstLoadPending([refreshing]), isFalse);
  });
}
