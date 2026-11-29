import 'package:flutter/material.dart';

import 'app_icons.dart';

/// Kadi inayosukumwa kushoto au kulia kufuta.
///  - Kitufe chekundu #DC2626 (radius 12) kinajitokeza upande uliofungua.
///  - Kina pipa jeupe la 18px; neno "Futa" linaonekana ukisukuma 95px.
///  - Ukisukuma mpaka mwisho, [onDeleted] inaitwa papo hapo.
class SwipeToDelete extends StatefulWidget {
  final Widget child;
  final VoidCallback onDeleted;
  final bool enabled;

  /// Kona za kitufe chekundu (0 kwa safu za jedwali).
  final double radius;
  const SwipeToDelete({
    super.key,
    required this.child,
    required this.onDeleted,
    this.enabled = true,
    this.radius = 12,
  });

  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<SwipeToDelete> {
  static const Color _red = Color(0xFFDC2626);
  static const double _label = 95; // hapa neno "Futa" linaonekana

  double _dx = 0; // chanya = kulia, hasi = kushoto

  void _reset() {
    if (_dx != 0) setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return LayoutBuilder(builder: (context, cons) {
      final end = cons.maxWidth * .6; // "mpaka mwisho"
      final w = _dx.abs();
      final right = _dx >= 0;
      return Stack(children: [
        // Kitufe cha kufuta — kinajitokeza upande uliofunguliwa pekee.
        if (w > 0)
          Positioned.fill(
            child: Align(
              alignment: right ? Alignment.centerLeft : Alignment.centerRight,
              child: SizedBox(
                width: w,
                height: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(widget.radius)),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.radius),
                    child: Row(
                      mainAxisAlignment: right ? MainAxisAlignment.start : MainAxisAlignment.end,
                      children: [
                        if (w >= 44)
                          Padding(
                            padding: EdgeInsets.only(left: right ? 14 : 0, right: right ? 0 : 14),
                            child: const AppIcon(AppIcons.trash, size: 18, color: Colors.white),
                          ),
                        if (w >= _label)
                          Padding(
                            padding: EdgeInsets.only(left: right ? 7 : 0, right: right ? 0 : 7),
                            child: const Text('Futa',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: .2)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(-end, end)),
          onHorizontalDragEnd: (_) {
            final done = _dx.abs() >= end * .95;
            _reset();
            if (done) widget.onDeleted();
          },
          onHorizontalDragCancel: _reset,
          child: Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ),
      ]);
    });
  }
}
