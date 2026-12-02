import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../utils/format.dart';
import 'brand_mark.dart';

/// RISITI kama HATI (ukurasa mweupe), si picha ya PDF.
///
/// Muundo ni ule ule wa PDF (`services/receipt_pdf.dart`): mstari wa bluu
/// juu/chini · nembo + jina la duka + RISITI/Na. · Mteja/Tarehe/Saa · jedwali
/// la safu 5 · muhuri wa kijani + jumla · sahihi mbili · "Asante kwa kununua
/// nasi!". Kwa kuwa ni widget halisi, hakuna "loading" wala picha inayopungua.
class ReceiptPage extends StatelessWidget {
  final Receipt r;
  final Shop? shop;
  const ReceiptPage(this.r, {super.key, this.shop});

  // ---------- rangi (zile zile za PDF)
  static const _blue = Color(0xFF2F7FD8);
  static const _blueSoft = Color(0xFFEEF5FD);
  static const _rowLine = Color(0xFFE3ECF7);
  static const _green = Color(0xFF15803D);
  static const _ink = Color(0xFF1E3A8A);
  static const _grey = Color(0xFF6B7280);
  static const _grey2 = Color(0xFF374151);
  static const _line = Color(0xFFE5E7EB);
  static const _sub = Color(0xFF4B5563);

  static const _months = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ago', 'Sep', 'Okt', 'Nov', 'Des'];

  /// "hamisi selemani" -> "Hamisi Selemani"
  static String _title(String s) => s
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
      .join(' ');

  /// 0763795801 -> +255 763 795 801
  static String _phoneIntl(String p) {
    final d = p.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '';
    final n = d.startsWith('255') ? d : d.startsWith('0') ? '255${d.substring(1)}' : d;
    return n.length == 12
        ? '+${n.substring(0, 3)} ${n.substring(3, 6)} ${n.substring(6, 9)} ${n.substring(9)}'
        : '+$n';
  }

