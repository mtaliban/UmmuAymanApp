import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../api/live.dart';
import '../api/outbox.dart';
import '../models/models.dart';
import '../services/day_pdf.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/home_bus.dart';
import '../utils/tab_aware.dart';
import '../widgets/app_icons.dart';
import '../widgets/app_nav.dart';
import '../widgets/day_picker_dialog.dart';
import '../widgets/offline_note.dart';
import '../widgets/sale_card.dart';
import '../widgets/swipe_to_delete.dart';
import '../widgets/table.dart';
import '../widgets/undo_delete.dart';
import '../widgets/ui.dart';
import 'history_screen.dart';
import 'pin_screen.dart';
import 'receipts_screen.dart';

/// MAUZO (M01–M13) — leo na siku ya Historia.
///
/// API: S1 GET /daily/{date} · S0 GET /products/search-list · S2 POST lines ·
/// S3 PATCH lines/{id} · S4 POST expenses · S5 PATCH expenses/{id} ·
/// S7 reopen (siku ya zamani iliyohifadhiwa) · S3b/S5b kufuta mstari/gharama.
/// Kila bidhaa/gharama inaandikwa server mara moja inapoongezwa — hakuna
/// kitufe cha Hifadhi. Kila jibu linachorwa moja kwa moja. Hakuna "nje ya
/// stock", hakuna ukaguzi wa idadi dhidi ya zipo.
class SalesScreen extends StatefulWidget {
  final String? date; // null = leo · "YYYY-MM-DD" = siku ya Historia
  const SalesScreen({super.key, this.date});
  @override
  State<SalesScreen> createState() => _SalesState();
}

enum _Tab { bidhaa, gharama }

class _SalesState extends State<SalesScreen> with WidgetsBindingObserver, UndoDelete implements TabAware {
  final _scroll = ScrollController();
  final _winKey = GlobalKey(), _totKey = GlobalKey(), _expKey = GlobalKey();
  late String _day = widget.date ?? todayIso();
  bool get _isToday => _day == todayIso();

  DailySheet? _d;
  List<Variant> _stock = [];
  Shop? _shop;
  Object? _loadError;
  bool _loading = true;

  bool _open = false, _busy = false, _pdfBusy = false;
  Timer? _midnight;
  StreamSubscription<void>? _live;
  _Tab _tab = _Tab.bidhaa;
  SaleLine? _editLine;
  Expense? _editExp;
  String? _newLineId, _newExpId, _error;

  /// Kosa la foleni ya Awamu 2 (server ilikataa kitendo) — maandishi mekundu.
  String? _outboxError;

  Variant? _sel;

  // ---- kufuta kwa wingi: gandamiza kadi/safu, chagua, kisha futa zote
  bool _selecting = false, _deletingMany = false;
  final Set<String> _picked = {};

  // ---- maendeleo ya kufuta: ngapi zimekwisha, ngapi zote, kinachofutwa sasa
  int _delTotal = 0, _delDone = 0;
  String? _delItem;

  // ---- uandishi wa papo hapo: kadi inaonekana kabla server hajajibu
  final List<SaleLine> _tmpLines = [];
  final List<Expense> _tmpExps = [];
  int _tmpSeq = 0;

  /// Namba ya ombi la mwisho lililowekwa kwenye ukurasa — jibu la zamani
  /// lisije likafuta jibu jipya.
  int _writeSeq = 0, _appliedSeq = 0;

  String _tmpId() => 't:${_tmpSeq++}';
  bool _isTemp(String id) => id.startsWith('t:');

