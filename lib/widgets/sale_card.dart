import 'package:flutter/material.dart';

import '../theme.dart';
import 'ui.dart';

/// Kadi ya bidhaa: namba yenye duara hafifu · jina · IDADI · SELLING · BUYING · FAIDA.
///
/// Inatumika Mauzo (pamoja na risiti) na Nyumbani — muundo mmoja sehemu zote.
class SaleCard extends StatelessWidget {
  final int? rank;
  final String title;
  final String? tag;
  final List<(String, String)> cols;
  final Color? bg;
  final bool highlight;
  final int? profit;
  final VoidCallback? onTap;

  /// Kubonyeza kwa muda mrefu = kuchagua kwa kufuta kwa wingi.
  final VoidCallback? onLongPress;

  /// Kadi imechaguliwa (hali ya kufuta kwa wingi).
  final bool selected;

  /// Bado haijatumwa server (Awamu 2) — kitone kidogo cha kijivu pembeni ya jina.
  final bool pending;

  /// Nafasi ya chini ya kadi (0 ikiwa imezungukwa na SwipeToDelete).
  final double pad;
  const SaleCard({
    super.key,
    required this.title,
    required this.cols,
    this.rank,
    this.tag,
    this.bg,
    this.highlight = false,
    this.profit,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.pending = false,
    this.pad = 8,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: pad),
      child: Box(
        radius: 12,
        onTap: onTap,
        onLongPress: onLongPress,
        color: highlight || selected ? C.blue3 : bg,
        border: highlight || selected ? C.blue : C.rule,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (selected)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: C.blue, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
                ),
              )
            else if (rank != null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: C.rankBg, shape: BoxShape.circle),
                  child: Text('$rank', style: Txt.rank),
                ),
              ),
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.name),
            ),
            if (pending)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(left: 6, right: 2),
                decoration: const BoxDecoration(color: Color(0xFF9CA3AF), shape: BoxShape.circle),
              ),
            if (tag != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: C.netBg, borderRadius: BorderRadius.circular(6)),
                child: Text(tag!, style: Txt.chip),
              ),
          ]),
          const SizedBox(height: 9),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < cols.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cols[i].$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.label),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      cols[i].$2,
                      maxLines: 1,
                      style: Txt.value.copyWith(
                        color: i != cols.length - 1 ? C.ink : ((profit ?? 0) < 0 ? C.loss : C.profit),
                      ),
                    ),
                  ),
                ]),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}
