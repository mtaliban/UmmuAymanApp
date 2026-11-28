import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../utils/format.dart'; // money()

/// PDF YA RIPOTI — muundo mpya, mtindo C (UMMU-RIPOTI-PDF-KAMILI.pdf · B2).
///
/// Kichwa (duka · RIPOTI YA SIKU/WIKI/MWEZI/MWAKA) · visanduku 4 · vichwa vya
/// sehemu vya bluu · jedwali lenye safu ya # · MAHESABU · footer "Imetolewa …
/// Ukurasa x / y". Siku = ukurasa 1; Wiki/Mwezi/Mwaka = kurasa 2.
class ReportPdf {
  // ---------- rangi
  static final blue = PdfColor.fromHex('#0369A1');
  static final text = PdfColor.fromHex('#111827');
  static final grey = PdfColor.fromHex('#6B7280');
  static final grey2 = PdfColor.fromHex('#333333');
  static final boxLine = PdfColor.fromHex('#D9DEE3');
  static final rowLine = PdfColor.fromHex('#E3E6EA');

  static const _mw = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ago', 'Sep', 'Okt', 'Nov', 'Des'];
  static const _periodName = {'day': 'SIKU', 'week': 'WIKI', 'month': 'MWEZI', 'year': 'MWAKA'};

  static late pw.Font _reg, _bold, _xbold;

  static Future<void> _fonts() async {
    Future<pw.Font> f(String p) async => pw.Font.ttf(await rootBundle.load(p));
    _reg = await f('assets/fonts/Inter-Regular.ttf');
    _bold = await f('assets/fonts/Inter-Bold.ttf');
    _xbold = await f('assets/fonts/Inter-ExtraBold.ttf');
  }

  static pw.TextStyle _st(double size, {pw.Font? font, PdfColor? color, double spacing = 0}) =>
      pw.TextStyle(font: font ?? _reg, fontSize: size, color: color ?? text, letterSpacing: spacing);

  static String _m(int? v) => v == null ? '—' : money(v);
  static String _neg(int v) => v == 0 ? '0' : '-${money(v)}';

  static String _d(String iso) {
    final d = DateTime.parse(iso);
    return '${d.day} ${_mw[d.month - 1]}';
  }