  final _q = TextEditingController();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _buy = TextEditingController();
  final _eName = TextEditingController();
  final _eAmt = TextEditingController();
  final _qF = FocusNode(), _qtyF = FocusNode(), _eF = FocusNode(), _eAmtF = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _scheduleMidnight();
    // Data mpya imefika (cache ilionyeshwa kwanza) → ijipakie.
    _live = Live.refresh.listen((_) {
      if (mounted) _load();
    });
    Outbox.error.addListener(_onQueueError);
    Api.i.shop().then((s) {
      if (mounted) setState(() => _shop = s);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    flushDelete(); // ukiondoka ukurasani → kilichosubiri kufutwa kinafutwa sasa
    WidgetsBinding.instance.removeObserver(this);
    Outbox.error.removeListener(_onQueueError);
    _live?.cancel();
    _midnight?.cancel();
    _scroll.dispose();
    for (final c in [_q, _qty, _price, _buy, _eName, _eAmt]) {
      c.dispose();
    }
    for (final f in [_qF, _qtyF, _eF, _eAmtF]) {
      f.dispose();
    }
    super.dispose();
  }

  /// App ikirudi kutoka background: siku imebadilika? pakia upya.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    if (widget.date == null && _day != todayIso()) {
      _newDay();
      return;
    }
    _load();
    _scheduleMidnight();
  }

  /// Shell imefungua tab ya Mauzo tena: siku ya nyuma inarudi leo.
  @override
  void onTabShown() {
    if (widget.date == null && _day != todayIso()) {
      _newDay();
    } else {
      _load();
    }
  }

  /// Rudi kwenye leo: funga dirisha, ukurasa tupu, pakia upya.
  void _newDay() {
    _close();
    if (!mounted) return;
    setState(() {
      _day = todayIso();
      _d = null;
      _loading = true;
    });
    _load();
    _scheduleMidnight();
  }

  /// Saa 6 usiku (usiku wa manane) -> siku mpya tupu bila kubonyeza kitu.
  void _scheduleMidnight() {
    _midnight?.cancel();
    if (!_isToday) return;
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      if (!mounted) return;
      _close();
      setState(() {
        _day = todayIso();
        _d = null;
        _loading = true;
      });
      _load();
      _scheduleMidnight();
    });
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([Api.i.daySheet(_day), Api.i.searchList()]);
      if (!mounted) return;
      setState(() {
        _d = r[0] as DailySheet;
        _stock = r[1] as List<Variant>;
        _loading = false;
        _loadError = null;
      });
    } on ApiException catch (e) {
      if (e.status == 401) {
        _toPin();
        return;
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  void _toPin() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PinScreen()), (_) => false);
  }

  // ------------------------------------------------------------ hali
  bool get _saved => _d?.savedAt != null;
  bool get _hasLines => (_sheet?.lines.isNotEmpty ?? false) || (_sheet?.receiptLines.isNotEmpty ?? false);
  bool get _hasExp => _sheet?.expenses.isNotEmpty ?? false;
  bool get _filled => !_open && (_hasLines || _hasExp);

  List<Variant> get _matches {
    final q = _q.text.trim().toLowerCase();
    if (q.isEmpty || _sel != null) return [];
    final words = q.split(RegExp(r'\s+'));
    return _stock.where((v) {
      final n = v.name.toLowerCase().split(RegExp(r'\s+'));
      return words.every((w) => n.any((x) => x.startsWith(w)));
    }).take(6).toList();
  }

  bool get _newName => _sel == null && _editLine == null && _q.text.trim().length >= 2 && _matches.isEmpty;

  bool get _canNext {
    if (_busy) return false;
    if (_editExp != null || (_tab == _Tab.gharama && _editLine == null)) {
      return _eName.text.trim().isNotEmpty && parseMoney(_eAmt.text) > 0;
    }
    final q = parseMoney(_qty.text), p = parseMoney(_price.text);
    if (_editLine != null) return q > 0 && p > 0 && _buy.text.trim().isNotEmpty;
    if (_sel != null) return q > 0 && p > 0 && _buy.text.trim().isNotEmpty;
    if (_newName) return q > 0 && p > 0 && _buy.text.trim().isNotEmpty;
    return false;
  }

  // ------------------------------------------------------------ vitendo
  void _openAdd(_Tab tab) {
    setState(() {
      _open = true;
      _tab = tab;
      _editLine = null;
      _editExp = null;
      _sel = null;
      _error = null;
    });
    _focusSoon(tab == _Tab.gharama ? _eF : _qF);
    _keepAbove(target: tab == _Tab.gharama ? _expKey : null);
  }

  /// Kitufe cha +: dirisha dogo “Ongeza” — Andika mwenyewe · Piga picha daftari ·
  /// Chagua picha kwenye simu (D1).
  Future<void> _plus() async {
    final c = await showDialog<String>(
      context: context,
      barrierColor: const Color(0x73111827),
      builder: (_) => const AddChoiceDialog(),
    );
    if (!mounted) return;
    if (c == 'write') await _addProduct();
    if (c == 'scan') await _scan();
    if (c == 'pick') await _scan(gallery: true);
  }

  /// Fomu ya kuandika mwenyewe: inafunguka moja kwa moja kwenye tabo ya Bidhaa.
  /// Siku iliyohifadhiwa inafunguliwa yenyewe (S7) — hakuna kitufe cha Hariri.
  Future<void> _addProduct() async {
    await _ensureOpen();
    if (!mounted || !_openAllowed) return;
    _openAdd(_Tab.bidhaa);
  }

  /// D2–D4: kamera (au picha iliyochaguliwa kwenye simu) → “Inasoma daftari…”
  /// → data inasomwa na kuingizwa kwenye mauzo ya siku.
  Future<void> _scan({bool gallery = false}) async {
    final XFile? x;
    try {
      x = await ImagePicker().pickImage(
        source: gallery ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 78,
      );
    } catch (_) {
      if (mounted) showErrorDialog(context, gallery ? 'Picha hazipatikani kwenye simu' : 'Kamera haipatikani');
      return;
    }
    if (x == null || !mounted) return;
    // Kila picha inayotumwa LAZIMA iwe JPG/PNG na chini ya 6 MB — seva
    // inakataa vinginevyo kwa ujumbe mmoja tu: “Picha si sahihi”.
    final pic = await _uploadable(File(x.path));
    if (pic == null) {
      if (mounted) {
        showErrorDialog(context,
            'Picha hii haisomwi na app.\n\nPiga picha mpya kwa “Piga picha daftari”, au tumia picha ya JPG/PNG.');
      }
      return;
    }
    await _ensureOpen(); // siku iliyohifadhiwa inafunguliwa kwanza (S7)
    if (!mounted) return;
    final err = ValueNotifier<String?>(null);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (_) => ReadingDialog(error: err),
    );
    DailySheet? got;
    String? fail;
    try {
      got = await Api.i.scanNotebook(_day, pic);
    } on ApiException catch (e) {
      fail = e.message;
      // 422: jaribu tena kwa picha iliyopunguzwa/kuwa PNG (mara moja).
      if (e.status == 422 && e.message.toLowerCase().contains('si sahihi')) {
        final alt = await _uploadable(File(x.path), force: true);
        if (alt != null && alt.path != pic.path) {
          try {
            got = await Api.i.scanNotebook(_day, alt);
            fail = null;
          } on ApiException catch (e2) {
            fail = e2.message;
          }
        }
      }
    } catch (_) {
      fail = 'Picha haikusomeka — jaribu nyingine';
    }
    if (!mounted) return;
    if (got != null) {
      Navigator.of(context, rootNavigator: true).pop();
      setState(() => _d = got);
      HomeBus.refresh();
    } else {
      final mb = (await pic.length()) / (1024 * 1024);
      err.value = '${fail ?? 'Picha haikusomeka — jaribu nyingine'}\n(${mb.toStringAsFixed(1)} MB)';
      await Future.delayed(const Duration(seconds: 4));
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// Picha ya kutuma: JPG/PNG chini ya 6 MB. Ile kubwa au isiyojulikana
  /// hupunguzwa hadi 1600px na kuhifadhiwa kama PNG (seva inaisoma daima).
  /// `force` = badilisha hata ikiwa ni JPG/PNG ndogo (jaribio la pili).
  Future<File?> _uploadable(File src, {bool force = false}) async {
    try {
      final size = await src.length();
      if (!force && size <= 5 * 1024 * 1024 && await _isJpegPng(src)) return src;
      final bytes = await src.readAsBytes();
      final dir = await getTemporaryDirectory();
      for (final w in const [1200, 900, 700]) {
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: w);
        final frame = await codec.getNextFrame();
        final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        frame.image.dispose();
        codec.dispose();
        if (data == null) continue;
        final out = File('${dir.path}/daftari-$w-${DateTime.now().millisecondsSinceEpoch}.png');
        await out.writeAsBytes(data.buffer.asUint8List(), flush: true);
        if (await out.length() <= 6 * 1024 * 1024) return out;
        await out.delete();
      }
    } catch (_) {
      // Picha isiyosomwa na kifaa (mf. HEIC) — mwite aipige kwa kamera.
    }
    return null;
  }

  Future<bool> _isJpegPng(File f) async {
    final raf = await f.open();
    try {
      final h = await raf.read(12);
      final jpeg = h.length > 2 && h[0] == 0xFF && h[1] == 0xD8;
      final png = h.length > 7 && h[0] == 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47;
      return jpeg || png;
    } finally {
      await raf.close();
    }
  }

  /// Ukurasa umefunguliwa kwa kurekebisha — hii inazuia kuandika kama
  /// ufunguzi wa siku ulishindikana.
  bool get _openAllowed => !_saved;

  /// Tabo za fomu: kubonyeza neno “Gharama” kunabadilisha fomu ya gharama.
  void _switchTab(_Tab tab) {
    if (_tab == tab || _busy) return;
    setState(() {
      _tab = tab;
      _error = null;
      _editLine = null;
      _editExp = null;
      _sel = null;
      _q.clear();
      _qty.clear();
      _price.clear();
      _buy.clear();
      _eName.clear();
      _eAmt.clear();
    });
    _focusSoon(tab == _Tab.gharama ? _eF : _qF);
  }

  /// Focus baada ya dirisha kujengwa (requestFocus kabla haijulikani haifanyi kazi).
  void _focusSoon(FocusNode f) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) f.requestFocus();
      });

  Future<void> _openEditLine(SaleLine l) async {
    if (l.id.startsWith('p:') || _isTemp(l.id)) return; // bado haijatumwa
    await _ensureOpen();
    if (!mounted || !_openAllowed) return;
    setState(() {
      _open = true;
      _editLine = l;
      _editExp = null;
      _tab = _Tab.bidhaa;
      _error = null;
      _q.text = l.name;
      _qty.text = '${l.qty}';
      _price.text = money(l.selling);
      _buy.text = money(l.buying);
    });
    _focusSoon(_qtyF);
    _keepAbove();
  }

  Future<void> _openEditExp(Expense e) async {
    if (e.id.startsWith('p:') || _isTemp(e.id)) return; // bado haijatumwa
    await _ensureOpen();
    if (!mounted || !_openAllowed) return;
    setState(() {
      _open = true;
      _editExp = e;
      _editLine = null;
      _tab = _Tab.gharama;
      _error = null;
      _eName.text = e.name;
      _eAmt.text = money(e.amount);
    });
    _focusSoon(_eF);
    _keepAbove(target: _expKey);
  }

  /// S3b / S5b — kufuta mstari au gharama: thibitisha kwanza, kisha DELETE.
  Future<void> _deleteEditing() async {
    final l = _editLine, e = _editExp;
    if ((l == null && e == null) || _busy) return;
    final isLine = l != null;
    final name = (l?.name ?? e!.name).trim();
    final ok = await confirmDelete(
      context,
      title: isLine ? 'Futa mauzo haya?' : 'Futa gharama hii?',
      message: isLine
          ? '$name itaondolewa kwenye mauzo ya siku hii; stock yake inarudi.'
          : '$name itaondolewa kwenye gharama za siku hii.',
    );
    if (!ok || !mounted) return;
    final done = await _run(() => isLine ? Api.i.deleteLine(_day, l.id) : Api.i.deleteExpense(_day, e!.id));
    if (done && mounted) _close();
  }

  void _close() {
    setState(() {
      _open = false;
      _sel = null;
      _editLine = null;
      _editExp = null;
      _error = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    for (final c in [_q, _qty, _price, _buy, _eName, _eAmt]) {
      c.clear();
    }
  }

  Future<bool> _run(Future<DailySheet> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await call();
      if (mounted) setState(() => _d = d);
      HomeBus.refresh();
      return true;
    } on ApiException catch (e) {
      if (e.status == 401) {
        _toPin();
        return false;
      }
      if (mounted) setState(() => _error = e.message);
      return false;
    } catch (_) {
      if (mounted) setState(() => _error = 'Hakuna mtandao — jaribu tena');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// DaySheet inayoonyeshwa: ile ya server + yale bado hayajatumwa (Awamu 2)
  /// + yale yanayoonyeshwa papo hapo (`t:`), bila yaliyofichwa kwa kufutwa.
  /// Muhtasari (Hesabu ya leo) unahesabiwa kutoka safu zinazoonekana — hivyo
  /// ukifuta gharama ya mwisho, hesabu zote za chini zinapotea papo hapo.
  DailySheet? get _sheet {
    final d = _d;
    if (d == null) return null;
    final lines = Outbox.pendingBodies('/daily/$_day/lines');
    final exps = Outbox.pendingBodies('/daily/$_day/expenses');
    return DailySheet(
      date: d.date,
      receiptLines: d.receiptLines.where((l) => !hidden.contains(l.id)).toList(),
      lines: [
        ...d.lines.where((l) => !hidden.contains(l.id)),
        for (final b in lines) _pendingLine(b),
        ..._tmpLines,
      ],
      expenses: [
        ...d.expenses.where((e) => !hidden.contains(e.id)),
        for (final b in exps) _pendingExpense(b),
        ..._tmpExps,
      ],
      savedAt: d.savedAt,
    );
  }

  SaleLine _pendingLine(Map<String, dynamic> b) {
    final vid = b['variant_id'] == null ? '' : '${b['variant_id']}';
    Variant? v;
    for (final x in _stock) {
      if (x.id == vid) {
        v = x;
        break;
      }
    }
    final qty = (b['qty'] as num?)?.toInt() ?? 1;
    final selling = (b['selling'] as num?)?.toInt() ?? 0;
    final buying = (b['buying'] as num?)?.toInt() ?? v?.buying ?? selling;
    return SaleLine(
      id: 'p:${b['client_id']}',
      variantId: vid,
      name: '${b['name'] ?? v?.name ?? 'Bidhaa'}',
      qty: qty,
      selling: selling,
      buying: buying,
    );
  }

  Expense _pendingExpense(Map<String, dynamic> b) => Expense(
        id: 'p:${b['client_id']}',
        name: '${b['name']}',
        amount: (b['amount'] as num?)?.toInt() ?? 0,
      );

  /// Server ilikataa kitendo cha foleni — maneno mekundu mara moja.
  void _onQueueError() {
    final m = Outbox.error.value;
    if (m == null || !mounted) return;
    Outbox.error.value = null;
    setState(() => _outboxError = m);
    Future.delayed(const Duration(seconds: 6), () {
      if (mounted) setState(() => _outboxError = null);
    });
  }

  Widget _queueError() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(_outboxError!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
      );

  /// Kuandika kwa server. Kikikosa mtandao, kitendo kinaingia kwenye foleni na
  /// kadi inaonekana papo hapo (Awamu 2).
  /// [quiet] = ombi linaenda nyuma ya pazia: fomu haisubiri (Next inabaki
  /// tayari kwa bidhaa inayofuata).
  Future<({bool ok, bool queued, PendingOp? op, DailySheet? sheet})> _write(
    Future<DailySheet> Function() call,
    String method,
    String path,
    Map<String, dynamic> body,
    String label, {
    bool quiet = false,
  }) async {
    final seq = ++_writeSeq;
    setState(() {
      _error = null;
      if (!quiet) _busy = true;
    });
    try {
      final d = await call();
      if (mounted) {
        setState(() {
          if (seq > _appliedSeq) {
            _appliedSeq = seq;
            _applyServer(d);
          }
        });
      }
      HomeBus.refresh();
      return (ok: true, queued: false, op: null, sheet: d);
    } on ApiException catch (e) {
      if (e.status == 401) {
        _toPin();
        return (ok: false, queued: false, op: null, sheet: null);
      }
      if (e.status != 0) {
        if (mounted) setState(() => _error = e.message);
        return (ok: false, queued: false, op: null, sheet: null);
      }
      final op = await Outbox.add(method, path, body, label: label);
      if (mounted) setState(() {});
      HomeBus.refresh();
      return (ok: false, queued: true, op: op, sheet: null);
    } catch (_) {
      final op = await Outbox.add(method, path, body, label: label);
      if (mounted) setState(() {});
      HomeBus.refresh();
      return (ok: false, queued: true, op: op, sheet: null);
    } finally {
      if (mounted && !quiet) setState(() => _busy = false);
    }
  }

  /// Jibu la server linachukua nafasi ya kile kilichoonyeshwa papo hapo;
  /// kadi za papo hapo zilizokwisha fika server zinaondolewa (zisijirudie).
  void _applyServer(DailySheet d) {
    _tmpLines.removeWhere((o) =>
        d.lines.any((l) => l.name == o.name && l.qty == o.qty && l.selling == o.selling && l.buying == o.buying));
    _tmpExps.removeWhere((o) => d.expenses.any((e) => e.name == o.name && e.amount == o.amount));
    _d = d;
  }

  void _pick(Variant v) {
    setState(() {
      _sel = v;
      _q.text = v.name;
      _price.text = money(v.selling);
      // Buying inajijaza kutoka stock, lakini mtu anaweza kuibadilisha.
      _buy.text = money(v.buying);
    });
    _qtyF.requestFocus();
  }

  Future<void> _next() async {
    if (!_canNext) return;

    // M11 Rekebisha bidhaa -> S3
    if (_editLine != null) {
      final l = _editLine!;
      final q = parseMoney(_qty.text), p = parseMoney(_price.text), b = parseMoney(_buy.text);
      // Kadi inaonyesha namba mpya PAPO HAPO; jibu la server linasahihisha.
      final i = _d?.lines.indexOf(l) ?? -1;
      final before = i < 0 ? null : _d!.lines[i];
      if (i >= 0) {
        setState(() => _d!.lines[i] = SaleLine(
              id: l.id,
              variantId: l.variantId,
              name: l.name,
              qty: q,
              selling: p,
              buying: b,
              receiptNo: l.receiptNo,
              receiptId: l.receiptId,
            ));
      }
      final r = await _write(
        () => Api.i.updateLine(_day, l.id, qty: q, selling: p, buying: b == l.buying ? null : b),
        'PATCH',
        '/daily/$_day/lines/${l.id}',
        {'qty': q, 'selling': p, if (b != l.buying) 'buying': b},
        'Mauzo ya ${l.name}',
      );
      // Ombi halikukubaliwa: rudisha kadi kwenye ya awali.
      if (!r.ok && !r.queued && before != null && mounted) {
        setState(() => _d!.lines[i] = before);
      }
      if (r.ok || r.queued) _close();
      return;
    }

    // Rekebisha gharama -> S5
    if (_editExp != null) {
      final e = _editExp!;
      final nm = _eName.text.trim(), amt = parseMoney(_eAmt.text);
      // Safu inabadilika PAPO HAPO; jibu la server linasahihisha.
      final i = _d?.expenses.indexOf(e) ?? -1;
      final before = i < 0 ? null : _d!.expenses[i];
      if (i >= 0) {
        setState(() => _d!.expenses[i] = Expense(id: e.id, name: nm, amount: amt, extra: e.extra));
      }
      final r = await _write(
        () => Api.i.updateExpense(_day, e.id, name: nm, amount: amt),
        'PATCH',
        '/daily/$_day/expenses/${e.id}',
        {'name': nm, 'amount': amt},
        'Gharama ya $nm',
      );
      if (!r.ok && !r.queued && before != null && mounted) {
        setState(() => _d!.expenses[i] = before);
      }
      if (r.ok || r.queued) _close();
      return;
    }

    // M08–M09 Gharama -> S4 (bila mtandao: foleni)
    if (_tab == _Tab.gharama) {
      final nm = _eName.text.trim(), amt = parseMoney(_eAmt.text);
      // Safu inaonekana PAPO HAPO; fomu inabaki tayari kwa gharama inayofuata.
      final tmp = Expense(id: _tmpId(), name: nm, amount: amt);
      setState(() {
        _tmpExps.add(tmp);
        _newExpId = tmp.id;
        _eName.clear();
        _eAmt.clear();
      });
      _eF.requestFocus();
      _keepAbove(target: _expKey);
      final r = await _write(
        () => Api.i.addExpense(_day, nm, amt),
        'POST',
        '/daily/$_day/expenses',
        {'name': nm, 'amount': amt},
        'Gharama ya $nm',
        quiet: true,
      );
      if (!mounted) return;
      setState(() {
        _tmpExps.removeWhere((t) => t.id == tmp.id);
        if (r.ok) {
          _newExpId = (r.sheet?.expenses.isNotEmpty ?? false) ? r.sheet!.expenses.last.id : null;
        } else if (r.queued) {
          _newExpId = 'p:${r.op!.id}';
        } else {
          _newExpId = null;
        }
      });
      _keepAbove(target: _expKey);
      return;
    }

    // M05 / M07 Bidhaa -> S2 (bila mtandao: foleni)
    final qty = parseMoney(_qty.text), price = parseMoney(_price.text), buy = parseMoney(_buy.text);
    final picked = _sel;
    // Bidhaa ya stock yenye idadi 0 (mf. iliyohifadhiwa kutoka Mauzo) haizuii
    // mauzo: mstari huandikwa kwa jina + bei tu, kama bidhaa ya mkono.
    final vid = (picked != null && picked.qty > 0) ? picked.id : null;
    final changedBuy = vid == null || buy != picked!.buying;
    final name = picked?.name ?? _q.text.trim();
    final buying = changedBuy ? buy : picked.buying;
    // Kadi inaonekana PAPO HAPO; fomu inabaki tayari kwa bidhaa inayofuata.
    final tmp = SaleLine(
      id: _tmpId(),
      variantId: vid ?? '',
      name: name,
      qty: qty,
      selling: price,
      buying: buying,
    );
    setState(() {
      _tmpLines.add(tmp);
      _newLineId = tmp.id;
      _sel = null;
      _q.clear();
      _qty.clear();
      _price.clear();
      _buy.clear();
    });
    _qF.requestFocus();
    _keepAbove();
    final r = await _write(
      () => Api.i.addLine(_day, variantId: vid, name: name, qty: qty, selling: price, buying: changedBuy ? buy : null),
      'POST',
      '/daily/$_day/lines',
      {
        'variant_id': vid,
        if (vid == null) 'name': name,
        'qty': qty,
        'selling': price,
        if (changedBuy) 'buying': buy,
      },
      'Mauzo ya $name',
      quiet: true,
    );
    if (!mounted) return;
    setState(() {
      _tmpLines.removeWhere((t) => t.id == tmp.id);
      if (r.ok) {
        _newLineId = (r.sheet?.lines.isNotEmpty ?? false) ? r.sheet!.lines.last.id : null;
      } else if (r.queued) {
        _newLineId = 'p:${r.op!.id}';
      } else {
        _newLineId = null;
      }
    });
    _keepAbove();
    if (r.ok) {
      // Bidhaa iliyoandikwa kwa mkono: iingizwe kwenye stock (jina + selling +
      // buying) ili ijayo itokee kwenye orodha badala ya kuandikwa tena.
      if (picked == null) await _rememberProduct(name: name, buying: buying, selling: price);
      Api.i.searchList().then((v) {
        if (mounted) setState(() => _stock = v);
      }).catchError((_) {});
    }
  }

  /// Bidhaa iliyoandikwa kwa mkono kwenye Mauzo inaingizwa kwenye stock
  /// (jina + selling + buying) ili mara ijayo ichaguliwe kwenye orodha badala
  /// ya kuandikwa tena. Idadi huwekwa 0 — idadi halisi huongezwa kwenye Stock.
  Future<void> _rememberProduct({required String name, required int buying, required int selling}) async {
    final nm = name.trim();
    if (nm.isEmpty || selling <= 0) return;
    if (_stock.any((v) => v.name.trim().toLowerCase() == nm.toLowerCase())) return;
    try {
      await Api.i.createProduct(
        name: nm,
        hasTypes: false,
        qty: 0,
        buying: buying < 0 ? 0 : buying,
        selling: selling,
      );
    } catch (_) {
      // Stock ni nyongeza — ombi la mauzo limeshafanikiwa, usimzuie mtu.
    }
  }

  /// Siku ya zamani iliyohifadhiwa inafunguliwa yenyewe kabla ya kurekebisha
  /// kuongeza (S7).
  Future<void> _ensureOpen() async {
    if (!_saved) return;
    try {
      final d = await Api.i.reopenDay(_day);
      if (mounted) setState(() => _d = d);
      HomeBus.refresh();
    } on ApiException catch (e) {
      if (e.status == 401) {
        _toPin();
        return;
      }
      if (mounted) showErrorDialog(context, e.message);
    } catch (_) {
      if (mounted) showErrorDialog(context, 'Hakuna mtandao — jaribu tena');
    }
  }

  /// Tarehe ▾ → kalenda (N2); siku iliyochaguliwa inaonekana papo hapo.
  Future<void> _pickDay() async {
    final d = await DayPickerDialog.show(context, _day);
    if (!mounted || d == null || d == _day) return;
    _close();
    setState(() {
      _day = d;
      _d = null;
      _loading = true;
    });
    _load();
    _scheduleMidnight();
  }

  Future<void> _openHistory() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HistoryScreen()));
    if (mounted) _load();
  }

  /// Gusa kadi ya risiti -> ukurasa mzima wa risiti (T09).
  Future<void> _openReceipt(String? id) async {
    if (id == null || id.isEmpty) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(id: id)));
    if (mounted) _load(); // risiti ikighairiwa, siku inabadilika
  }

  // ------------------------------------------------------------ PDF / shiriki
  Future<void> _pdf(Future<void> Function(DailySheet, Shop) run) async {
    final d = _d;
    if (d == null || _pdfBusy) return;
    setState(() => _pdfBusy = true);
    try {
      final shop = _shop ?? await Api.i.shop();
      if (mounted) setState(() => _shop = shop);
      await run(d, shop);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  /// Jumla ikae 10px juu ya dirisha (M05, M07, M09).
  Future<void> _keepAbove({GlobalKey? target}) async {
    await Future.delayed(const Duration(milliseconds: 80));
    if (!mounted || !_scroll.hasClients) return;
    final w = _winKey.currentContext?.findRenderObject() as RenderBox?;
    final t = (target ?? _totKey).currentContext?.findRenderObject() as RenderBox?;
    if (w == null || t == null) return;
    final winTop = w.localToGlobal(Offset.zero).dy;
    final bottom = t.localToGlobal(Offset(0, t.size.height)).dy;
    final to = (_scroll.offset + bottom - (winTop - 10)).clamp(0.0, _scroll.position.maxScrollExtent);
    await _scroll.animateTo(to, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// Kadi za bidhaa kwa mpangilio mmoja: za risiti kwanza, kisha za mkono —
  /// namba inaendelea 1, 2, 3 … kama kwenye muundo. Zote ni mauzo: kila kadi
  /// inafutwa kwa kusukumwa au kwa kugandamizwa (kuchagua), hata ile ya risiti.
  List<Widget> _cards(DailySheet d) {
    final out = <Widget>[];
    var n = 0;
    for (final l in d.receiptLines) {
      if (hidden.contains(l.id)) continue;
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SwipeToDelete(
          enabled: !_open && !_selecting,
          onDeleted: () => _deleteReceiptLine(l),
          child: SaleCard(
            rank: _isToday ? ++n : null,
            title: l.name,
            tag: 'Risiti ${l.receiptNo}',
            bg: _isToday ? C.receiptBg : null,
            profit: l.profit,
            cols: _cols(l),
            pad: 0,
            selecting: _selecting,
            pickNo: _pickNo(l.id),
            selected: _picked.contains(l.id),
            onLongPress: _open ? null : () => _togglePick(l.id),
            onTap: _selecting ? () => _togglePick(l.id) : () => _openReceipt(l.receiptId),
          ),
        ),
      ));
    }
    for (final l in d.lines) {
      if (hidden.contains(l.id)) continue;
      final pending = l.id.startsWith('p:') || _isTemp(l.id);
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        // Kama Stock: sukuma kadi kushoto/kulia → Futa (Kadi haijatumwa
        // server bado, hiyo haisukumwi). Gandamiza → kuchagua.
        child: SwipeToDelete(
          enabled: !_open && !pending && !_selecting,
          onDeleted: () => _deleteLine(l),
          child: SaleCard(
            rank: _isToday ? ++n : null,
            title: l.name,
            profit: l.profit,
            cols: _cols(l),
            pending: pending,
            pad: 0,
            selecting: _selecting,
            pickNo: _pickNo(l.id),
            selected: _picked.contains(l.id),
            highlight: l.id == _newLineId || l.id == _editLine?.id || l.id == restoredId,
            onLongPress: pending || _open ? null : () => _togglePick(l.id),
            onTap: _selecting
                ? (pending ? null : () => _togglePick(l.id))
                : (pending || !_filled ? null : () => _openEditLine(l)),
          ),
        ),
      ));
    }
    return out;
  }

  // ------------------------------------------------------------ namba ya uteuzi

  /// Namba ya kufutwa kwa mpangilio (1, 2, 3 …) kwa kilichochaguliwa.
  int? _pickNo(String id) {
    final i = _picked.toList().indexOf(id);
    return i < 0 ? null : i + 1;
  }

  /// Namba ya uteuzi kwa gharama (`e:<id>` → namba).
  Map<String, int> get _expPickNo {
    final m = <String, int>{};
    var i = 0;
    for (final id in _picked) {
      i++;
      if (id.startsWith('e:')) m[id.substring(2)] = i;
    }
    return m;
  }

  // ------------------------------------------------------------ kufuta kwa wingi

  /// Gandamiza kadi/safu → unaanza kuchagua; gusa tena kuachana nayo.
  void _togglePick(String id) {
    setState(() {
      if (!_selecting) {
        _selecting = true;
        _picked
          ..clear()
          ..add(id);
        return;
      }
      if (!_picked.remove(id)) _picked.add(id);
      if (_picked.isEmpty) _selecting = false;
    });
  }

  void _cancelPick() => setState(() {
        _selecting = false;
        _picked.clear();
      });

  /// Futa zote zilizochaguliwa — MOJA baada ya nyingine, iwe ya mkono au ya
  /// risiti (zote ni mauzo); gharama zinafutwa vile vile.
  Future<void> _deletePicked() async {
    if (_picked.isEmpty || _deletingMany) return;
    final ids = [..._picked];
    final ok = await confirmDelete(
      context,
      title: 'Futa ${ids.length} zilizochaguliwa?',
      message: 'Zitafutwa moja baada ya nyingine; stock ya bidhaa zilizochaguliwa inarudi.',
    );
    if (!ok || !mounted) return;
    // Majina kwa maandishi ya maendeleo ("inafuta nini sasa").
    final names = <String, String>{};
    final sheet = _sheet;
    for (final l in sheet?.lines ?? const <SaleLine>[]) {
      names[l.id] = l.name;
    }
    for (final l in sheet?.receiptLines ?? const <SaleLine>[]) {
      names[l.id] = l.name;
    }
    for (final e in sheet?.expenses ?? const <Expense>[]) {
      names['e:${e.id}'] = e.name;
    }
    setState(() {
      _deletingMany = true;
      _delTotal = ids.length;
      _delDone = 0;
      _delItem = null;
    });
    try {
      if (_saved) await Api.i.reopenDay(_day); // siku iliyohifadhiwa ifunguliwe
      for (final id in ids) {
        if (!mounted) return;
        setState(() => _delItem = names[id]);
        DailySheet? fresh;
        if (id.startsWith('e:')) {
          await Api.i.deleteExpense(_day, id.substring(2));
        } else {
          final rc = _receiptLine(id);
          if (rc != null) {
            await _removeReceiptLine(rc);
          } else {
            fresh = await Api.i.deleteLine(_day, id);
          }
        }
        if (!mounted) return;
        // Kilichofutwa kinatoweka PAPO HAPO kwenye orodha, kisha kinachofuata;
        // mstari wa maendeleo unapanda hadi 100%.
        setState(() {
          if (fresh != null) _applyServer(fresh);
          hidden.add(id.startsWith('e:') ? id.substring(2) : id);
          _picked.remove(id);
          _delDone++;
        });
      }
      HomeBus.refresh();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        _toPin();
        return;
      }
      showError(context, e);
    } catch (_) {
      if (mounted) showErrorDialog(context, 'Hakuna mtandao — jaribu tena');
    } finally {
      if (mounted) {
        // Mstari ubaki hadi 100% mpaka orodha mpya ifike — kisha unatoweka.
        await _load();
        if (mounted) {
          setState(() {
            _deletingMany = false;
            _selecting = false;
            _picked.clear();
            _delTotal = 0;
            _delDone = 0;
            _delItem = null;
            if (_loadError == null) hidden.clear(); // orodha mpya imefika
          });
        }
      }
    }
  }

  /// Mstari wa risiti kwa id yake (mauzo yaliyoingia kutoka risiti).
  SaleLine? _receiptLine(String id) {
    for (final l in _d?.receiptLines ?? const <SaleLine>[]) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Futa mauzo ya risiti: item inaondolewa kwenye risiti yake (stock inarudi).
  /// Ikiwa ni item ya mwisho, risiti yote inafutwa.
  Future<void> _removeReceiptLine(SaleLine l) async {
    final rid = l.receiptId;
    if (rid == null || rid.isEmpty) throw ApiException('Risiti hii haipatikani', 404);
    final r = await Api.i.receipt(rid);
    if (r.items.length <= 1) {
      await Api.i.deleteReceipt(rid);
      return;
    }
    ReceiptItem? hit;
    for (final it in r.items) {
      if (it.name == l.name && it.qty == l.qty && it.price - it.discount == l.selling) {
        hit = it;
        break;
      }
    }
    if (hit == null) throw ApiException('Mstari huu haupatikani kwenye risiti', 404);
    await Api.i.deleteReceiptItem(rid, hit.id);
  }

  /// Kusukuma kadi ya risiti → Futa (kama kadi za mkono); RUDISHA sekunde 5.
  void _deleteReceiptLine(SaleLine l) => softDelete<void>(
        id: l.id,
        text: 'Mauzo ya ${l.name} yamefutwa',
        api: () => _removeReceiptLine(l),
        onDone: (_) => _load(),
      );

  /// Kufuta gharama kwa kusukuma safu yake (kama kadi za mauzo/stock).
  void _deleteExpense(Expense e) => softDelete<DailySheet>(
        id: e.id,
        text: 'Gharama ya ${e.name} imefutwa',
        api: () async {
          if (_saved) await Api.i.reopenDay(_day);
          return Api.i.deleteExpense(_day, e.id);
        },
        onDone: _applyServer,
      );

  /// Kufuta kwa kusukuma kadi (kama Stock): kadi inafichwa papo hapo, kisha
  /// DELETE /daily/{date}/lines/{id} inafuta kabisa. RUDISHA ikiwa bado
  /// ndani ya sekunde 5.
  void _deleteLine(SaleLine l) => softDelete<DailySheet>(
        id: l.id,
        text: 'Mauzo ya ${l.name} yamefutwa',
        api: () async {
          if (_saved) await Api.i.reopenDay(_day); // siku iliyohifadhiwa ifunguliwe
          return Api.i.deleteLine(_day, l.id);
        },
        onDone: _applyServer,
      );

  List<(String, String)> _cols(SaleLine l) => [
        ('IDADI', '${l.qty}'),
        ('SELLING', money(l.selling)),
        ('BUYING', money(l.buying)),
        ('FAIDA', money(l.profit)),
      ];

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final d = _sheet;
    final when = DateTime.parse(_day);
    final title = _isToday ? 'Mauzo ya leo' : 'Mauzo ya ${weekdayName(when)}';

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: pageBar(
        title,
        // Tarehe ni kitufe cha bluu hafifu — gusa ukague siku nyingine.
        subtitleWidget: _dateChip(when),
        // Jina na tarehe kwenye mstari mmoja; vitufe viwili kulia.
        inlineChip: true,
        light: _isToday,
        // Siku ya historia kutoka Historia: kurudi kando ya jina.
        flatBack: widget.date != null,
        // Historia · + — vitufe viwili tu: kamera ipo ndani ya + (piga picha
        // daftari / chagua picha kwenye simu), hivyo haihitajiki juu.
        action: Row(mainAxisSize: MainAxisSize.min, children: [
          if (widget.date == null) ...[
            _IconBtn(svg: AppIcons.history, onTap: _openHistory),
            const SizedBox(width: 8),
          ],
          _IconBtn(icon: Icons.add_rounded, filled: true, onTap: _busy ? null : _plus),
        ]),
      ),
      // Vitendo (Pakua · Shiriki) viko CHINI kabisa kwenye upau wao — havielei
      // juu ya maandishi ya "Hesabu ya leo". Hakuna kitufe cha Hifadhi: kila
      // bidhaa/gharama inaandikwa tayari ilipoongezwa.
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_deletingMany)
          DeleteProgressBar(done: _delDone, total: _delTotal, item: _delItem)
        else if (_selecting)
          _selectBar()
        else if (!_open && (_hasLines || _hasExp))
          _actionBar(),
        if (widget.date != null) const AppNav(index: 1),
      ]),
      body: _loading
          ? const SizedBox.expand()
          : _loadError != null
              ? ErrorView(_loadError!, onRetry: _load)
              : Stack(children: [
                  if (!_hasLines && !_hasExp && !_open)
                    Center(child: _NoSales(_isToday))
                  else
                    ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                      children: [
                        const OfflineNote(padding: EdgeInsets.only(bottom: 10)),
                        if (_outboxError != null) _queueError(),
                        ..._cards(d!),
                        if (_hasLines) _SumCard(key: _totKey, qty: d.qty, sales: d.totals.sales, profit: d.totals.productProfit),
                        // Gharama zilizoandikwa: jedwali lile lile la Nyumbani —
                        // mstari ukigusa unafungua fomu ya kuirekebisha.
                        if (_hasExp)
                          Padding(
                            padding: const EdgeInsets.only(top: 22),
                            child: ExpenseTable(
                              rows: d.expenses,
                              total: d.totals.expenses,
                              totalKey: _expKey,
                              highlight: {_newExpId, _editExp?.id},
                              picked: _picked
                                  .where((x) => x.startsWith('e:'))
                                  .map((x) => x.substring(2))
                                  .toSet(),
                              selecting: _selecting,
                              pickNo: _expPickNo,
                              onTap: _filled && !_selecting ? _openEditExp : null,
                              onLongPress: _open ? null : (e) => _togglePick('e:${e.id}'),
                              onDelete: _filled && !_selecting ? _deleteExpense : null,
                            ),
                          ),
                        if (!_open && (_hasLines || _hasExp)) ...[
                          SectionTitle(_isToday ? 'Hesabu ya leo' : 'Hesabu ya siku'),
                          _StatementCard(
                            sales: d.totals.sales,
                            capital: d.totals.capital,
                            expenses: d.totals.expenses,
                            netLabel: _isToday ? 'Faida halisi ya leo' : 'Faida halisi',
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (_open) const SizedBox(height: 420),
                      ],
                    ),
                  undoBar(),
                  if (_open) _window(),
                ]),
    );
  }

  /// Kitufe cha tarehe: 📅 Jumatano, 25 Nov 2026 ▾ (N1, N3, N6).
  Widget _dateChip(DateTime when) {
    final txt = _isToday ? dateLong(when) : '${when.day} ${monthShort(when)} ${when.year}';
    return InkWell(
      onTap: _open ? null : _pickDay,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 3, 6, 3),
        decoration: BoxDecoration(color: C.blue2, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const AppIcon(AppIcons.calendar, size: 15, color: C.blue),
          const SizedBox(width: 5),
          Flexible(
            child: Text(txt,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.blue)),
          ),
          const SizedBox(width: 2),
          const AppIcon(AppIcons.chevronDown, size: 15, color: C.blue),
        ]),
      ),
    );
  }

  /// Upau wa vitendo — umekaa CHINI (hauelei juu ya maandishi).
  /// Pakua na Shiriki tu: hakuna Hifadhi kwa sababu mauzo yote yanahifadhiwa
  /// papo hapo yanapoingizwa.
  Widget _actionBar() => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          _IconBtn(svg: AppIcons.download, size: 40, onTap: _pdfBusy ? null : () => _pdf(downloadDayPdf)),
          const SizedBox(width: 8),
          _IconBtn(svg: AppIcons.share2, size: 40, onTap: _pdfBusy ? null : () => _pdf(shareDayPdf)),
        ]),
      );

  /// Upau wa uchaguzi: ngapi zimechaguliwa · Ghairi · Futa.
  Widget _selectBar() => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
        child: Row(children: [
          Expanded(
            child: Text('${_picked.length} zimechaguliwa',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.ink)),
          ),
          SmallButton('Ghairi', onTap: _deletingMany ? null : _cancelPick),
          const SizedBox(width: 8),
          SmallButton(
            'Futa',
            color: C.red,
            icon: const AppIcon(AppIcons.trash, size: 15, color: C.red),
            onTap: _picked.isEmpty || _deletingMany ? null : _deletePicked,
          ),
        ]),
      );

  // ------------------------------------------------------------ dirisha (M02–M11)
  Widget _window() {
    final editing = _editLine != null || _editExp != null;
    final expMode = _editExp != null || (!editing && _tab == _Tab.gharama);
    // + inafungua fomu moja kwa moja; ndani yake kuna tabo mbili — Bidhaa na
    // Gharama — hivyo gharama inafikiwa kwa kubonyeza neno lake.
    final Widget header = editing
        ? const Text('Rekebisha', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))
        : Row(children: [
            _tabWord('Bidhaa', _Tab.bidhaa),
            const SizedBox(width: 18),
            _tabWord('Gharama', _Tab.gharama),
          ]);

    // Scaffold yenyewe inapunguza ukurasa kwa urefu wa keyboard, hivyo
    // "bottom: 10" inatosha: fomu inakaa chini juu ya keyboard, sehemu zake
    // zote zinaonekana, na orodha iliyopo nyuma inasogea chini.
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 180),
      left: 12,
      right: 12,
      bottom: 10,
      child: Container(
        key: _winKey,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: C.winBorder),
          boxShadow: const [BoxShadow(color: Color(0x2E111827), blurRadius: 24, offset: Offset(0, 8))],
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: header),
            _closeX(),
          ]),
          const SizedBox(height: 12),
          if (expMode) ...[
            // Jina la gharama peke yake mstari wa kwanza; Kiasi na Next mstari wa pili.
            _labelled(
              'Jina la gharama',
              _WinField(controller: _eName, focus: _eF, onChanged: (_) => setState(() {}), onSubmitted: (_) => _next()),
            ),
            const SizedBox(height: 10),
            _labelled(
              'Kiasi',
              _WinField(
                controller: _eAmt,
                focus: _eAmtF,
                number: true,
                align: TextAlign.center,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _next(),
              ),
            ),
            _nextRow(editing),
          ] else
            _bidhaaForm(editing),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: C.red, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
    );
  }

  /// Neno la tabo ndani ya fomu (aktiv = bluu na mstari chini yake).
  Widget _tabWord(String label, _Tab tab) {
    final on = _tab == tab;
    return InkWell(
      onTap: _busy ? null : () => _switchTab(tab),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 1, 2, 3),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                color: on ? C.blue : C.muted,
              )),
          const SizedBox(height: 3),
          Container(height: 2, width: 30, color: on ? C.blue : Colors.transparent),
        ]),
      ),
    );
  }

  Widget _bidhaaForm(bool editing) {
    final stock = _sel ?? _stockOf(_editLine);
    // Namba zilizoandikwa zisionekane tu kama zimefutwa: fields zikae wazi
    // mara tu mmoja wao akiwa na maandishi (hata jina likigonga bidhaa ya stock).
    final showFields = _sel != null ||
        _newName ||
        _editLine != null ||
        _qty.text.isNotEmpty ||
        _price.text.isNotEmpty ||
        _buy.text.isNotEmpty;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _WinField(
        controller: _q,
        focus: _qF,
        hint: 'Tafuta bidhaa…',
        readOnly: _editLine != null,
        suffix: stock == null ? null : Text('zipo ${stock.qty}', style: const TextStyle(fontSize: 12, color: C.muted)),
        onChanged: (_) => setState(() => _sel = null),
        onSubmitted: (_) {
          if (_matches.isNotEmpty) _pick(_matches.first);
        },
      ),
      if (_matches.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          // Orodha isizidi safu 3 — isisukume fields na Next chini ya dirisha.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 123),
            child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
              for (final v in _matches)
                InkWell(
                  onTap: () => _pick(v),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF1F2F5)))),
                    child: Row(children: [
                      Expanded(child: _bold(v.name, _q.text)),
                      Text('zipo ${v.qty} · ${money(v.selling)}', style: const TextStyle(fontSize: 12, color: C.muted)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      if (showFields) ...[
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 3,
            child: _labelled('Idadi',
                _WinField(controller: _qty, focus: _qtyF, number: true, align: TextAlign.center, onChanged: (_) => setState(() {}))),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: _labelled(
              'Selling',
              _WinField(
                controller: _price,
                number: true,
                align: TextAlign.center,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
        ]),
        _buyingRow(editing),
      ] else
        _nextRow(editing),
    ]);
  }

  /// Mstari wa tatu: Buying (kutoka stock, inaweza kubadilishwa) · Next.
  Widget _buyingRow(bool editing) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 5,
            child: _labelled(
              'Buying',
              _WinField(controller: _buy, number: true, align: TextAlign.center, onChanged: (_) => setState(() {})),
            ),
          ),
          const SizedBox(width: 10),
          if (editing) ...[
            _futaBtn(),
            const SizedBox(width: 8),
          ],
          _NextBtn(label: editing ? 'Hifadhi' : 'Next', onTap: _canNext ? _next : null),
        ]),
      );

  /// Next/Hifadhi chini ya fields, upana wote wa dirisha.
  /// Wakati wa kurekebisha, "Futa" nyekundu inakaa kando yake.
  Widget _nextRow(bool editing) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(children: [
          if (editing) ...[
            _futaBtn(),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: _NextBtn(label: editing ? 'Hifadhi' : 'Next', wide: true, onTap: _canNext ? _next : null),
          ),
        ]),
      );

  Widget _futaBtn() => SmallButton(
        'Futa',
        onTap: _busy ? null : _deleteEditing,
        color: C.red,
        height: 34,
        icon: const AppIcon(AppIcons.trash, size: 15, color: C.red),
      );

  Variant? _stockOf(SaleLine? l) {
    if (l == null || !l.fromStock) return null;
    for (final v in _stock) {
      if (v.id == l.variantId) return v;
    }
    return null;
  }

  Widget _labelled(String label, Widget field) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: C.muted)),
          const SizedBox(height: 4),
          field,
        ],
      );

  Widget _bold(String n, String query) {
    final q = query.trim().toLowerCase();
    final lower = n.toLowerCase();
    if (q.isEmpty || !lower.startsWith(q)) {
      return Text(n, style: const TextStyle(fontSize: 14.5, color: C.text));
    }
    final k = q.length.clamp(0, n.length);
    return Text.rich(TextSpan(style: const TextStyle(fontSize: 14.5, color: C.text), children: [
      TextSpan(text: n.substring(0, k), style: const TextStyle(fontWeight: FontWeight.w800)),
      TextSpan(text: n.substring(k)),
    ]));
  }

  Widget _closeX() => InkWell(
        onTap: _close,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: C.soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.line)),
          child: const Icon(Icons.close_rounded, size: 16, color: C.text),
        ),
      );
}