  @override
  Widget build(BuildContext context) {
    final s = shop ?? r.shop;
    final shopName = (s?.name.isNotEmpty ?? false) ? s!.name : 'UMMU AYMAN OUTFITS';
    final shopPhone = (s?.phone.isNotEmpty ?? false) ? s!.phone : '0621 340 044';
    final shopEmail = (s?.email.isNotEmpty ?? false) ? s!.email : 'kambilatifah@gmail.com';
    final seller = (s?.signatureName.isNotEmpty ?? false) ? s!.signatureName : 'Ummu Ayman';
    final d = r.createdAt;
    final dateTxt = '${d.day} ${_months[d.month - 1]} ${d.year}';
    final sealDate =
        '${d.day.toString().padLeft(2, '0')}·${d.month.toString().padLeft(2, '0')}·${d.year}';
    final custName = r.customerName.trim().isEmpty ? 'Mteja' : _title(r.customerName);

    return Container(
      color: Colors.white,
      child: SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 6, color: _blue),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // ---------- bango la duka — JUULI ya risiti, picha KAMILI kama
              // ilivyo (haikatwi); limefinywa ili risiti ibaki ukurasa mmoja.
              Center(
                child: SizedBox(
                  height: 106,
                  child: BrandBanner(semanticLabel: 'Bango la $shopName'),
                ),
              ),
              const SizedBox(height: 12),
              // ---------- kichwa
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(
                  child: Text(
                    shopName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF111827)),
                  ),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  const Text('RISITI',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _blue, letterSpacing: 2)),
                  const SizedBox(height: 2),
                  Text('Na. ${r.number}',
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _grey2)),
                ]),
              ]),
              const SizedBox(height: 8),
              Text('$shopPhone  ·  $shopEmail',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: _grey2)),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: SizedBox(height: 1, child: ColoredBox(color: _line)),
              ),

              // ---------- mteja · tarehe · saa
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('MTEJA', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: _grey, letterSpacing: 1)),
                    const SizedBox(height: 4),
                    Text(custName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                    if (r.customerAddress.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(r.customerAddress.trim(), style: const TextStyle(fontSize: 10.5, color: _grey2)),
                    ],
                    if (r.customerPhone.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(_phoneIntl(r.customerPhone),
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _grey2)),
                    ],
                  ]),
                ),
                Container(width: 1, height: 64, color: _line, margin: const EdgeInsets.only(right: 16)),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('TAREHE', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: _grey, letterSpacing: 1)),
                  const SizedBox(height: 4),
                  Text(dateTxt, style: const TextStyle(fontSize: 10.8, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                  const SizedBox(height: 8),
                  const Text('SAA', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: _grey, letterSpacing: 1)),
                  const SizedBox(height: 3),
                  Text(hhmm(d), style: const TextStyle(fontSize: 10.8, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                ]),
              ]),
              const SizedBox(height: 18),

              // ---------- jedwali + alama hafifu "IMELIPWA"
              Stack(children: [
                _table(),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: Transform.rotate(
                        angle: 14 * math.pi / 180,
                        child: Opacity(
                          opacity: .07,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('IMELIPWA',
                                style: const TextStyle(
                                    fontSize: 68, fontWeight: FontWeight.w800, color: _green, letterSpacing: 6)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 16),

              // ---------- muhuri + jumla
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(width: 100, child: _seal(sealDate)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(children: [
                    _sumRow('Jumla ya idadi', '${r.qty}'),
                    _sumRow('Jumla kabla ya punguzo', money(r.gross)),
                    if (r.discountTotal > 0) _sumRow('Punguzo', '− ${money(r.discountTotal)}'),
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                      decoration: const BoxDecoration(
                        border: Border(top: BorderSide(color: Color(0xFF111827), width: 2)),
                      ),
                      child: Row(children: [
                        const Expanded(
                          child: Text('JUMLA ILIYOLIPWA',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF111827))),
                        ),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text('TSh ${money(r.paid)}',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _blue)),
                          ),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 26),

              // ---------- sahihi
              Row(children: [
                Expanded(child: _signature(seller, 'Sahihi ya muuzaji')),
                const SizedBox(width: 26),
                Expanded(child: _signature(r.customerName.trim().isEmpty ? '' : custName, 'Sahihi ya mteja')),
              ]),
              const SizedBox(height: 26),
            ]),
          ),
          const Center(
            child: Text('Asante kwa kununua nasi!',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
          ),
          const SizedBox(height: 16),
          Container(height: 6, color: _blue),
        ]),
      ),
    );
  }

  // ---------- jedwali la safu 5
  Widget _table() {
    // Kichwa hakiKatwa: neno lote huonekana (hupunguzwa ukubwa kama linaingia
    // kwa shida), na kipimo "(TSh)" huwa mstari wa pili mdogo.
    Widget th(String t, {TextAlign al = TextAlign.right, int flex = 1, String? unit}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: al == TextAlign.left
                  ? Alignment.centerLeft
                  : al == TextAlign.center
                      ? Alignment.center
                      : Alignment.centerRight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: al == TextAlign.left
                    ? CrossAxisAlignment.start
                    : al == TextAlign.center
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.end,
                children: [
                  Text(t,
                      maxLines: 1,
                      style: const TextStyle(
                          fontSize: 8.5, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: .2)),
                  if (unit != null)
                    Text(unit,
                        maxLines: 1,
                        style: const TextStyle(
                            fontSize: 6.5, fontWeight: FontWeight.w700, color: Color(0xFFD8E9FB), letterSpacing: .2)),
                ],
              ),
            ),
          ),
        );

    Widget cell(String t, {TextAlign al = TextAlign.right, int flex = 1, bool bold = false}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: al == TextAlign.left ? Alignment.centerLeft : Alignment.centerRight,
              child: Text(t,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: bold ? 10.8 : 10.3,
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                      color: const Color(0xFF111827))),
            ),
          ),
        );

    return Column(children: [
      Container(
        color: _blue,
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          th('BIDHAA', al: TextAlign.left, flex: 96),
          th('IDADI', al: TextAlign.center, flex: 26),
          th('BEI', flex: 38, unit: '(TSh)'),
          th('PUNGUZO', flex: 44),
          th('KIASI', flex: 44, unit: '(TSh)'),
        ]),
      ),
      for (final (i, it) in r.items.indexed)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: i.isOdd ? _blueSoft : Colors.white,
            border: const Border(bottom: BorderSide(color: _rowLine)),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              flex: 96,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                // Namba ya mstari (1, 2, ...) mbele ya bidhaa.
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: 16,
                    child: Text('${i + 1}.',
                        style: const TextStyle(fontSize: 10.3, fontWeight: FontWeight.w700, color: _grey)),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(it.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10.8, fontWeight: FontWeight.w700, color: Color(0xFF111827))),
                      if (it.category.isNotEmpty)
                        Text(it.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9, color: _sub)),
                    ]),
                  ),
                ]),
              ),
            ),
            cell('${it.qty}', al: TextAlign.center, flex: 26),
            cell(money(it.price), flex: 38),
            cell(it.discount > 0 ? '−${money(it.discountTotal)}' : '—', flex: 44),
            cell(money(it.amount), flex: 44, bold: true),
          ]),
        ),
    ]);
  }

  // ---------- mstari wa jumla
  Widget _sumRow(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF0F3)))),
        child: Row(children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 10.5, color: _sub)),
          ),
          const SizedBox(width: 8),
          Text(value,
              style: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600, color: Color(0xFF111827))),
        ]),
      );

  // ---------- muhuri wa duara (kijani)
  Widget _seal(String date) => Transform.rotate(
        angle: 12 * math.pi / 180,
        child: Container(
          width: 96,
          height: 96,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _green, width: 2.5),
          ),
          child: Container(
            width: 82,
            height: 82,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _green, width: 1)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Text('UMMU AYMAN',
                  style: TextStyle(fontSize: 6.5, fontWeight: FontWeight.w700, color: _green, letterSpacing: .8)),
              const SizedBox(height: 2),
              const Text('IMELIPWA',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _green, letterSpacing: 1)),
              const SizedBox(height: 2),
              Text(date, style: const TextStyle(fontSize: 6.5, fontWeight: FontWeight.w700, color: _green)),
            ]),
          ),
        ),
      );

  // ---------- sahihi (mwandiko)
  Widget _signature(String name, String caption) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 38,
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.only(left: 8, bottom: 2),
          child: name.isEmpty
              ? const SizedBox.shrink()
              : Transform.rotate(
                  angle: 3 * math.pi / 180,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(name,
                        maxLines: 1,
                        style: const TextStyle(fontFamily: 'GreatVibes', fontSize: 26, color: _ink)),
                  ),
                ),
        ),
        Container(height: 1, color: const Color(0xFF9CA3AF)),
        const SizedBox(height: 5),
        Text(caption, style: const TextStyle(fontSize: 10, color: _grey2)),
      ]);
}
