import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../utils/home_bus.dart';
import 'ui.dart';

/// Inafuta baada ya sekunde 5 isipokuwa RUDISHA imebonyezwa.
/// - [hidden] = kilichofichwa kwenye orodha (kinasubiri kufutwa)
/// - [restoredId] = kilichorudishwa (kinawaka bluu hafifu sekunde 2)
mixin UndoDelete<T extends StatefulWidget> on State<T> {
  final Set<String> hidden = {};
  String? undoText, restoredId;
  Timer? _timer;
  Future<void> Function()? _commit;

  /// [api] inaitwa baada ya sekunde 5; [onDone] inapokea jibu la server.
  void softDelete<R>({
    required String id,
    required String text,
    required Future<R> Function() api,
    required void Function(R) onDone,
  }) {
    _commit?.call(); // kilichokuwa kinasubiri → futa sasa hivi
    setState(() {
      hidden.add(id);
      undoText = text;
    });
    late Future<void> Function() c;
    c = () async {
      _timer?.cancel();
      if (_commit == c) _commit = null;
      try {
        final r = await api();
        if (!mounted) return;
        setState(() {
          onDone(r);
          hidden.remove(id);
        });
        HomeBus.refresh();
      } catch (e) {
        if (!mounted) return;
        setState(() => hidden.remove(id));
        showErrorDialog(context, e is ApiException ? e.message : 'Hakuna mtandao — jaribu tena');
      }
      if (mounted && _commit == null) setState(() => undoText = null);
    };
    _commit = c;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 5), () => c());
  }

  void undo() {
    _timer?.cancel();
    _commit = null;
    final id = hidden.isEmpty ? null : hidden.last;
    setState(() {
      if (id != null) hidden.remove(id);
      undoText = null;
      restoredId = id;
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => restoredId = null);
    });
  }

  /// Ita kwenye dispose() ya ukurasa: ukiondoka → futa kweli.
  void flushDelete() => _commit?.call();

  /// Kibao cheusi cha chini (weka ndani ya Stack ya ukurasa).
  /// [bottom] inaweza kupandishwa juu ya vitufe vingine vya chini.
  Widget undoBar({double bottom = 12}) => undoText == null
      ? const SizedBox.shrink()
      : Positioned(
          left: 12,
          right: 12,
          bottom: bottom,
          child: Material(
            color: const Color(0xFF1F2937),
            elevation: 6,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
              child: Row(children: [
                Expanded(
                  child: Text(undoText!, style: const TextStyle(color: Colors.white, fontSize: 14)),
                ),
                TextButton(
                  onPressed: undo,
                  child: const Text('RUDISHA',
                      style: TextStyle(color: Color(0xFF7DD3FC), fontWeight: FontWeight.w800, letterSpacing: .5)),
                ),
              ]),
            ),
          ),
        );
}