// ======================================================================= vipande

/// M01 — hakuna mauzo leo
class _NoSales extends StatelessWidget {
  final bool today;
  const _NoSales(this.today);
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: C.blue2, shape: BoxShape.circle),
          child: const Center(child: AppIcon(AppIcons.pencil, size: 28, color: C.text)),
        ),
        const SizedBox(height: 16),
        Text(today ? 'Hakuna mauzo leo' : 'Hakuna mauzo', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ]);
}

/// Muhtasari: kadi moja yenye seli tatu sawa IDADI · MAUZO · FAIDA
class _SumCard extends StatelessWidget {
  final int qty, sales, profit;
  const _SumCard({super.key, required this.qty, required this.sales, required this.profit});

  @override
  Widget build(BuildContext context) {
    final cells = [('IDADI', '$qty', false), ('MAUZO', money(sales), false), ('FAIDA', money(profit), true)];
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.rule)),
      child: Row(children: [
        for (final (i, c) in cells.indexed)
          Expanded(
            child: Container(
              padding: EdgeInsets.fromLTRB(i == 0 ? 14 : 12, 12, 12, 12),
              decoration: BoxDecoration(border: i == 0 ? null : const Border(left: BorderSide(color: C.rule))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.label),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(c.$2, maxLines: 1, style: Txt.stat.copyWith(color: c.$3 ? C.profit : C.ink)),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// HESABU: kadi yenye mistari — Mauzo · Mtaji · Faida ya bidhaa · Gharama · Faida halisi
class _StatementCard extends StatelessWidget {
  final int sales, capital, expenses;
  final String netLabel;
  const _StatementCard({required this.sales, required this.capital, required this.expenses, required this.netLabel});

  @override
  Widget build(BuildContext context) {
    final rows = <(String, int)>[
      ('Mauzo', sales),
      ('Mtaji wa vilivyouzwa', capital),
      ('Faida ya bidhaa', sales - capital),
      ('Gharama', expenses),
      (netLabel, sales - capital - expenses),
    ];
    final last = rows.length - 1;
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.rule)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, r) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: i == last ? C.netBg : null,
              border: i == 0
                  ? null
                  : Border(top: BorderSide(color: i == 2 ? C.ink : C.rule, width: i == 2 ? 1.5 : 1)),
            ),
            child: Row(children: [
              Expanded(
                child: Text(
                  r.$1,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: i == last || i == 2 ? FontWeight.w700 : FontWeight.w600,
                    color: i == last ? C.netInk : C.ink,
                  ),
                ),
              ),
              Text(
                money(r.$2),
                style: TextStyle(
                  fontSize: i == last ? 22 : 17,
                  fontWeight: FontWeight.w700,
                  color: i == last ? C.profit : C.ink,
                  fontFeatures: tabular,
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// Kitufe cha ikoni — mara zote MRABA wenye pembe ndogo (Historia, +, Pakua,
/// Shiriki, Hifadhi). Hakuna vitufe vya duara.
class _IconBtn extends StatelessWidget {
  final String? svg;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool filled;
  final double size;
  const _IconBtn({this.svg, this.icon, this.onTap, this.filled = false, this.size = 38});

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : C.text2;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? C.blue : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: filled ? C.blue : C.faint),
        ),
        child: Center(
          child: svg != null
              ? AppIcon(svg!, size: size * .5, color: fg)
              : Icon(icon, size: size * .55, color: fg),
        ),
      ),
    );
  }
}


class _NextBtn extends StatelessWidget {
  final String label;
  final bool wide;
  final VoidCallback? onTap;
  const _NextBtn({this.label = 'Next', this.wide = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Opacity(
      opacity: on ? 1 : .4,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 34,
          width: wide ? double.infinity : null,
          padding: EdgeInsets.fromLTRB(wide ? 12 : 14, 0, wide ? 8 : 10, 0),
          decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(8)),
          child: Row(
            mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
            Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right_rounded, size: 18, color: Colors.white),
          ]),
        ),
      ),
    );
  }
}

