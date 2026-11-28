import 'package:flutter/material.dart';

import '../api/live.dart';
import '../theme.dart';
import '../utils/format.dart';

/// Mstari mmoja mdogo wa kijivu chini ya kichwa wakati data inayoonyeshwa ni
/// ya cache: “Bila mtandao · ya saa 14:20”. Mtandao ukirudi unapotea.
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key, this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 0)});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime?>(
        valueListenable: Live.offline,
        builder: (_, at, __) => at == null
            ? const SizedBox.shrink()
            : Padding(
                padding: padding,
                child: Text(
                  'Bila mtandao · ya saa ${hhmm(at)}',
                  style: const TextStyle(fontSize: 12.5, color: C.muted),
                ),
              ),
      );
}
