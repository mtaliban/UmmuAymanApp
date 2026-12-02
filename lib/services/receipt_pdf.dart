import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../utils/format.dart'; // money()

/// PDF YA RISITI — muundo mpya (UMMU-RISITI-PDF.pdf · Sehemu B4).
///
/// A4: mstari wa bluu juu/chini · LOGO + jina la duka (kushoto) · RISITI + Na.
/// (kulia) · Mteja/Tarehe/Saa · jedwali la safu 5 (BIDHAA · IDADI · BEI ·
/// PUNGUZO · KIASI) · muhuri wa kijani + Jumla · sahihi mbili.
String _titleCase(String s) => s
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
    .join(' ');

class ReceiptPdf {
  /// Njia ya kuzungumza na Android (MainActivity): kutuma PDF moja kwa moja
  /// kwenye WhatsApp, bila dirisha la kushiriki la simu.
  static const _waChannel = MethodChannel('ummu_ayman/share');

  // ---------- rangi
  static final blue = PdfColor.fromHex('#2F7FD8');
  static final blueSoft = PdfColor.fromHex('#EEF5FD');
  static final rowLine = PdfColor.fromHex('#E3ECF7');
  static final green = PdfColor.fromHex('#15803D');
  static final ink = PdfColor.fromHex('#1E3A8A');
  static final text = PdfColor.fromHex('#111827');
  static final grey = PdfColor.fromHex('#6B7280');
  static final grey2 = PdfColor.fromHex('#374151');
  static final line = PdfColor.fromHex('#E5E7EB');

  static const _months = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ago', 'Sep', 'Okt', 'Nov', 'Des'];

  /// 0763795801 -> +255 763 795 801
  static String _phoneIntl(String p) {
    final d = p.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '';
    final n = d.startsWith('255') ? d : d.startsWith('0') ? '255${d.substring(1)}' : d;
    return n.length == 12
        ? '+${n.substring(0, 3)} ${n.substring(3, 6)} ${n.substring(6, 9)} ${n.substring(9)}'
        : '+$n';
  }

  // ---------- fonts
  static Future<({pw.Font reg, pw.Font semi, pw.Font bold, pw.Font xbold, pw.Font sig})> _assets() async {
    Future<pw.Font> f(String p) async => pw.Font.ttf(await rootBundle.load(p));
    return (
      reg: await f('assets/fonts/Inter-Regular.ttf'),
      semi: await f('assets/fonts/Inter-SemiBold.ttf'),
      bold: await f('assets/fonts/Inter-Bold.ttf'),
      xbold: await f('assets/fonts/Inter-ExtraBold.ttf'),
      sig: await f('assets/fonts/GreatVibes-Regular.ttf'),
    );
  }