/// Kisanduku cha dirisha: urefu 38, radius 7, mpaka #D1D5DB (bluu 1.5 ukiwa umegusa)
class _WinField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focus;
  final String hint;
  final bool number;
  final bool readOnly;
  final TextAlign align;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  const _WinField({
    required this.controller,
    this.focus,
    this.hint = '',
    this.number = false,
    this.readOnly = false,
    this.align = TextAlign.left,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
  });

  static const double _size = 14.5;

  /// Namba isiyotoshea kisanduku hupunguza fonti yake — hivyo namba yote
  /// inaonekana, badala ya mwanzo wake kufichwa na caret iliyo mwisho.
  double _fitNumber(BuildContext context, double maxWidth, String text) {
    if (text.isEmpty) return _size;
    // 8+8 padding, caret na nafasi ya mpaka — namba isigonge ukingo wa kulia.
    final avail = maxWidth - 30;
    if (avail <= 0) return _size;
    final tp = TextPainter(
      text: TextSpan(text: text, style: const TextStyle(fontSize: _size, fontWeight: FontWeight.w500, fontFeatures: tabular)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    if (tp.width <= avail) return _size;
    return (_size * avail / tp.width).clamp(10.0, _size);
  }

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder b(Color c, double w) => OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: BorderSide(color: c, width: w));
    Widget box(double fontSize) => TextField(
          controller: controller,
          focusNode: focus,
          readOnly: readOnly,
          textAlign: align,
          textInputAction: TextInputAction.next,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          textCapitalization: number ? TextCapitalization.none : TextCapitalization.sentences,
          inputFormatters: [if (number) MoneyInput()],
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w500, fontFeatures: tabular),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: const TextStyle(color: C.faint, fontWeight: FontWeight.w400),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            suffixIcon: suffix == null ? null : Padding(padding: const EdgeInsets.only(right: 8), child: suffix),
            suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            enabledBorder: b(C.field, 1),
            focusedBorder: b(C.blue, 1.5),
            border: b(C.field, 1),
          ),
        );
    return SizedBox(
      height: 38,
      child: number
          ? LayoutBuilder(builder: (ctx, cons) => box(_fitNumber(ctx, cons.maxWidth, controller.text)))
          : box(_size),
    );
  }
}

