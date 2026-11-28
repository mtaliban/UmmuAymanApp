import 'package:flutter/material.dart';

import '../api/api.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'app_icons.dart';

/// N2 — kalenda katikati ya skrini: "Chagua siku", mwezi ‹ Novemba 2026 ›,
/// siku 7 kwa mstari (wiki inaanza Jumapili), kitone kwa siku zenye mauzo.
/// Siku za mbele zimefifia na hazichaguliki. Chini: Leo · Fungua <siku>.
class DayPickerDialog extends StatefulWidget {
  final String selected; // tarehe inayoonekana sasa (YYYY-MM-DD)
  const DayPickerDialog({super.key, required this.selected});

  /// Inarudisha tarehe iliyochaguliwa, au null ukifunga.
  static Future<String?> show(BuildContext context, String selected) => showDialog<String>(
        context: context,
        barrierColor: const Color(0x73111827),
        builder: (_) => DayPickerDialog(selected: selected),
      );

  @override
  State<DayPickerDialog> createState() => _DayPickerState();
}

class _DayPickerState extends State<DayPickerDialog> {
  static const _wd = ['Jpi', 'Jtt', 'Jne', 'Jtn', 'Alh', 'Iju', 'Jmo'];

  late String _sel = widget.selected;
  late DateTime _month = DateTime(DateTime.parse(widget.selected).year, DateTime.parse(widget.selected).month);
  CalendarMonth? _c;
  final _today = todayIso();

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _key => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    final k = _key;
    try {
      final c = await Api.i.calendar(k);
      if (mounted && k == _key) setState(() => _c = c);
    } catch (_) {
      // Bila vitone — kalenda inaendelea kufanya kazi.
    }
  }

  bool get _canNext {
    final t = DateTime.parse(_today);
    return _month.isBefore(DateTime(t.year, t.month));
  }

  /// Hadi miezi 12 nyuma, au zaidi kama server ina data ya nyuma zaidi.
  bool get _canPrev {
    final t = DateTime.parse(_today);
    if (_month.isAfter(DateTime(t.year - 1, t.month))) return true;
    return _c?.hasPrev ?? false;
  }

  void _go(int d) {
    setState(() {
      _month = DateTime(_month.year, _month.month + d);
      _c = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final first = _month;
    final lead = first.weekday % 7; // Jumapili = 0
    final count = DateUtils.getDaysInMonth(first.year, first.month);
    final label = _c?.label ?? monthLabel(first);
    final selDate = DateTime.parse(_sel);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.of(context).size.height * .82),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Kichwa
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Chagua siku', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.text)),
                  SizedBox(height: 2),
                  Text('Siku za nyuma tu', style: TextStyle(fontSize: 12.5, color: C.muted)),
                ]),
              ),
              _sq(AppIcons.x, () => Navigator.pop(context), size: 30, iconSize: 16, fill: true),
            ]),
            const SizedBox(height: 14),
            // Mwezi
            Row(children: [
              _sq(AppIcons.chevronLeft, _canPrev ? () => _go(-1) : null),
              Expanded(
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.text)),
              ),
              _sq(AppIcons.chevronRight, _canNext ? () => _go(1) : null),
            ]),
            const SizedBox(height: 8),
            // Siku za wiki
            Row(children: [
              for (final w in _wd)
                Expanded(
                  child: Center(
                    child: Text(w, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.muted)),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            // Tarehe
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.05,
              children: [
                for (var i = 0; i < lead; i++) const SizedBox(),
                for (var d = 1; d <= count; d++) _day(DateTime(first.year, first.month, d), selDate),
              ],
            ),
            const SizedBox(height: 8),
            // Maelezo
            Row(children: [
              _dot(C.blue),
              const SizedBox(width: 5),
              const Text('ina mauzo', style: TextStyle(fontSize: 12, color: C.muted)),
              const SizedBox(width: 16),
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.blue, width: 1.5)),
              ),
              const SizedBox(width: 5),
              const Text('leo', style: TextStyle(fontSize: 12, color: C.muted)),
            ]),
            const SizedBox(height: 14),
            // Vitufe
            Row(children: [
              Expanded(
                flex: 1,
                child: SizedBox(
                  height: 42,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, _today),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: C.field),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Leo',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.text2)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 42,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _sel),
                    style: FilledButton.styleFrom(
                      backgroundColor: C.blue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      _sel == _today ? 'Fungua leo' : 'Fungua ${dateShortDay(selDate)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _day(DateTime d, DateTime sel) {
    final iso = isoDate(d);
    final future = iso.compareTo(_today) > 0;
    final isToday = iso == _today, isSel = iso == isoDate(sel);
    final has = _c?.days.contains(iso) ?? false;
    return InkWell(
      onTap: future ? null : () => setState(() => _sel = iso),
      customBorder: const CircleBorder(),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSel ? C.blue : null,
            border: isToday && !isSel ? Border.all(color: C.blue, width: 1.5) : null,
          ),
          child: Text(
            '${d.day}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: isSel || isToday ? FontWeight.w700 : FontWeight.w500,
              color: isSel ? Colors.white : future ? C.cardLine : isToday ? C.blue : C.text,
            ),
          ),
        ),
        const SizedBox(height: 2),
        has && !isSel ? _dot(C.blue) : const SizedBox(height: 5),
      ]),
    );
  }

  static Widget _dot(Color c) => Container(width: 5, height: 5, decoration: BoxDecoration(color: c, shape: BoxShape.circle));

  Widget _sq(String svg, VoidCallback? onTap, {double size = 34, double iconSize = 18, bool fill = false}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Opacity(
          opacity: onTap == null ? .35 : 1,
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill ? const Color(0xFFF3F4F6) : null,
              border: fill ? null : Border.all(color: C.cardLine),
              borderRadius: BorderRadius.circular(9),
            ),
            child: AppIcon(svg, size: iconSize, color: C.text),
          ),
        ),
      );
}
