import 'dart:async';

import 'package:flutter/foundation.dart';

/// Hali ya mtandao inayoonekana kwenye kurasa zote.
///
/// - [offline]: muda wa data ya cache inayoonyeshwa kwa sababu mtandao haupo
///   (`null` = hakuna tatizo). Kurasa zinaandika “Bila mtandao · ya saa …”.
/// - [refresh]: data mpya imefika (au mtandao umerudi) — kurasa zinajipakia
///   upya zenyewe.
class Live {
  Live._();
  static final ValueNotifier<DateTime?> offline = ValueNotifier<DateTime?>(null);
  static final StreamController<void> _c = StreamController<void>.broadcast();

  /// Kurasa zinasikiliza: `Live.refresh.listen((_) => _load())`.
  static Stream<void> get refresh => _c.stream;

  static Timer? _t;

  /// Data mpya imefika → kurasa zilizo hai zisasishwe mara moja.
  /// Matukio mengi kwa sekunde moja (mf. prefetch ya kurasa 10) yanakusanywa
  /// kuwa sasisho moja — kurasa hazipakuliwi mara kumi.
  static void dataChanged() {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 250), () {
      if (!_c.isClosed) _c.add(null);
    });
  }
}