// ======================================================================= D1–D3

/// D1 — dirisha dogo “Ongeza” ndani ya +: Andika mwenyewe · Piga picha daftari.
class AddChoiceDialog extends StatelessWidget {
  const AddChoiceDialog({super.key});

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Ongeza', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            _opt(context, AppIcons.pencil, 'Andika mwenyewe', 'write'),
            const SizedBox(height: 10),
            _opt(context, AppIcons.camera, 'Piga picha daftari', 'scan'),
            const SizedBox(height: 10),
            _opt(context, AppIcons.image, 'Chagua picha kwenye simu', 'pick'),
          ]),
        ),
      );

  Widget _opt(BuildContext c, String icon, String t, String v) => InkWell(
        onTap: () => Navigator.pop(c, v),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            AppIcon(icon, size: 20, color: C.text),
            const SizedBox(width: 14),
            Text(t, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

/// D3 — “Inasoma daftari…” peke yake katikati; kosa ni neno jekundu tu.
class ReadingDialog extends StatelessWidget {
  final ValueNotifier<String?> error;
  const ReadingDialog({super.key, required this.error});

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 60),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            child: ValueListenableBuilder<String?>(
              valueListenable: error,
              builder: (_, err, __) => Column(mainAxisSize: MainAxisSize.min, children: [
                if (err == null) ...[
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: C.blue,
                      backgroundColor: Color(0xFFE0F2FE),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Inasoma daftari…',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ] else
                  Text(err,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14.5, color: C.red)),
              ]),
            ),
          ),
        ),
      );
}
