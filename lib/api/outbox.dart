import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'live.dart';

/// Kitendo kimoja cha kuandika kilichosubiri mtandao (Awamu 2).
///
/// [id] ndiyo `client_id` inayotumwa kwa server: server ikipokea ile ile mara
/// mbili, haiingizi mara ya pili (idempotent).
class PendingOp {
  final String id;
  final String method; // 'POST' | 'PATCH' | 'DELETE'
  final String path; // '/daily/2026-11-25/lines'
  final Map<String, dynamic>? body;
  final DateTime at;

  /// Kwa ujumbe wa kosa: "Mauzo ya Pazua hayakuingia — …".
  final String label;

  PendingOp({
    required this.id,
    required this.method,
    required this.path,
    this.body,
    required this.at,
    this.label = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'm': method,
        'p': path,
        'b': body,
        'at': at.toIso8601String(),
        'l': label,
      };

  static PendingOp fromJson(Map<String, dynamic> j) => PendingOp(
        id: '${j['id']}',
        method: '${j['m']}',
        path: '${j['p']}',
        body: j['b'] is Map ? Map<String, dynamic>.from(j['b'] as Map) : null,
        at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
        label: '${j['l'] ?? ''}',
      );
}

/// FOLENI YA MAANDISHI (Awamu 2 ya UMMU-OFFLINE-CACHE).
///
/// - Kila kitendo cha kuandika kinachokosa mtandao kinahifadhiwa kwenye
///   `outbox.json` ndani ya app, kisha kinaonekana papo hapo kwenye ukurasa.
/// - Foleni inatumwa kimoja kimoja, kwa mpangilio, mtandao ukipatikana (na
///   kila app ikifunguka).
/// - Server ikikataa kitendo (mf. siku imehifadhiwa), kitendo kinaondolewa
///   na maneno mekundu yanaonekana mara moja — hakuna kurudia.
/// - Toka (logout) hakufuti foleni: iko tayari itumwe baada ya kuingia tena.
class Outbox {
  Outbox._();

  static final List<PendingOp> _q = [];
  static bool _busy = false;
  static bool _loaded = false;

  /// Idadi ya vitendo vilivyo kwenye foleni — kurasa zinasikiliza.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// Kosa la mwisho la server (maneno mekundu mara moja), au `null`.
  static final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  static List<PendingOp> get ops => List<PendingOp>.unmodifiable(_q);
  static int get length => _q.length;
  static bool get isEmpty => _q.isEmpty;

  static Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}/outbox.json');
  }

  /// Soma foleni iliyohifadhiwa (mara moja, app ikifunguka).
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is List) {
        for (final e in j) {
          if (e is Map) _q.add(PendingOp.fromJson(Map<String, dynamic>.from(e)));
        }
      }
      changes.value++;
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode([for (final o in _q) o.toJson()]));
    } catch (_) {}
  }

  /// `client_id` — herufi 32 za hex (UUID bila package ya ziada).
  static String _newId() {
    final r = Random.secure();
    return List<String>.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Kuweka kitendo kwenye foleni. Kinatumwa mara moja; kikikosa mtandao
  /// kinabaki hapa.
  static Future<PendingOp> add(String method, String path, Map<String, dynamic> body,
      {String label = ''}) async {
    final id = _newId();
    final op = PendingOp(
      id: id,
      method: method,
      path: path,
      body: {...body, 'client_id': id},
      at: DateTime.now(),
      label: label,
    );
    _q.add(op);
    await _save();
    changes.value++;
    unawaited(flush());
    return op;
  }

  /// Maombi ya aina hii yaliyo kwenye foleni (kwa kuonyesha kadi papo hapo).
  static List<Map<String, dynamic>> pendingBodies(String path, {String method = 'POST'}) => [
        for (final o in _q)
          if (o.method == method && o.path == path && o.body != null) o.body!,
      ];

  static bool isPending(String clientId) => _q.any((o) => o.id == clientId);

  /// Kutuma foleni kimoja kimoja. Ikikosa mtandao, inasimama na inabaki
  /// tayari kwa wakati mwingine.
  static Future<void> flush() async {
    if (_busy || _q.isEmpty) return;
    _busy = true;
    var sent = false;
    try {
      while (_q.isNotEmpty) {
        final o = _q.first;
        try {
          await Api.i.raw(o.method, o.path, body: o.body);
          _q.removeAt(0);
          sent = true;
        } on ApiException catch (e) {
          // 0 = hakuna mtandao; 401 = token imeisha → simama, jaribu baadaye.
          if (e.status == 0 || e.status == 401) break;
          // Server imekataa (siku imehifadhiwa, bidhaa imefutwa…): usirudie.
          _q.removeAt(0);
          error.value = o.label.isEmpty ? e.message : '${o.label} hayakuingia — ${e.message}';
          sent = true;
        } catch (_) {
          break;
        }
        await _save();
        changes.value++;
      }
    } finally {
      _busy = false;
      if (sent) {
        await _save();
        changes.value++;
        Live.dataChanged(); // kurasa zilizo hai zipakie data halisi ya server
      }
    }
  }
}
