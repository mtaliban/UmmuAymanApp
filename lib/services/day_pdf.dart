import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../utils/format.dart';

/// PDF YA MAUZO YA SIKU (M14) — mtindo ule ule wa ripoti (`report_pdf.dart`):
/// kichwa chenye mstari wa bluu · visanduku 4 · vichwa vya sehemu vya bluu ·
/// jedwali lenye safu ya # · MAHESABU · mguu "Imetolewa … Ukurasa x / y".
final _blue = PdfColor.fromHex('#0369A1');
final _text = PdfColor.fromHex('#111827');
final _grey = PdfColor.fromHex('#6B7280');
final _grey2 = PdfColor.fromHex('#333333');
final _boxLine = PdfColor.fromHex('#D9DEE3');
final _rowLine = PdfColor.fromHex('#E3E6EA');

const _months = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ago', 'Sep', 'Okt', 'Nov', 'Des'];

late pw.Font _reg, _bold, _xbold;

Future<void> _fonts() async {
  Future<pw.Font> f(String p) async => pw.Font.ttf(await rootBundle.load(p));
  _reg = await f('assets/fonts/Inter-Regular.ttf');
  _bold = await f('assets/fonts/Inter-Bold.ttf');
  _xbold = await f('assets/fonts/Inter-ExtraBold.ttf');
}

pw.TextStyle _st(double size, {pw.Font? font, PdfColor? color, double spacing = 0}) =>
    pw.TextStyle(font: font ?? _reg, fontSize: size, color: color ?? _text, letterSpacing: spacing);

String _neg(int v) => v == 0 ? '0' : '-${money(v)}';

/// Kichwa cha ukurasa: jina la duka (bluu) · mawasiliano, kulia "MAUZO YA SIKU".
pw.Widget _header(DailySheet d, Shop shop) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 12),
      decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _blue, width: 1.5))),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(shop.name.toUpperCase(), style: _st(18, font: _xbold, color: _blue, spacing: .2)),
            pw.SizedBox(height: 3),
            pw.Text('${shop.phone} · ${shop.email}', style: _st(9, color: _grey)),
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('MAUZO YA SIKU', style: _st(12, font: _xbold, spacing: .6)),
          pw.SizedBox(height: 3),
          pw.Text(dateLong(d.date), style: _st(9, color: _grey)),
        ]),
      ]),
    );

/// Visanduku 4: MAUZO · MTAJI · GHARAMA · FAIDA HALISI.
pw.Widget _kpi(Summary s) {
  pw.Widget cell(String l, int v, {bool first = false, bool blueV = false}) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: first
              ? null
              : pw.BoxDecoration(border: pw.Border(left: pw.BorderSide(color: _boxLine, width: 1))),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(l, style: _st(8.5, font: _bold, color: _grey2, spacing: .8)),
            pw.SizedBox(height: 3),
            pw.Text(money(v), style: _st(14, font: _bold, color: blueV ? _blue : _text)),
          ]),
        ),
      );
  return pw.Container(
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _boxLine, width: 1),
      borderRadius: pw.BorderRadius.circular(5),
    ),
    child: pw.Row(children: [
      cell('MAUZO', s.sales, first: true),
      cell('MTAJI', s.capital),
      cell('GHARAMA', s.expenses),
      cell('FAIDA HALISI', s.net, blueV: true),
    ]),
  );
}

/// Kichwa cha sehemu: mstatili wa bluu wenye jina jeupe.
pw.Widget _title(String t) => pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 6, bottom: 6),
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: pw.BoxDecoration(color: _blue, borderRadius: pw.BorderRadius.circular(3)),
      child: pw.Text(t, style: _st(10.5, font: _xbold, color: PdfColors.white, spacing: 1)),
    );

