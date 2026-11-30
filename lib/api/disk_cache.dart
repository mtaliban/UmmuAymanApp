import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Jibu la cache lililohifadhiwa: data + muda ilipohifadhiwa.
class CacheHit {
  /// Jibu lolote la JSON (Map au List).
  final dynamic json;
  final DateTime savedAt;
  CacheHit(this.json, this.savedAt);
}

/// Cache ya diski (mafaili ya JSON ndani ya app) — data ya mwisho ya kila
/// ombi la GET. Inatumika kuonyesha ukurasa papo hapo, hata bila mtandao.
class DiskCache {
  static Directory? _dir;

  static Future<Directory> _d() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    _dir = Directory('${base.path}/api_cache');
    if (!await _dir!.exists()) await _dir!.create(recursive: true);
    return _dir!;
  }

  static String _key(String path) => md5.convert(utf8.encode(path)).toString();

  /// Hifadhi jibu; inarudisha `true` ikiwa data iliyokuwa cached imebadilika
  /// (data mpya imefika kimya kimya) — isipokuwa faili lilikuwa halipo.
  static Future<bool> write(String path, String body) async {
    try {
      final f = File('${(await _d()).path}/${_key(path)}.json');
      var changed = false;
      if (await f.exists()) {
        try {
          final old = jsonDecode(await f.readAsString()) as Map;
          changed = '${old['body']}' != body;
        } catch (_) {}
      }
      await f.writeAsString(jsonEncode({'at': DateTime.now().toIso8601String(), 'body': body}));
      return changed;
    } catch (_) {
      return false;
    }
  }

  static Future<CacheHit?> read(String path) async {
    try {
      final f = File('${(await _d()).path}/${_key(path)}.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map;
      return CacheHit(jsonDecode('${j['body']}'), DateTime.parse('${j['at']}'));
    } catch (_) {
      return null;
    }
  }

  /// Ukitoka (Toka) — futa cache yote ya duka.
  static Future<void> clear() async {
    try {
      final d = await _d();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
    _dir = null;
  }
}
