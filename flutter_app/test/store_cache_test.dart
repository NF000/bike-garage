import 'dart:io';

import 'package:bike_garage/json_file_store.dart';
import 'package:bike_garage/ride_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 数据层 write-through 缓存的契约。
///
/// 背景：写操作 bump garageRevision 后，8 个 FutureProvider 会重算。
/// 没有缓存时每次记账 / 标记保养都要重读全部 JSON 文件。
/// 缓存必须保证：① 读一次后不再读盘；② 写后立即同步；
/// ③ 换目录（测试 / 用户切换）自然 miss，不串数据。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  const channel = MethodChannel('plugins.flutter.io/path_provider');

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('bike_store_cache_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getApplicationSupportDirectory') {
        return docs.path;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await docs.exists()) await docs.delete(recursive: true);
  });

  test('首次读后缓存命中：外部删掉文件仍能读到（证明未读盘）', () async {
    const store = JsonFileStore('cache_probe.json');
    await store.writeRaw('{"v":1}');
    expect(await store.readRaw(), '{"v":1}');

    // 绕过缓存直接删文件；若实现每次都读盘，这里会返回 null
    await File('${docs.path}/cache_probe.json').delete();
    expect(await store.readRaw(), '{"v":1}',
        reason: '已有缓存时不应再读磁盘');
  });

  test('写入后缓存立即同步', () async {
    const store = JsonFileStore('cache_sync.json');
    await store.writeRaw('old');
    await store.readRaw();
    await store.writeRaw('new');
    expect(await store.readRaw(), 'new');
  });

  test('invalidateCache 按文件路径失效，下次重新读盘', () async {
    const store = JsonFileStore('cache_invalidate.json');
    await store.writeRaw('one');
    await store.readRaw();

    // 外部直接改文件，模拟绕过 store 的写入路径
    await File('${docs.path}/cache_invalidate.json').writeAsString('two');
    expect(await store.readRaw(), 'one', reason: '缓存未失效前仍是旧值');
    JsonFileStore.invalidateCache('${docs.path}/cache_invalidate.json');
    expect(await store.readRaw(), 'two');
  });

  test('换目录后缓存不串数据', () async {
    const store = JsonFileStore('cache_dir.json');
    await store.writeRaw('in-dir-a');
    expect(await store.readRaw(), 'in-dir-a');

    final other = await Directory.systemTemp.createTemp('bike_store_cache_b_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => other.path);
    expect(await store.readRaw(), isNull,
        reason: '新目录没有该文件，不能命中旧目录的缓存');
    await other.delete(recursive: true);
  });

  test('RideStore 重算走缓存：删掉磁盘文件后 load 仍返回缓存', () async {
    await RideStore.add('bike_1', 10);
    final first = await RideStore.load();
    expect(first.single.km, 10);

    await File('${docs.path}/ride_log.json').delete();
    final again = await RideStore.load();
    expect(again.length, 1);
    expect(again.single.km, 10);
  });
}
