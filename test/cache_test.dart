import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ummu_ayman/api/disk_cache.dart';
import 'package:ummu_ayman/api/live.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String root;
  _FakePathProvider(this.root);
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('ummu_cache_test');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
  });

  tearDownAll(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('DiskCache: hifadhi, soma, na kujua data imebadilika', () async {
    // Mara ya kwanza: hakuna faili → hakuna haja ya kusasisha ukurasa.
    expect(await DiskCache.write('/home', '{"a":1}'), isFalse);

    final hit = await DiskCache.read('/home');
    expect(hit, isNotNull);
    expect(jsonEncode(hit!.json), '{"a":1}');

    // Data ile ile → hakuna sasisho.
    expect(await DiskCache.write('/home', '{"a":1}'), isFalse);

    // Data mpya → sasisho la kimya kimya.
    expect(await DiskCache.write('/home', '{"a":2}'), isTrue);
    expect(jsonEncode((await DiskCache.read('/home'))!.json), '{"a":2}');

    // Kutoka (logout) hakufuti cache: inabaki kwa ajili ya kuingia tena.
    expect(await DiskCache.read('/home'), isNotNull);

    await DiskCache.clear();
    expect(await DiskCache.read('/home'), isNull);
  });

  test('Live: matukio mengi yanakusanywa kuwa sasisho moja', () async {
    var n = 0;
    final sub = Live.refresh.listen((_) => n++);
    Live.dataChanged();
    Live.dataChanged();
    Live.dataChanged();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(n, 1);
    await sub.cancel();
  });
}