/// Jedwali la sehemu: safu ya #, vichwa vidogo vya bluu, mistari myembamba,
/// na mstari mweusi juu/chini ya jumla. Safu ya mwisho ni bluu na nzito.
List<pw.Widget> _section(
  String title, {
  required List<String> head,
  required List<double?> widths,
  required List<List<String>> rows,
  List<String>? total,
  bool keepTogether = true,
}) {
  final n = head.length;
  final cw = <int, pw.TableColumnWidth>{0: const pw.FixedColumnWidth(22)};
  for (var i = 0; i < n; i++) {
    cw[i + 1] = widths[i] == null ? const pw.FlexColumnWidth() : pw.FixedColumnWidth(widths[i]!);
  }

  pw.Widget cell(String v, int col, {bool isHead = false, bool isTotal = false}) {
    final left = col <= 1;
    final last = col == n;
    pw.TextStyle style;
    if (isHead) {
      style = _st(7.5, font: _bold, color: _blue, spacing: .5);
    } else if (col == 0) {
      style = _st(8.6, font: _xbold);
    } else if (last && v != '') {
      style = _st(8.6, font: _bold, color: _blue);
    } else if (isTotal) {
      style = _st(8.6, font: _xbold);
    } else {
      style = _st(8.6);
    }
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: 6, vertical: isHead ? 5 : 4.3),
      child: pw.Text(isHead ? v.toUpperCase() : v, style: style, textAlign: left ? pw.TextAlign.left : pw.TextAlign.right),
    );
  }

  final table = pw.Table(
    columnWidths: cw,
    children: [
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _grey2, width: 1.2))),
        children: [cell('#', 0, isHead: true), for (var i = 0; i < n; i++) cell(head[i], i + 1, isHead: true)],
      ),
      for (var r = 0; r < rows.length; r++)
        pw.TableRow(
          decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _rowLine, width: .6))),
          children: [cell('${r + 1}', 0), for (var i = 0; i < n; i++) cell(rows[r][i], i + 1)],
        ),
      if (total != null)
        pw.TableRow(
          decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _grey2, width: 1.2))),
          children: [pw.SizedBox(), for (var i = 0; i < n; i++) cell(total[i], i + 1, isTotal: true)],
        ),
    ],
  );

  final dbl = total == null
      ? pw.Container(height: 0)
      : pw.Column(children: [
          pw.Container(height: .9, color: _grey2),
          pw.SizedBox(height: 1.4),
          pw.Container(height: .9, color: _grey2),
        ]);

  if (keepTogether) {
    return [
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        _title(title),
        table,
        dbl,
        pw.SizedBox(height: 13),
      ]),
    ];
  }
  return [_title(title), table, dbl, pw.SizedBox(height: 13)];
}

Future<Uint8List> dayPdfBytes(DailySheet d, Shop shop) async {
  await _fonts();
  final now = DateTime.now();
  final made = '${now.day} ${_months[now.month - 1]} ${now.year}, '
      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final s = d.totals;
  final all = d.all;

  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(40, 34, 40, 30),
    footer: (c) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _boxLine, width: .6))),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Imetolewa $made', style: _st(7.5, color: _grey)),
        pw.Text('Ukurasa ${c.pageNumber} / ${c.pagesCount}', style: _st(7.5, color: _grey)),
      ]),
    ),
    build: (_) => [
      _header(d, shop),
      pw.SizedBox(height: 14),
      _kpi(s),
      pw.SizedBox(height: 14),
      ..._section(
        'BIDHAA ZILIZOUZWA',
        head: const ['Bidhaa', 'Idadi', 'Mauzo', 'Mtaji', 'Faida'],
        widths: const [null, 44, 72, 72, 72],
        rows: [
          for (final l in all) [l.name, '${l.qty}', money(l.sales), money(l.buying * l.qty), money(l.profit)],
        ],
        total: ['Jumla', '${d.qty}', money(s.sales), money(s.capital), money(s.productProfit)],
        keepTogether: false,
      ),
      if (d.expenses.isNotEmpty)
        ..._section(
          'GHARAMA',
          head: const ['Gharama', 'Kiasi'],
          widths: const [null, 80],
          rows: [
            for (final e in d.expenses) [e.name, money(e.amount)],
          ],
          total: ['Jumla', money(s.expenses)],
        ),
      ..._section(
        'MAHESABU',
        head: const ['Maelezo', 'Kiasi'],
        widths: const [null, 80],
        rows: [
          ['Mauzo', money(s.sales)],
          ['Mtaji wa bidhaa zilizouzwa', _neg(s.capital)],
          ['Faida ya bidhaa', money(s.productProfit)],
          ['Gharama', _neg(s.expenses)],
        ],
        total: ['Faida halisi', money(s.net)],
      ),
      pw.SizedBox(height: 26),
    ],
  ));
  return doc.save();
}

/// Hifadhi faili Mauzo-20-Nov-2026.pdf
Future<File> dayPdfFile(DailySheet d, Shop shop) async {
  final bytes = await dayPdfBytes(d, shop);
  Directory? dir;
  if (Platform.isAndroid) dir = await getExternalStorageDirectory();
  dir ??= await getApplicationDocumentsDirectory();
  final f = File('${dir.path}/Mauzo-${fileDate(iso(d.date))}.pdf');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// Pakua PDF -> inahifadhiwa na kufunguka.
Future<void> downloadDayPdf(DailySheet d, Shop shop) async => OpenFilex.open((await dayPdfFile(d, shop)).path);

/// Shiriki PDF (WhatsApp, Facebook...).
Future<void> shareDayPdf(DailySheet d, Shop shop) async {
  final f = await dayPdfFile(d, shop);
  await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: 'Mauzo ya ${dateLong(d.date)}');
}