  // ---------- kujenga PDF
  static Future<pw.Document> build(Receipt r, {Shop? shop}) async {
    final a = await _assets();
    final s = shop ?? r.shop;
    final shopName = (s?.name.isNotEmpty ?? false) ? s!.name : 'UMMU AYMAN OUTFITS';
    final shopPhone = (s?.phone.isNotEmpty ?? false) ? s!.phone : '0621 340 044';
    final shopEmail = (s?.email.isNotEmpty ?? false) ? s!.email : 'kambilatifah@gmail.com';
    final seller = (s?.signatureName.isNotEmpty ?? false) ? s!.signatureName : 'Ummu Ayman';

    final d = r.createdAt;
    final dateTxt = '${d.day} ${_months[d.month - 1]} ${d.year}';
    final sealDate =
        '${d.day.toString().padLeft(2, '0')}·${d.month.toString().padLeft(2, '0')}·${d.year}';
    final custName = r.customerName.trim().isEmpty ? 'Mteja' : _titleCase(r.customerName);

    pw.TextStyle st(double size, {pw.Font? font, PdfColor? color, double spacing = 0}) =>
        pw.TextStyle(font: font ?? a.reg, fontSize: size, color: color ?? text, letterSpacing: spacing);
    pw.Widget label(String t) => pw.Text(t, style: st(8.5, font: a.bold, color: grey, spacing: 1));

    // Bango la duka — picha KAMILI kama ilivyo (taji, roses, mfuko wa pinki,
    // bidhaa, bei na namba). Ikikosa, PDF inaendelea bila picha.
    final bango = await _assetImage('assets/brand/bango.jpg');

    final doc = pw.Document(theme: pw.ThemeData.withFont(base: a.reg, bold: a.bold));
    doc.addPage(pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(44, 0, 44, 0),
        buildBackground: (ctx) => pw.FullPage(
          ignoreMargins: true,
          child: pw.Column(children: [
            pw.Container(height: 6, color: blue),
            pw.Spacer(),
            pw.Container(height: 6, color: blue),
          ]),
        ),
      ),
      footer: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 18),
        child: pw.Center(child: pw.Text('Asante kwa kununua nasi!', style: st(10.5, font: a.bold))),
      ),
      build: (ctx) => [
        pw.SizedBox(height: 26),
        // ===== Kichwa
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          // Bango la duka PEMBENI (kushoto), limefinywa kwenye kisanduku
          // 132×86 na kukatwa (`cover`, kuanzia juu): sehemu ya chini ya bango
          // haionekani — jina na bidhaa kuu zinaonekana wazi.
          if (bango != null) ...[
            pw.SizedBox(
              width: 132,
              height: 86,
              child: pw.Image(
                bango,
                fit: pw.BoxFit.cover,
                alignment: pw.Alignment.topCenter,
              ),
            ),
            pw.SizedBox(width: 14),
          ],
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(shopName, style: st(15.5, font: a.xbold)),
              pw.SizedBox(height: 4),
              pw.Text(shopPhone, style: st(10, color: grey2)),
              pw.Text(shopEmail, style: st(10, color: grey2)),
            ]),
          ),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('RISITI', style: st(28, font: a.xbold, color: blue, spacing: 2)),
            pw.SizedBox(height: 3),
            pw.RichText(
              text: pw.TextSpan(children: [
                pw.TextSpan(text: 'Na. ', style: st(10.5, color: grey2)),
                pw.TextSpan(text: r.number, style: st(10.5, font: a.bold)),
              ]),
            ),
          ]),
        ]),
        pw.SizedBox(height: 22),
        // ===== Mteja · Tarehe · Saa
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 14),
          decoration: pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: line), bottom: pw.BorderSide(color: line)),
          ),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              flex: 16,
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                label('MTEJA'),
                pw.SizedBox(height: 4),
                pw.Text(custName, style: st(12.5, font: a.bold)),
                if (r.customerAddress.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(r.customerAddress.trim(),
                      style: st(10.5, font: a.semi, color: PdfColor.fromHex('#1F2937'))),
                ],
                if (r.customerPhone.trim().isNotEmpty)
                  pw.Text(_phoneIntl(r.customerPhone), style: st(10.5, font: a.bold)),
              ]),
            ),
            pw.Container(width: 1, height: 70, color: line, margin: const pw.EdgeInsets.only(right: 16)),
            pw.Expanded(
              flex: 10,
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                label('TAREHE'),
                pw.SizedBox(height: 4),
                pw.Text(dateTxt, style: st(10.8, font: a.bold)),
                pw.SizedBox(height: 8),
                label('SAA'),
                pw.SizedBox(height: 3),
                pw.Text(hhmm(d), style: st(10.8, font: a.bold)),
              ]),
            ),
          ]),
        ),
        pw.SizedBox(height: 20),
        // ===== Jedwali + alama hafifu "IMELIPWA" nyuma
        pw.Stack(overflow: pw.Overflow.visible, children: [
          _table(r, a, st),
          pw.Positioned.fill(
            child: pw.Center(
              child: pw.Transform.rotate(
                angle: 14 * math.pi / 180,
                child: pw.Opacity(
                  opacity: .07,
                  child: pw.Text('IMELIPWA', style: st(68, font: a.xbold, color: green, spacing: 6)),
                ),
              ),
            ),
          ),
        ]),
        pw.SizedBox(height: 16),
        // ===== Muhuri + Jumla
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.only(left: 34),
              // Align inalinda muhuri usinyooshwe na Expanded (uderere, si duara).
              child: pw.Align(alignment: pw.Alignment.centerLeft, child: _seal(a, sealDate)),
            ),
          ),
          pw.SizedBox(
            width: 280,
            child: pw.Column(children: [
              _sumRow('Jumla ya idadi', '${r.qty}', a, st),
              _sumRow('Jumla kabla ya punguzo', money(r.gross), a, st),
              if (r.discountTotal > 0) _sumRow('Punguzo', '− ${money(r.discountTotal)}', a, st),
              pw.Container(
                margin: const pw.EdgeInsets.only(top: 6),
                padding: const pw.EdgeInsets.fromLTRB(4, 11, 4, 11),
                decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: text, width: 2))),
                child: pw.Row(children: [
                  pw.Expanded(child: pw.Text('JUMLA ILIYOLIPWA', style: st(13.5, font: a.xbold))),
                  pw.Text('TSh ${money(r.paid)}', style: st(13.5, font: a.xbold, color: blue)),
                ]),
              ),
            ]),
          ),
        ]),
        pw.SizedBox(height: 30),
        // ===== Sahihi
        pw.Row(children: [
          pw.Expanded(child: _signature(seller, 'Sahihi ya muuzaji', a, st)),
          pw.SizedBox(width: 40),
          pw.Expanded(
            child: _signature(
              r.customerName.trim().isEmpty ? '' : _titleCase(r.customerName),
              'Sahihi ya mteja',
              a,
              st,
            ),
          ),
        ]),
      ],
    ));

    // Risiti ni ukurasa mmoja tu — bango liko juu ya risiti, si ukurasa wa pili.
    return doc;
  }

  /// Picha ya asset -> `MemoryImage`. Ikikosekana, inarudi `null` ili PDF
  /// iendelee kutengenezwa bila picha (risiti isishindwe kutumwa).
  /// `offsetInBytes`/`lengthInBytes` ni muhimu: `rootBundle` inaweza kurudisha
  /// mwonekano wa buffer kubwa, na kusoma buffer yote kunaharibu picha.
  static Future<pw.MemoryImage?> _assetImage(String path) async {
    try {
      final bytes = await rootBundle.load(path);
      return pw.MemoryImage(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    } catch (_) {
      return null;
    }
  }

  // ---------- jedwali
  static pw.Widget _table(
    Receipt r,
    dynamic a,
    pw.TextStyle Function(double, {pw.Font? font, PdfColor? color, double spacing}) st,
  ) {
    pw.Widget hc(String t, {pw.TextAlign al = pw.TextAlign.right}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: pw.Text(t, textAlign: al, style: st(9.5, font: a.bold, color: PdfColors.white, spacing: .6)),
        );
    pw.Widget c(String t, {pw.TextAlign al = pw.TextAlign.right, bool bold = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: pw.Text(t, textAlign: al, style: st(bold ? 10.8 : 10.5, font: bold ? a.bold : a.reg)),
        );
    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(),
        1: pw.FixedColumnWidth(52),
        2: pw.FixedColumnWidth(84),
        3: pw.FixedColumnWidth(84),
        4: pw.FixedColumnWidth(94),
      },
      children: [
        pw.TableRow(repeat: true, decoration: pw.BoxDecoration(color: blue), children: [
          hc('BIDHAA', al: pw.TextAlign.left),
          hc('IDADI', al: pw.TextAlign.center),
          hc('BEI (TSh)'),
          hc('PUNGUZO'),
          hc('KIASI (TSh)'),
        ]),
        for (final (i, it) in r.items.indexed)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? blueSoft : PdfColors.white,
              border: pw.Border(bottom: pw.BorderSide(color: rowLine)),
            ),
            verticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: [
              // Namba ya mstari (1, 2, ...) mbele ya bidhaa.
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.SizedBox(width: 16, child: pw.Text('${i + 1}.', style: st(10.2, font: a.bold, color: grey))),
                  pw.Expanded(
                    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                      pw.Text(it.name, style: st(10.8, font: a.bold)),
                      if (it.category.isNotEmpty)
                        pw.Text(it.category, style: st(9, color: PdfColor.fromHex('#4B5563'))),
                    ]),
                  ),
                ]),
              ),
              c('${it.qty}', al: pw.TextAlign.center),
              c(money(it.price)),
              c(it.discount > 0 ? '−${money(it.discountTotal)}' : '—'),
              c(money(it.amount), bold: true),
            ],
          ),
      ],
    );
  }

  static pw.Widget _sumRow(
    String l,
    String v,
    dynamic a,
    pw.TextStyle Function(double, {pw.Font? font, PdfColor? color, double spacing}) st,
  ) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromHex('#EEF0F3'))),
        ),
        child: pw.Row(children: [
          pw.Expanded(child: pw.Text(l, style: st(10.5, color: PdfColor.fromHex('#4B5563')))),
          pw.Text(v, style: st(10.5, font: a.semi)),
        ]),
      );

  // ---------- muhuri wa duara (kijani)
  static pw.Widget _seal(dynamic a, String date) => pw.Transform.rotate(
        angle: 12 * math.pi / 180,
        child: pw.Opacity(
          opacity: .9,
          child: pw.Container(
            width: 112,
            height: 112,
            alignment: pw.Alignment.center,
            decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, border: pw.Border.all(color: green, width: 3)),
            child: pw.Container(
              width: 96,
              height: 96,
              decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, border: pw.Border.all(color: green, width: 1)),
              child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
                pw.Text('UMMU AYMAN',
                    style: pw.TextStyle(font: a.bold, fontSize: 7, color: green, letterSpacing: .8)),
                pw.SizedBox(height: 3),
                pw.Text('IMELIPWA',
                    style: pw.TextStyle(font: a.xbold, fontSize: 15, color: green, letterSpacing: 1)),
                pw.SizedBox(height: 3),
                pw.Text(date, style: pw.TextStyle(font: a.bold, fontSize: 7, color: green)),
              ]),
            ),
          ),
        ),
      );

  // ---------- sahihi (mwandiko)
  static pw.Widget _signature(
    String name,
    String caption,
    dynamic a,
    pw.TextStyle Function(double, {pw.Font? font, PdfColor? color, double spacing}) st,
  ) =>
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Container(
          height: 46,
          alignment: pw.Alignment.bottomLeft,
          padding: const pw.EdgeInsets.only(left: 8, bottom: 2),
          child: name.isEmpty
              ? pw.SizedBox()
              : pw.Transform.rotate(
                  angle: 3 * math.pi / 180,
                  // Jina refu linapunguzwa ili lisivuke mstari na kufunika
                  // maneno “Sahihi ya mteja”.
                  child: pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    child: pw.Text(name, style: pw.TextStyle(font: a.sig, fontSize: 30, color: ink)),
                  ),
                ),
        ),
        pw.Container(height: 1, color: PdfColor.fromHex('#9CA3AF')),
        pw.SizedBox(height: 5),
        pw.Text(caption, style: st(10, color: grey2)),
      ]);

  // ---------- kuhifadhi / kushiriki

  /// Jina la faili: "Risiti-HAMISI-SELEMANI-0009.pdf" — jina la mteja
  /// liwe sehemu ya jina la PDF (herufi kubwa, nafasi ziwe alama ya kistari).
  static String fileName(Receipt r) {
    final n = r.customerName
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return n.isEmpty ? 'Risiti-${r.number}.pdf' : 'Risiti-$n-${r.number}.pdf';
  }

  static Future<File> save(Receipt r, {Shop? shop}) async {
    final doc = await build(r, shop: shop);
    Directory? dir;
    if (Platform.isAndroid) dir = await getExternalStorageDirectory();
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/${fileName(r)}');
    await f.writeAsBytes(await doc.save(), flush: true);
    return f;
  }

  static Future<void> download(Receipt r, {Shop? shop}) async => OpenFilex.open((await save(r, shop: shop)).path);

  static Future<void> share(Receipt r, {Shop? shop}) async {
    final f = await save(r, shop: shop);
    final who = r.customerName.trim().isEmpty ? '' : ' — ${_titleCase(r.customerName)}';
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')],
        text: 'Risiti Na. ${r.number}$who · UMMU AYMAN OUTFITS');
  }

  /// Tuma PDF moja kwa moja kwenye WhatsApp ya mteja (faili, si maandishi).
  /// Inarudi `false` ikiwa WhatsApp haipo kwenye simu (au si Android) —
  /// wakati huo UI inafungua dirisha la kushiriki la simu badala yake.
  static Future<bool> shareToWhatsApp(Receipt r, {Shop? shop}) async {
    if (!Platform.isAndroid) return false;
    final f = await save(r, shop: shop);
    final who = r.customerName.trim().isEmpty ? '' : ' — ${_titleCase(r.customerName)}';
    final ok = await _waChannel.invokeMethod<bool>('whatsappPdf', {
      'path': f.path,
      'phone': waPhone(r.customerPhone),
      'text': 'Risiti Na. ${r.number}$who · UMMU AYMAN OUTFITS',
    });
    return ok ?? false;
  }
}

/// Pakua PDF ya risiti -> inahifadhiwa kisha inafunguka.
Future<void> downloadReceiptPdf(Receipt r, Shop shop) => ReceiptPdf.download(r, shop: shop);

/// Shiriki PDF ya risiti (WhatsApp, Facebook, Gmail...).
Future<void> shareReceiptPdf(Receipt r, Shop shop) => ReceiptPdf.share(r, shop: shop);

/// Tuma PDF ya risiti moja kwa moja kwenye WhatsApp (bila kuchagua app).
/// `false` = WhatsApp haipo; tumia [shareReceiptPdf] badala yake.
Future<bool> sendReceiptPdfToWhatsApp(Receipt r, Shop shop) => ReceiptPdf.shareToWhatsApp(r, shop: shop);