  // ---------- kujenga PDF
  static Future<pw.Document> build(Report r, Shop shop) async {
    await _fonts();
    final now = DateTime.now();
    final made = '${now.day} ${_mw[now.month - 1]} ${now.year}, '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final s = r.summary;
    final unit = {'week': 'SIKU', 'month': 'WIKI', 'year': 'MWEZI'}[r.period];

    final body = <pw.Widget>[
      _header(r, shop),
      pw.SizedBox(height: 14),
      _kpi(s),
      pw.SizedBox(height: 14),
    ];

    if (r.period == 'day') {
      // BIDHAA ZILIZOUZWA (inaweza kuwa refu: inaendelea ukurasa unaofuata)
      body.addAll(_section(
        'BIDHAA ZILIZOUZWA',
        head: const ['Bidhaa', 'Idadi', 'Mauzo', 'Mtaji', 'Faida'],
        widths: const [null, 44, 72, 72, 72],
        rows: [
          for (final p in r.products)
            [p.name, '${p.qty}', money(p.sales), money(p.capital), money(p.profit)],
        ],
        total: ['Jumla', '${r.totalQty}', money(s.sales), money(s.capital), money(s.productProfit)],
        keepTogether: false,
      ));
      if (r.expenses.isNotEmpty) {
        body.addAll(_section(
          'GHARAMA',
          head: const ['Gharama', 'Kiasi'],
          widths: const [null, 80],
          rows: [
            for (final e in r.expenses) [e.name, money(e.amount)],
          ],
          total: ['Jumla', money(s.expenses)],
        ));
      }
      body.addAll(_mahesabu(s));
    } else {
      body.addAll(_section(
        'MUHTASARI KWA $unit',
        head: const ['Kipindi', 'Mauzo', 'Mtaji', 'Gharama', 'Faida halisi'],
        widths: const [null, 72, 72, 62, 72],
        rows: [
          for (final b in r.bars) [b.name, _m(b.sales), _m(b.capital), _m(b.expenses), _m(b.net)],
        ],
        total: ['Jumla', money(s.sales), money(s.capital), money(s.expenses), money(s.net)],
        keepTogether: false,
      ));
      if (r.period == 'week' && r.expenseList.isNotEmpty) {
        body.addAll(_section(
          'GHARAMA',
          head: const ['Gharama', 'Tarehe', 'Kiasi'],
          widths: const [null, 70, 80],
          rows: [
            for (final e in r.expenseList) [e.name, _d(e.date!), money(e.amount)],
          ],
          total: ['Jumla', '', money(s.expenses)],
          keepTogether: false,
        ));
      }
      if (r.period != 'week' && r.expenseGroups.isNotEmpty) {
        body.addAll(_section(
          'GHARAMA KWA AINA',
          head: const ['Aina ya gharama', 'Mara', 'Kiasi'],
          widths: const [null, 50, 80],
          rows: [
            for (final g in r.expenseGroups) [g.name, '${g.count}', money(g.amount)],
          ],
          total: ['Jumla', '', money(s.expenses)],
        ));
      }
      body.addAll(_mahesabu(s));
      if (r.top.isNotEmpty) {
        body.addAll(_section(
          'ZILIZOUZIKA ZAIDI',
          head: const ['Bidhaa', 'Idadi', 'Faida'],
          widths: const [null, 60, 90],
          boldCol: 1,
          rows: [
            for (final p in r.top) [p.name, '${p.qty}', money(p.profit)],
          ],
        ));
      }
      if (r.low.isNotEmpty) {
        body.addAll(_section(
          'ZILIZOUZWA KIDOGO',
          head: const ['Bidhaa', 'Idadi', 'Faida'],
          widths: const [null, 60, 90],
          boldCol: 1,
          rows: [
            for (final p in r.low) [p.name, '${p.qty}', money(p.profit)],
          ],
        ));
      }
    }

    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 34, 40, 30),
      footer: (c) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 10),
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: boxLine, width: .6)),
        ),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Imetolewa $made', style: _st(7.5, color: grey)),
          pw.Text('Ukurasa ${c.pageNumber} / ${c.pagesCount}', style: _st(7.5, color: grey)),
        ]),
      ),
      build: (c) => body,
    ));
    return doc;
  }

  // ---------- kichwa cha ukurasa
  static pw.Widget _header(Report r, Shop shop) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 12),
        decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: blue, width: 1.5))),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(shop.name.toUpperCase(), style: _st(18, font: _xbold, color: blue, spacing: .2)),
              pw.SizedBox(height: 3),
              pw.Text('${shop.phone} · ${shop.email}', style: _st(9, color: grey)),
            ]),
          ),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('RIPOTI YA ${_periodName[r.period]}', style: _st(12, font: _xbold, spacing: .6)),
            pw.SizedBox(height: 3),
            pw.Text(r.label, style: _st(9, color: grey)),
          ]),
        ]),
      );

  // ---------- visanduku 4
  static pw.Widget _kpi(Summary s) {
    pw.Widget cell(String l, int v, {bool first = false, bool blueV = false}) => pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: first
                ? null
                : pw.BoxDecoration(border: pw.Border(left: pw.BorderSide(color: boxLine, width: 1))),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(l, style: _st(8.5, font: _bold, color: grey2, spacing: .8)),
              pw.SizedBox(height: 3),
              pw.Text(money(v), style: _st(14, font: _bold, color: blueV ? blue : text)),
            ]),
          ),
        );
    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: boxLine, width: 1),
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

  // ---------- kichwa cha sehemu (mtindo C)
  static pw.Widget _title(String t) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(top: 6, bottom: 6),
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: pw.BoxDecoration(color: blue, borderRadius: pw.BorderRadius.circular(3)),
        child: pw.Text(t, style: _st(10.5, font: _xbold, color: PdfColors.white, spacing: 1)),
      );

  // ---------- jedwali
  /// head: vichwa bila '#'; widths: null = safu inayonyooka (ya maandishi).
  /// Safu ya kwanza ya maandishi iko kushoto, nyingine zote kulia.
  /// Safu ya mwisho ni bluu na nzito.
  static List<pw.Widget> _section(
    String title, {
    required List<String> head,
    required List<double?> widths,
    required List<List<String>> rows,
    List<String>? total,
    int? boldCol,
    bool plainLast = false,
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
        style = _st(7.5, font: _bold, color: blue, spacing: .5);
      } else if (col == 0) {
        style = _st(8.6, font: _xbold); // namba 1, 2, 3 — nzito, nyeusi
      } else if (last && v != '' && (!plainLast || isTotal)) {
        style = _st(8.6, font: _bold, color: blue); // safu ya mwisho: bluu
      } else if (isTotal || col == boldCol) {
        style = _st(8.6, font: _xbold); // Jumla / Idadi nzito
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
          decoration: pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: grey2, width: 1.2)),
          ),
          children: [cell('#', 0, isHead: true), for (var i = 0; i < n; i++) cell(head[i], i + 1, isHead: true)],
        ),
        for (var r = 0; r < rows.length; r++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: rowLine, width: .6)),
            ),
            children: [cell('${r + 1}', 0), for (var i = 0; i < n; i++) cell(rows[r][i], i + 1)],
          ),
        if (total != null)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: grey2, width: 1.2)),
            ),
            children: [pw.SizedBox(), for (var i = 0; i < n; i++) cell(total[i], i + 1, isTotal: true)],
          ),
      ],
    );

    final dbl = total == null
        ? pw.Container(height: 0)
        : pw.Column(children: [
            pw.Container(height: .9, color: grey2),
            pw.SizedBox(height: 1.4),
            pw.Container(height: .9, color: grey2),
          ]);

    if (keepTogether) {
      // jedwali fupi: kichwa + jedwali vinahamia ukurasa mmoja pamoja
      return [
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          _title(title),
          table,
          dbl,
          pw.SizedBox(height: 13),
        ]),
      ];
    }
    // jedwali refu: linaweza kuendelea ukurasa unaofuata (vichwa vinarudiwa)
    return [_title(title), table, dbl, pw.SizedBox(height: 13)];
  }

  // ---------- MAHESABU
  static List<pw.Widget> _mahesabu(Summary s) => _section(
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
        plainLast: true,
      );

  // ---------- jina la faili
  static String fileName(Report r) {
    switch (r.period) {
      case 'day':
        final d = DateTime.parse(r.date!);
        return 'Ripoti-siku-${d.day}-${_mw[d.month - 1]}-${d.year}.pdf';
      case 'week':
        final a = DateTime.parse(r.start!);
        final b = a.add(const Duration(days: 6));
        return 'Ripoti-wiki-${a.day}-${b.day}-${_mw[b.month - 1]}-${b.year}.pdf';
      case 'month':
        final a = DateTime.parse(r.start!);
        return 'Ripoti-mwezi-${_mw[a.month - 1]}-${a.year}.pdf';
      default:
        return 'Ripoti-mwaka-${DateTime.parse(r.start!).year}.pdf';
    }
  }

  // ---------- kuhifadhi / kushiriki
  static Future<File> save(Report r, Shop shop) async {
    final doc = await build(r, shop);
    Directory? dir;
    if (Platform.isAndroid) dir = await getExternalStorageDirectory();
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/${fileName(r)}');
    await f.writeAsBytes(await doc.save(), flush: true);
    return f;
  }

  static Future<void> download(Report r, Shop shop) async => OpenFilex.open((await save(r, shop)).path);

  static Future<void> share(Report r, Shop shop) async {
    final f = await save(r, shop);
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')],
        text: 'Ripoti ya ${r.title} — ${r.shortLabel}');
  }
}

/// Pakua PDF ya ripoti -> inahifadhiwa na kufunguka.
Future<void> downloadReportPdf(Report r, Shop shop) => ReportPdf.download(r, shop);

/// Shiriki PDF (WhatsApp, Facebook...).
Future<void> shareReportPdf(Report r, Shop shop) => ReportPdf.share(r, shop);
