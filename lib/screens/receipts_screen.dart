import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/live.dart';
import '../models/models.dart';
import '../services/receipt_pdf.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/home_bus.dart';
import '../widgets/app_icons.dart';
import '../widgets/app_nav.dart';
import '../widgets/brand_mark.dart';
import '../widgets/day_picker_dialog.dart';
import '../widgets/offline_note.dart';
import '../widgets/receipt_page.dart';
import '../widgets/swipe_to_delete.dart';
import '../widgets/ui.dart';
import 'pin_screen.dart';

/// RISITI (T01–T10)
///
/// C0 GET /receipts?date={leo} · C1 POST /receipts · C2 GET /receipts/{id} ·
/// C3 GET /receipts/history · S0 GET /products/search-list.
/// Dirisha la risiti liko JUU ya kibodi (si bottom-sheet), X inafunga papo
/// hapo na kuhifadhi kwa nyuma, ukurasa wa risiti ni ukurasa mzima (si dialog).
class ReceiptsScreen extends StatefulWidget {
  final DateTime? initialDay;
  const ReceiptsScreen({super.key, this.initialDay});
  @override
  State<ReceiptsScreen> createState() => ReceiptsScreenState();
}

class ReceiptsScreenState extends State<ReceiptsScreen> {
  late DateTime _day = dayOnly(widget.initialDay ?? DateTime.now());
  TodayReceipts? _today;
  bool _loading = true;
  Object? _loadError;

  String? _newId;
  bool _open = false;
  String? _error;

  /// Risiti iliyoundwa sasa hivi — inaonekana kwenye orodha PAPO HALO (kabla
  /// ya jibu la server), kisha jibu la server linaichukua nafasi yake.
  ReceiptRow? _pending;
  String? _pendingId;

  // Kufuta kwenye orodha: sukuma kadi → risiti moja, au gandamiza →
  // chagua (namba kwenye kila kadi) kisha "Futa n" kwa zote zilizochaguliwa.
  bool _selecting = false, _deletingMany = false;
  final Set<String> _picked = {};

  /// Risiti zilizofutwa zinaondoka papo hapo, kabla ya kupakia upya orodha.
  final Set<String> _gone = {};

  List<Variant> _stock = [];
  Variant? _sel;
  final List<ReceiptItem> _items = [];

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _loc = TextEditingController();
  final _q = TextEditingController();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _disc = TextEditingController();
  final _buy = TextEditingController();

  final _nameF = FocusNode();
  final _phoneF = FocusNode();
  final _locF = FocusNode();
  final _qF = FocusNode();
  final _qtyF = FocusNode();

  final _scroll = ScrollController();
  final _winKey = GlobalKey(), _totKey = GlobalKey();
  StreamSubscription<void>? _live;

  @override
  void initState() {
    super.initState();
    _live = Live.refresh.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _live?.cancel();
    _scroll.dispose();
    for (final c in [_name, _phone, _loc, _q, _qty, _price, _disc, _buy]) {
      c.dispose();
    }
    for (final f in [_nameF, _phoneF, _locF, _qF, _qtyF]) {
      f.dispose();
    }
    super.dispose();
  }

  /// Shell inaiita ukirudi kwenye tab ya Risiti.
  void onTabShown() => _load();

  /// Kitufe cha tarehe: 📅 Jumatano, 29 Nov 2026 ▾ — kinabadilisha
  /// `GET /receipts?date=`.
  Widget _dateChip() {
    final today = _day == dayOnly(DateTime.now());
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
            child: Text(today ? dateLong(_day) : '${_day.day} ${monthShort(_day)} ${_day.year}',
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

  Future<void> _pickDay() async {
    final p = await DayPickerDialog.show(context, iso(_day));
    if (p == null || !mounted) return;
    setState(() {
      _day = dayOnly(DateTime.parse(p));
      _loading = true;
      _pending = null; // kadi ya sasa ni ya siku hii, si ya siku nyingine
    });
    await _load();
  }

  Future<void> _load() async {
    try {
      final t = await Api.i.receipts(_day);
      if (!mounted) return;
      setState(() {
        _today = t;
        _loading = false;
        _loadError = null;
        _gone.clear();
        // Risiti iliyoundwa imefika kwenye orodha halisi — kadi ya muda inatoka.
        if (_pendingId != null && t.rows.any((r) => r.id == _pendingId)) {
          _pending = null;
          _pendingId = null;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  // ------------------------------------------------------------ kufuta risiti

  /// Namba ya uteuzi (1, 2, 3 …) kwa risiti zilizochaguliwa.
  int? _pickNo(String id) {
    final i = _picked.toList().indexOf(id);
    return i < 0 ? null : i + 1;
  }

  /// Gandamiza kadi → unaanza kuchagua; gusa tena kuachana nayo.
  void _togglePick(String id) {
    if (_deletingMany) return;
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

  /// Sukuma kadi → thibitisha → futa risiti moja (stock yake inarudi).
  Future<void> _deleteOne(ReceiptRow row) async {
    if (_deletingMany) return;
    final ok = await confirmDelete(
      context,
      title: 'Futa risiti hii?',
      message: 'Risiti Na. ${row.number} itatoweka kwenye orodha na ripoti, na stock ya bidhaa zake itarudi.',
    );
    if (!ok || !mounted) return;
    setState(() => _gone.add(row.id));
    try {
      await Api.i.deleteReceipt(row.id);
      if (!mounted) return;
      HomeBus.refresh();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _gone.remove(row.id));
      showError(context, e);
    }
  }

  /// Futa zote zilizochaguliwa — MOJA baada ya nyingine.
  Future<void> _deletePicked() async {
    if (_picked.isEmpty || _deletingMany) return;
    final ids = [..._picked];
    final ok = await confirmDelete(
      context,
      title: 'Futa risiti ${ids.length}?',
      message: 'Zitafutwa moja baada ya nyingine kwenye orodha na ripoti, na stock ya bidhaa zao itarudi.',
    );
    if (!ok || !mounted) return;
    setState(() {
      _deletingMany = true;
      _gone.addAll(ids);
    });
    try {
      for (final id in ids) {
        await Api.i.deleteReceipt(id);
      }
      if (mounted) HomeBus.refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _deletingMany = false;
          _selecting = false;
          _picked.clear();
          _gone.clear();
        });
        await _load();
      }
    }
  }

  /// Namba inayokuja (C0 `next_number`, mf. "0009").
  String get _nextNo => _today?.nextNumber ?? '0001';

  List<Variant> get _matches {
    final q = _q.text.trim().toLowerCase();
    if (q.isEmpty || _sel != null) return [];
    final words = q.split(RegExp(r'\s+'));
    return _stock.where((v) {
      final n = v.name.toLowerCase().split(RegExp(r'\s+'));
      return words.every((w) => n.any((x) => x.startsWith(w)));
    }).take(6).toList();
  }

  bool get _newName => _sel == null && _q.text.trim().length >= 2 && _matches.isEmpty;

  /// Next inawaka: Idadi > 0, Bei > 0, Punguzo ≤ Bei (jina jipya: Buying imejazwa).
  /// Idadi HAIKAGULIWI dhidi ya "zipo".
  bool get _canNext =>
      parseMoney(_qty.text) > 0 &&
      parseMoney(_price.text) > 0 &&
      parseMoney(_disc.text) <= parseMoney(_price.text) &&
      (_sel != null || (_newName && _buy.text.trim().isNotEmpty));

  Future<void> _openNew() async {
    setState(() {
      _open = true;
      _items.clear();
      _sel = null;
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open) _nameF.requestFocus();
    });
    try {
      final v = await Api.i.searchList();
      if (mounted) setState(() => _stock = v);
    } catch (_) {}
  }

  void _pick(Variant v) {
    setState(() {
      _sel = v;
      _q.text = v.name;
      _price.text = money(v.selling);
      _qty.clear();
    });
    _qtyF.requestFocus();
  }

  void _next() {
    if (!_canNext) return;
    setState(() {
      _items.add(ReceiptItem(
        variantId: _sel?.id ?? '',
        name: _sel?.name ?? _q.text.trim(),
        qty: parseMoney(_qty.text),
        price: parseMoney(_price.text),
        discount: parseMoney(_disc.text),
        buying: _sel?.buying ?? parseMoney(_buy.text),
      ));
      _sel = null;
      for (final c in [_q, _qty, _price, _disc, _buy]) {
        c.clear();
      }
    });
    _qF.requestFocus();
    _keepAbove();
  }

  /// X: funga dirisha PAPO HAPO — hakuna loading. Kama kuna bidhaa, kadi ya
  /// risiti inaonekana kwenye orodha mara moja (bila kusubiri mtandao), risiti
  /// inahifadhiwa kwa nyuma (C1), na jibu la server linaichukua nafasi yake.
  /// Ikishindwa, kadi inatolewa na kosa linaonekana kwenye dirisha dogo.
  Future<void> _closeWindow() async {
    final items = List<ReceiptItem>.of(_items);
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final loc = _loc.text.trim();
    final no = _nextNo;
    final paid = items.fold<int>(0, (a, i) => a + i.amount);
    _reset(); // dirisha linafunga mara moja
    if (items.isEmpty) return;

    // Kadi ya muda: inaonekana papo hapo ili orodha isikae tupu ikisubiri
    // jibu la server. Jumla ni ya kuonyesha tu — server ndiye anayerudisha
    // risiti kamili na kadi inabadilishwa na yake.
    final tmp = ReceiptRow(
      id: 'mpya-${DateTime.now().microsecondsSinceEpoch}',
      number: no,
      customer: name.isEmpty ? 'Mteja' : name,
      time: hhmm(DateTime.now()),
      paid: paid,
    );
    setState(() {
      _day = dayOnly(DateTime.now());
      _pending = tmp;
      _newId = tmp.id;
    });

    try {
      final r = await Api.i.createReceipt(name: name, phone: phone, location: loc, items: items);
      if (!mounted) return;
      setState(() {
        _pending = ReceiptRow(
          id: r.id,
          number: r.number,
          customer: r.customerName.isEmpty ? 'Mteja' : r.customerName,
          time: hhmm(r.createdAt),
          paid: r.paid,
        );
        _pendingId = r.id;
        _newId = r.id;
      });
      await _load(); // next_number na hesabu mpya — kwa nyuma, bila mzunguko
      HomeBus.refresh();
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _newId = null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pending = null;
        _pendingId = null;
        _newId = null;
      });
      showErrorDialog(context, 'Risiti haikuhifadhiwa.\n\n$e');
    }
  }

  void _reset() {
    setState(() {
      _open = false;
      _items.clear();
      _sel = null;
      _error = null;
    });
    for (final c in [_name, _phone, _loc, _q, _qty, _price, _disc, _buy]) {
      c.clear();
    }
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// Jumla ikae 10px juu ya dirisha (T05, T06).
  Future<void> _keepAbove() async {
    await Future.delayed(const Duration(milliseconds: 80));
    if (!mounted || !_scroll.hasClients) return;
    final w = _winKey.currentContext?.findRenderObject() as RenderBox?;
    final t = _totKey.currentContext?.findRenderObject() as RenderBox?;
    if (w == null || t == null) return;
    final winTop = w.localToGlobal(Offset.zero).dy;
    final bottom = t.localToGlobal(Offset(0, t.size.height)).dy;
    final to = (_scroll.offset + bottom - (winTop - 10)).clamp(0.0, _scroll.position.maxScrollExtent);
    await _scroll.animateTo(to, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final t = _today;
    // Kadi ya risiti iliyoundwa sasa hivi iko mbele, hata kabla ya kupakia
    // upya orodha (isirudi mara mbili risiti halisi ikiisha kufika).
    final rows = [
      if (_pending != null) _pending!,
      ...?t?.rows.where((r) => r.id != _pending?.id),
    ].where((r) => !_gone.contains(r.id)).toList();
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: pageBar(
        'Risiti',
        subtitleWidget: _dateChip(),
        drop: true,
        action: _selecting
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                HeaderButton('Ghairi',
                    height: 38,
                    padding: 12,
                    fontSize: 14,
                    weight: FontWeight.w600,
                    onTap: _deletingMany ? null : _cancelPick),
                const SizedBox(width: 8),
                HeaderButton('Futa ${_picked.length}',
                    color: C.red,
                    height: 38,
                    padding: 12,
                    fontSize: 14,
                    onTap: _picked.isEmpty || _deletingMany ? null : _deletePicked),
              ])
            : Row(mainAxisSize: MainAxisSize.min, children: [
                HeaderIconButton(AppIcons.history,
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReceiptHistoryScreen()));
                      if (mounted) _load();
                    }),
                const SizedBox(width: 12),
                HeaderButton('+ Risiti', height: 42, borderWidth: 1.5, padding: 16, weight: FontWeight.w600, onTap: _open ? null : _openNew),
              ]),
      ),
      body: _loading
          ? const SizedBox.expand()
          : _loadError != null
              ? ErrorView(_loadError!, onRetry: _load)
              : Stack(children: [
                  if (_open)
                    ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 16, 16, 520), children: _draftView())
                  else if (rows.isEmpty)
                    const Center(child: _NoReceipts())
                  else
                    ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 120), children: [
                      const OfflineNote(),
                      SectionTitle(_day == dayOnly(DateTime.now()) ? 'Risiti za leo' : 'Risiti za ${dateShortDay(_day)}',
                          padding: const EdgeInsets.fromLTRB(2, 14, 2, 8)),
                      for (final (i, r) in rows.indexed)
                        SwipeToDelete(
                          enabled: !_open && !_selecting,
                          onDeleted: () => _deleteOne(r),
                          child: _RcCard(
                            row: r,
                            no: i + 1,
                            highlight: r.id == _newId || _picked.contains(r.id),
                            selecting: _selecting,
                            pickedNo: _pickNo(r.id),
                            onLongPress: _open ? null : () => _togglePick(r.id),
                            onTap: _selecting
                                ? () => _togglePick(r.id)
                                : () async {
                                    await Navigator.of(context)
                                        .push(MaterialPageRoute(builder: (_) => ReceiptScreen(id: r.id)));
                                    if (mounted) _load();
                                  },
                          ),
                        ),
                    ]),
                  if (_open) _window(),
                ]),
    );
  }

  /// Bidhaa zilizoongezwa (juu ya dirisha) + mstari wa Kulipwa.
  List<Widget> _draftView() {
    if (_items.isEmpty) return const [];
    final q = _items.fold<int>(0, (a, i) => a + i.qty);
    final paid = _items.fold<int>(0, (a, i) => a + i.amount);
    final phone = _phone.text.trim();
    return [
      Row(children: [
        Expanded(
          child: Text(_name.text.trim().isEmpty ? 'Mteja' : titleCase(_name.text),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
        Text('Na. $_nextNo${phone.isEmpty ? '' : ' · ${phoneFmt(phone)}'}',
            style: const TextStyle(fontSize: 12.5, color: C.muted, fontFeatures: tabular)),
      ]),
      const SizedBox(height: 10),
      for (final (i, it) in _items.indexed) ...[
        _DraftCard(it, highlight: i == _items.length - 1),
        const SizedBox(height: 8),
      ],
      _TotalLine(key: _totKey, left: 'Kulipwa · $q', right: money(paid)),
    ];
  }

  Widget _window() {
    final showFields = _sel != null || _newName;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 180),
      left: 12,
      right: 12,
      // Ukurasa unapunguzwa na Scaffold kwa urefu wa keyboard — fomu ikae
      // chini juu ya keyboard bila kupanda mara mbili.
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
            const Text('Risiti mpya', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Text('Na. $_nextNo', style: const TextStyle(fontSize: 12.5, color: C.muted, fontFeatures: tabular)),
            const Spacer(),
            InkWell(
              onTap: _closeWindow,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: C.soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.line)),
                child: const Icon(Icons.close_rounded, size: 16, color: C.text),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              flex: 12,
              child: DialogField(label: 'Jina la mteja', controller: _name, focus: _nameF, hint: 'Mf. Said Hamad', onChanged: (_) => setState(() {}), onSubmitted: (_) => _phoneF.requestFocus()),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 10,
              child: DialogField(label: 'Simu', controller: _phone, focus: _phoneF, number: true, hint: '07…', onChanged: (_) => setState(() {}), onSubmitted: (_) => _locF.requestFocus()),
            ),
          ]),
          const SizedBox(height: 10),
          DialogField(
            label: 'Anwani',
            controller: _loc,
            focus: _locF,
            hint: 'Mf. Dar es Salaam, Ilala',
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _qF.requestFocus(),
          ),
          const SizedBox(height: 10),
          _BidhaaField(
            controller: _q,
            focus: _qF,
            suffix: _sel == null ? null : 'zipo ${_sel!.qty}',
            onChanged: (_) => setState(() => _sel = null),
            onSubmitted: (_) {
              if (_matches.isNotEmpty) _pick(_matches.first);
            },
          ),
          if (_matches.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(children: [
                for (final v in _matches)
                  InkWell(
                    onTap: () => _pick(v),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF1F2F5)))),
                      child: Row(children: [
                        Expanded(child: _bold(v.name, _q.text)),
                        Text('zipo ${v.qty} · ${money(v.selling)}', style: const TextStyle(fontSize: 12, color: C.muted, fontFeatures: tabular)),
                      ]),
                    ),
                  ),
              ]),
            ),
          const SizedBox(height: 10),
          // Mistari kama fomu za Mauzo/Stock: Idadi · Bei, kisha Punguzo
          // (bidhaa mpya: Buying · Punguzo) na Next — visijibane.
          if (showFields) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                flex: 3,
                child: DialogField(
                    label: 'Idadi', controller: _qty, focus: _qtyF, number: true, align: TextAlign.center, onChanged: (_) => setState(() {}), onSubmitted: (_) => _next()),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: DialogField(label: 'Bei', controller: _price, money: true, align: TextAlign.center, onChanged: (_) => setState(() {})),
              ),
            ]),
            const SizedBox(height: 10),
            // Bidhaa mpya (haipo stock): Buying na Punguzo zote zipo.
            if (_newName) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  flex: 5,
                  child: DialogField(label: 'Buying', controller: _buy, money: true, align: TextAlign.center, onChanged: (_) => setState(() {})),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 5,
                  child: DialogField(label: 'Punguzo', controller: _disc, money: true, align: TextAlign.center, onChanged: (_) => setState(() {})),
                ),
              ]),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerRight, child: _NextBtn(onTap: _canNext ? _next : null)),
            ] else
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  flex: 5,
                  child: DialogField(label: 'Punguzo', controller: _disc, money: true, align: TextAlign.center, onChanged: (_) => setState(() {})),
                ),
                const SizedBox(width: 10),
                _NextBtn(onTap: _canNext ? _next : null),
              ]),
          ] else
            Align(alignment: Alignment.centerRight, child: _NextBtn(onTap: _canNext ? _next : null)),
          if (_error != null) ErrorText(_error!),
        ]),
      ),
    );
  }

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
}

// ======================================================================= vipande vya orodha

/// T01 — hakuna risiti leo
class _NoReceipts extends StatelessWidget {
  const _NoReceipts();
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: C.blue2, shape: BoxShape.circle),
          child: const Center(child: AppIcon(AppIcons.fileText, size: 28, color: C.text)),
        ),
        const SizedBox(height: 16),
        const Text('Hakuna risiti leo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ]);
}

/// Kadi ya risiti: namba ya mstari · mteja · Na. 0006 · 09:14 · kiasi ›
class _RcCard extends StatelessWidget {
  final ReceiptRow row;

  /// Namba ya mpangilio kwenye orodha (1, 2, 3 …) — kila risiti inaanza
  /// na namba yake kwenye kisanduku chake.
  final int no;
  final bool highlight;

  /// Wakati wa kuchagua: namba ya kisanduku inakuwa duara la uteuzi.
  final bool selecting;
  final int? pickedNo;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _RcCard({
    required this.row,
    required this.no,
    this.highlight = false,
    this.selecting = false,
    this.pickedNo,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Box(
          onTap: onTap,
          onLongPress: onLongPress,
          radius: 12,
          color: highlight ? C.blue3 : null,
          border: highlight ? C.blue : C.cardLine,
          padding: const EdgeInsets.fromLTRB(12, 13, 12, 13),
          child: Row(children: [
            if (selecting)
              PickBadge(no: pickedNo, size: 26)
            else
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: highlight ? Colors.white : C.blue2,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('$no', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: C.blue, height: 1.1, fontFeatures: tabular)),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titleCase(row.customer), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text('Na. ${row.number} · ${row.time}', style: const TextStyle(fontSize: 12.5, color: C.muted, fontFeatures: tabular)),
              ]),
            ),
            Text(money(row.paid), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: tabular)),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, size: 18, color: C.faint),
          ]),
        ),
      );
}

/// Kadi ya bidhaa iliyoongezwa (IDADI · BEI · PUNGUZO · KIASI)
class _DraftCard extends StatelessWidget {
  final ReceiptItem it;
  final bool highlight;
  const _DraftCard(this.it, {this.highlight = false});

  @override
  Widget build(BuildContext context) => Box(
        radius: 12,
        color: highlight ? C.blue3 : null,
        border: highlight ? C.blue : C.cardLine,
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 7),
          Row(children: [
            Expanded(flex: 62, child: MiniStat('IDADI', '${it.qty}')),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: MiniStat('BEI', money(it.price))),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: MiniStat('PUNGUZO', it.discount == 0 ? '—' : money(it.discount))),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: MiniStat('KIASI', money(it.amount), bold: true, color: C.blue)),
          ]),
        ]),
      );
}

/// Mstari wa jumla (mstari mweusi 1.5 juu)
class _TotalLine extends StatelessWidget {
  final String left;
  final String right;
  const _TotalLine({super.key, required this.left, required this.right});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 11),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.text, width: 1.5))),
        child: Row(children: [
          Expanded(
            child: Text(left, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          ),
          Text(right, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: C.blue, fontFeatures: tabular)),
        ]),
      );
}

/// Kisanduku cha "Bidhaa" (urefu 38, radius 7) chenye "zipo N" kulia
class _BidhaaField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final String? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  const _BidhaaField({required this.controller, required this.focus, this.suffix, this.onChanged, this.onSubmitted});

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder b(Color c, double w) => OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: BorderSide(color: c, width: w));
    return SizedBox(
      height: 38,
      child: TextField(
        controller: controller,
        focusNode: focus,
        textInputAction: TextInputAction.next,
        textCapitalization: TextCapitalization.sentences,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Tafuta bidhaa…',
          hintStyle: const TextStyle(color: C.faint, fontWeight: FontWeight.w400),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          suffixIcon: suffix == null ? null : Padding(padding: const EdgeInsets.only(right: 10), child: Text(suffix!, style: const TextStyle(fontSize: 12, color: C.muted))),
          suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          enabledBorder: b(C.field, 1),
          focusedBorder: b(C.blue, 1.5),
          border: b(C.field, 1),
        ),
      ),
    );
  }
}

/// Next › (34 juu, radius 8, bluu) — hufifia mpaka sehemu zijazwe
class _NextBtn extends StatelessWidget {
  final VoidCallback? onTap;
  const _NextBtn({this.onTap});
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
          padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
          decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(8)),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Next', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
            SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: Colors.white),
          ]),
        ),
      ),
    );
  }
}

// ======================================================================= T09 — ukurasa wa risiti

class ReceiptScreen extends StatefulWidget {
  final String id;
  const ReceiptScreen({super.key, required this.id});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  Receipt? _r;
  Shop? _shop;
  Object? _err;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    Api.i.shop().then((s) {
      if (mounted) setState(() => _shop = s);
    }).catchError((_) {});
  }

  Future<void> _load() async {
    try {
      final r = await Api.i.receipt(widget.id);
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  Future<void> _pdf({required bool share}) async {
    final r = _r;
    if (r == null || _busy) return;
    setState(() => _busy = true);
    try {
      final shop = _shop ?? r.shop ?? Shop(name: 'UMMU AYMAN OUTFITS', phone: '', email: '');
      if (share) {
        await shareReceiptPdf(r, shop);
      } else {
        await downloadReceiptPdf(r, shop);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// WhatsApp — `wa.me` inabeba maandishi pekee, kwa hiyo tunatoa chaguo:
  /// tuma PDF kama FAILI (dirisha la kushiriki la simu) au ujumbe wa maandishi.
  Future<void> _wa() async {
    final r = _r;
    if (r == null || _busy) return;
    final shop = _shop ?? r.shop ?? Shop(name: 'UMMU AYMAN OUTFITS', phone: '', email: '');
    final choice = await showCenterDialog<String>(
      context,
      builder: (_) => _WhatsAppDialog(
        number: r.number,
        customer: titleCase(r.customerName.isEmpty ? 'Mteja' : r.customerName),
        phone: phoneFmt(r.customerPhone),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (choice == 'text') {
        await openReceiptWhatsApp(r, shop);
      } else {
        await shareReceiptPdf(r, shop);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Rangi za menyu (zile zile za menyu ya ⋮ ya Nyumbani).
  static const _blueSoft = Color(0xFFE0F2FE);
  static const _redSoft = Color(0xFFFEE2E2);
  static const _menuLine = Color(0xFFF1F3F5);

  /// ⋮ — Hariri bidhaa · Badilisha mteja · Badilisha tarehe · Futa risiti.
  /// Muundo ni ule wa menyu ya Nyumbani: kisanduku cha ikoni, maandishi na
  /// mstari mwembamba; kufuta ni nyekundu na kimefungwa peke yake chini.
  Widget _menu() => PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded, color: C.text),
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 10,
        shadowColor: Colors.black26,
        offset: const Offset(0, 46),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 250),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFEEF0F3)),
        ),
        onSelected: (v) {
          if (v == 'items') _editItems();
          if (v == 'customer') _editCustomer();
          if (v == 'date') _editDate();
          if (v == 'delete') _deleteWhole();
        },
        itemBuilder: (_) => [
          _menuItem('items', AppIcons.pencil, 'Hariri bidhaa', C.blue, _blueSoft),
          _menuItem('customer', Icons.person_outline_rounded, 'Badilisha mteja', const Color(0xFF0F766E),
              const Color(0xFFCCFBF1)),
          _menuItem('date', AppIcons.calendar, 'Badilisha tarehe', const Color(0xFF7C3AED), const Color(0xFFEDE9FE)),
          PopupMenuItem<String>(
            enabled: false,
            height: 1,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(height: 1, color: _menuLine),
          ),
          _menuItem('delete', AppIcons.trash, 'Futa risiti', C.red, _redSoft, textColor: C.red),
        ],
      );

  /// Kitu kimoja cha menyu: kisanduku cha ikoni (36), jina, na mshale hiari.
  PopupMenuItem<String> _menuItem(
    String v,
    Object icon,
    String label,
    Color fg,
    Color bg, {
    Color textColor = C.text,
  }) =>
      PopupMenuItem<String>(
        value: v,
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            alignment: Alignment.center,
            child: icon is String
                ? AppIcon(icon, size: 19, color: fg)
                : Icon(icon as IconData, size: 19, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textColor)),
          ),
          if (v != 'delete') const AppIcon(AppIcons.chevronRight, size: 18, color: Color(0xFF9CA3AF)),
        ]),
      );

  Future<void> _editItems() async {
    final r = _r;
    if (r == null) return;
    final out = await showCenterDialog<Receipt>(
      context,
      builder: (_) => _ItemsEditor(
        receipt: r,
        onDeleteReceipt: _deleteWhole,
        // Idadi/bei ikibadilika, risiti iliyo nyuma ya dirisha inabadilika
        // PAPO HAPO (hata kama dirisha linafungwa kwa kugusa nje).
        onChanged: (nr) {
          if (mounted) setState(() => _r = nr);
        },
      ),
    );
    if (out != null && mounted) setState(() => _r = out);
  }

  Future<void> _editCustomer() async {
    final r = _r;
    if (r == null) return;
    final res = await showCenterDialog<({String name, String phone, String address})>(
      context,
      builder: (_) => _CustomerDialog(receipt: r),
    );
    if (res == null || !mounted) return;
    await _patch(() => Api.i.updateReceipt(r.id, name: res.name, phone: res.phone, address: res.address));
  }

  Future<void> _editDate() async {
    final r = _r;
    if (r == null) return;
    final p = await DayPickerDialog.show(context, isoDate(r.createdAt));
    if (p == null || !mounted) return;
    await _patch(() => Api.i.updateReceipt(r.id, date: p));
  }

  Future<void> _patch(Future<Receipt> Function() f) async {
    try {
      final nr = await f();
      if (!mounted) return;
      setState(() => _r = nr);
      HomeBus.refresh();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 401) {
        _toPin();
        return;
      }
      showError(context, e);
    }
  }

  void _toPin() =>
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PinScreen()), (_) => false);

  /// Futa risiti yote (stock inarudi) — kisha rudi kwenye orodha.
  Future<void> _deleteWhole() async {
    final r = _r;
    if (r == null || _busy) return;
    final ok = await confirmDelete(
      context,
      title: 'Futa risiti hii?',
      message: 'Risiti Na. ${r.number} itatoweka kwenye orodha na ripoti, na stock ya bidhaa zake itarudi.',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.i.deleteReceipt(r.id);
      HomeBus.refresh();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.status == 401) {
        _toPin();
        return;
      }
      showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: pageBar(
        r == null ? 'Risiti' : 'Risiti Na. ${r.number}',
        subtitle: r == null ? '' : '${titleCase(r.customerName.isEmpty ? 'Mteja' : r.customerName)} · ${hhmm(r.createdAt)}',
        flatBack: true,
        action: r == null ? null : _menu(),
      ),
      // Upau wa vitufe (46×46, icon pekee) umekaa juu ya menyu ya chini.
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            _IconAction(AppIcons.download, busy: _busy, onTap: r == null ? null : () => _pdf(share: false)),
            const SizedBox(width: 10),
            _IconAction(AppIcons.share2, onTap: r == null ? null : () => _pdf(share: true)),
            const SizedBox(width: 10),
            _IconAction(AppIcons.whatsapp, whatsapp: true, busy: _busy, onTap: r == null ? null : _wa),
          ]),
        ),
        const AppNav(index: 4),
      ]),
      // Ukurasa wa risiti ni HATI halisi (widget), si picha ya PDF:
      // inafunguka papo hapo, maandishi ni halisi, na PDF inatengenezwa tu
      // unapopakua au kushiriki.
      body: _err != null
          ? ErrorView(_err!, onRetry: _load)
          : r == null
              ? const SizedBox.expand()
              : ReceiptPage(r, shop: r.shop ?? _shop),
    );
  }
}

/// Mwili wa risiti: duka katikati · MTEJA kushoto / Na., tarehe, saa kulia ·
/// jedwali · Jumla/Punguzo · IMELIPWA · "Asante kwa kununua nasi".
class ReceiptBody extends StatelessWidget {
  final Receipt r;
  final Shop? shop;
  const ReceiptBody(this.r, {super.key, this.shop});

  @override
  Widget build(BuildContext context) {
    const sub = TextStyle(fontSize: 13, color: C.muted);
    const th = TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: C.blue, letterSpacing: .4);
    const total = TextStyle(fontSize: 14.5, color: C.muted);
    final shopName = (shop?.name.isNotEmpty ?? false) ? shop!.name : 'UMMU AYMAN OUTFITS';
    final contact = [if (shop != null && shop!.phone.isNotEmpty) shop!.phone, if (shop != null && shop!.email.isNotEmpty) shop!.email].join(' · ');

    return Padding(
      // Nembo pembeni kushoto (kubwa kidogo), jina la duka na namba
      // zinajipanga kando yake; zikikosa nafasi zinapungua kwa upole.
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          // Nembo halisi ya duka (ile ya bango), kando ya jina lake.
          BrandMark(height: 40, semanticLabel: shopName),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(shopName,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.blue)),
            ),
          ),
        ]),
        if (contact.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(contact, maxLines: 1, overflow: TextOverflow.ellipsis, style: sub),
        ],
          const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: DottedLine()),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('MTEJA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: C.muted, letterSpacing: .4)),
                const SizedBox(height: 2),
                Text(titleCase(r.customerName.isEmpty ? 'Mteja' : r.customerName),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                if (r.customerPhone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(phoneFmt(r.customerPhone), style: sub),
                  ),
                if (r.customerLocation.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(r.customerLocation, style: sub, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
              ]),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(dateShort(r.createdAt), style: const TextStyle(fontSize: 13.5, color: C.muted, fontFeatures: tabular)),
              const SizedBox(height: 2),
              Text('Saa ${hhmm(r.createdAt)}', style: const TextStyle(fontSize: 13.5, color: C.muted, fontFeatures: tabular)),
            ]),
          ]),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.only(bottom: 7),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.text, width: 1.5))),
            child: Row(children: [const Expanded(child: Text('BIDHAA', style: th)), const Text('KIASI', style: th)]),
          ),
          // Kila bidhaa: jina na kiasi tu — hakuna "3 × 15,000" wala maelezo ya punguzo.
          for (final it in r.items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.softLine))),
              child: Row(children: [
                Expanded(
                  child: Text(it.name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 10),
                Text(money(it.amount), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, fontFeatures: tabular)),
              ]),
            ),
          if (r.discountTotal > 0) ...[
            const SizedBox(height: 12),
            Row(children: [const Expanded(child: Text('Jumla kabla ya punguzo', style: total)), Text(money(r.gross), style: total)]),
            const SizedBox(height: 6),
            Row(children: [const Expanded(child: Text('Punguzo', style: total)), Text('− ${money(r.discountTotal)}', style: total)]),
          ],
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.text, width: 1.5))),
            child: Row(children: [
              const Expanded(child: Text('IMELIPWA', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
              Text(money(r.paid), style: const TextStyle(fontSize: 26, height: 1.1, fontWeight: FontWeight.w700, color: C.blue, fontFeatures: tabular)),
            ]),
          ),
          const SizedBox(height: 16),
          const DottedLine(),
          const SizedBox(height: 12),
          const Text('Asante kwa kununua nasi', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.muted)),
      ]),
    );
  }
}

/// Mstari wa vidoti (kama kwenye risiti ya karatasi)
class DottedLine extends StatelessWidget {
  final Color color;
  const DottedLine({super.key, this.color = const Color(0xFFCBD5E1)});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, b) {
        final n = (b.maxWidth / 8).floor().clamp(4, 400);
        return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var i = 0; i < n; i++) Container(width: 4, height: 1, color: color),
        ]);
      });
}

/// Kitufe cha ikoni pekee (46×46, radius 10): Pakua PDF · Shiriki · WhatsApp.
class _IconAction extends StatelessWidget {
  final String icon;
  final bool whatsapp;
  final bool busy;
  final VoidCallback? onTap;
  const _IconAction(this.icon, {this.whatsapp = false, this.busy = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = whatsapp ? Colors.white : C.blue;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: whatsapp ? const Color(0xFF1FA855) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: whatsapp ? const Color(0xFF1FA855) : C.blue, width: 1.2),
        ),
        child: Center(child: busy ? DotsLoader(color: fg, size: 5) : AppIcon(icon, size: 22, color: fg)),
      ),
    );
  }
}

/// Chaguo la kutuma risiti kwa WhatsApp.
/// `wa.me` haipokei faili — PDF inatumwa kwa dirisha la kushiriki la simu
/// (chagua WhatsApp, kisha mteja); ujumbe wa maandishi unabaki kama ulivyo.
class _WhatsAppDialog extends StatelessWidget {
  final String number, customer, phone;
  const _WhatsAppDialog({required this.number, required this.customer, required this.phone});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DialogHeader('Tuma WhatsApp',
                over: 'Risiti Na. $number', sub: phone.isEmpty ? customer : '$customer · $phone'),
            const SizedBox(height: 10),
            const Text('PDF inakwenda kama FAILI (WhatsApp inaonyesha "PDF"). Maandishi ni ujumbe wa kawaida tu.',
                style: TextStyle(fontSize: 12.5, color: C.muted, height: 1.35)),
            const SizedBox(height: 14),
            Row(children: [
              SmallButton('Ghairi', color: C.muted, onTap: () => Navigator.of(context).pop()),
              const Spacer(),
              SmallButton('Maandishi', onTap: () => Navigator.of(context).pop('text')),
              const SizedBox(width: 8),
              SmallButton('Tuma PDF', filled: true, height: 34, onTap: () => Navigator.of(context).pop('pdf')),
            ]),
          ]),
        ),
      );
}

// ======================================================================= T10 — historia

class ReceiptHistoryScreen extends StatefulWidget {
  const ReceiptHistoryScreen({super.key});
  @override
  State<ReceiptHistoryScreen> createState() => _ReceiptHistoryScreenState();
}

class _ReceiptHistoryScreenState extends State<ReceiptHistoryScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<ReceiptDay> _days = [];
  String? _before;
  bool _loading = true, _more = false;
  Object? _error;
  Timer? _debounce;
  int _seq = 0;

  /// Risiti zilizofutwa zinaondoka papo hapo, kabla ya kupakia upya orodha.
  final Set<String> _gone = {};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Scroll -> C3 kwa `before={next_before}`.
  void _onScroll() {
    if (!_scroll.hasClients || _before == null || _more || _loading) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 160) _load(more: true);
  }

  Future<void> _load({bool more = false}) async {
    final seq = ++_seq;
    setState(() {
      _error = null;
      if (more) {
        _more = true;
      } else {
        _loading = true;
      }
    });
    try {
      final h = await Api.i.receiptHistory(q: _search.text.trim(), before: more ? _before : null);
      if (!mounted || seq != _seq) return;
      setState(() {
        if (!more) _days.clear();
        _days.addAll(h.days);
        _before = h.nextBefore;
        _loading = false;
        _more = false;
        if (!more) _gone.clear();
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _loading = false;
        _more = false;
      });
    }
  }

  /// Sukuma kadi → thibitisha → futa risiti moja, kisha orodha ipakiwe upya.
  Future<void> _deleteOne(ReceiptRow row) async {
    final ok = await confirmDelete(
      context,
      title: 'Futa risiti hii?',
      message: 'Risiti Na. ${row.number} itatoweka kwenye orodha na ripoti, na stock ya bidhaa zake itarudi.',
    );
    if (!ok || !mounted) return;
    setState(() => _gone.add(row.id));
    try {
      await Api.i.deleteReceipt(row.id);
      if (!mounted) return;
      HomeBus.refresh();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _gone.remove(row.id));
      showError(context, e);
    }
  }

  /// Kutafuta: subiri 300ms baada ya kuandika.
  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: pageBar('Historia', subtitle: 'Risiti zote', flatBack: true),
        // Menyu ya chini inaonekana pia hapa; Risiti ikiwa active.
        bottomNavigationBar: const AppNav(index: 4),
        body: _loading && _days.isEmpty
            ? const Loading()
            : ListView(
                controller: _scroll,
                padding: EdgeInsets.zero,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.cardLine)),
                      child: Row(children: [
                        const Icon(Icons.search_rounded, size: 20, color: C.faint),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _search,
                            onChanged: _onSearch,
                            style: const TextStyle(fontSize: 14),
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              hintText: 'Tafuta mteja au namba…',
                              hintStyle: TextStyle(color: C.faint, fontSize: 14, fontWeight: FontWeight.w400),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 0),
                      child: Column(children: [
                        Text('$_error', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
                        const SizedBox(height: 8),
                        SmallButton('Jaribu tena', onTap: () => _load()),
                      ]),
                    ),
                  if (_error == null && !_loading && _days.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 60),
                      child: Text('Hakuna risiti', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.muted)),
                    ),
                  for (final d in _days) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
                      child: Row(children: [
                        Expanded(
                          child: Text(d.label.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .55, color: C.text)),
                        ),
                        const SizedBox(width: 10),
                        Text(money(d.total), style: const TextStyle(fontSize: 13, color: C.muted, fontFeatures: tabular)),
                      ]),
                    ),
                    for (final r in d.rows.where((r) => !_gone.contains(r.id)))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: SwipeToDelete(
                          onDeleted: () => _deleteOne(r),
                          child: _HistCard(
                            row: r,
                            onTap: () async {
                              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(id: r.id)));
                              _load();
                            },
                          ),
                        ),
                      ),
                  ],
                  if (_more) const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Center(child: DotsLoader(size: 6))),
                  const SizedBox(height: 24),
                ],
              ),
      );
}

/// Kadi ya risiti kwenye Historia: mteja · Na./saa kushoto, kiasi › kulia.
class _HistCard extends StatelessWidget {
  final ReceiptRow row;
  final VoidCallback onTap;
  const _HistCard({required this.row, required this.onTap});
  @override
  Widget build(BuildContext context) => Box(
        onTap: onTap,
        radius: 13,
        border: C.cardLine,
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titleCase(row.customer),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text('Na. ${row.number} · ${row.time}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: C.muted, fontFeatures: tabular)),
            ]),
          ),
          const SizedBox(width: 10),
          Text(money(row.paid), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, fontFeatures: tabular)),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, size: 20, color: C.faint),
        ]),
      );
}

// ======================================================================= wasaidizi

/// "said hamad" -> "Said Hamad"
String titleCase(String s) => s
    .trim()
    .split(RegExp(r'\s+'))
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

/// 0712445900 -> "0712 445 900"
String phoneFmt(String p) {
  final d = p.replaceAll(RegExp(r'\D'), '');
  return d.length == 10 ? '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7)}' : p;
}

String _waText(Receipt r, Shop? shop) {
  final b = StringBuffer('*${(shop?.name.isNotEmpty ?? false) ? shop!.name : 'UMMU AYMAN OUTFITS'}*\n');
  b.writeln('Risiti Na. ${r.number} · ${dateShort(r.createdAt)}, ${hhmm(r.createdAt)}');
  if (r.customerName.isNotEmpty) b.writeln('Mteja: ${titleCase(r.customerName)}');
  if (r.customerLocation.isNotEmpty) b.writeln('Mahali: ${r.customerLocation}');
  b.writeln();
  for (final i in r.items) {
    b.writeln('${i.name} — ${money(i.amount)}');
  }
  b
    ..writeln()
    ..writeln('*IMELIPWA: ${money(r.paid)}*')
    ..write('Asante kwa kununua nasi');
  return b.toString();
}

/// Simu ya mteja 0712… -> 255712…; bila simu -> wa.me/?text=
Future<void> openReceiptWhatsApp(Receipt r, Shop? shop) async {
  final intl = waPhone(r.customerPhone);
  final url = intl.isEmpty ? 'https://wa.me/?text=' : 'https://wa.me/$intl?text=';
  await launchUrl(Uri.parse(url + Uri.encodeComponent(_waText(r, shop))), mode: LaunchMode.externalApplication);
}

/// Inatumiwa na sehemu nyingine zinazohitaji kunakili maandishi ya risiti.
Future<void> copyReceiptText(Receipt r) => Clipboard.setData(ClipboardData(text: _waText(r, null)));

// ======================================================================= hariri risiti

/// Bidhaa za risiti: gusa mstari kuubadilisha (qty · bei · punguzo) au kuufuta.
/// Jumla mpya zinatoka kwenye jibu la server, si kuhesabiwa hapa.
class _ItemsEditor extends StatefulWidget {
  final Receipt receipt;
  final Future<void> Function() onDeleteReceipt;

  /// Inaitwa kila risiti inabadilika — ukurasa wa risiti usasishwe papo hapo.
  final ValueChanged<Receipt>? onChanged;
  const _ItemsEditor({required this.receipt, required this.onDeleteReceipt, this.onChanged});
  @override
  State<_ItemsEditor> createState() => _ItemsEditorState();
}

class _ItemsEditorState extends State<_ItemsEditor> {
  late Receipt _r = widget.receipt;
  bool _busy = false;
  String? _err;

  /// [optimistic] ni risiti inayoonyeshwa PAPO HAPO wakati ombi linaenda;
  /// jibu la server likirudi ndilo linabaki, na ikiwa ombi limeshindwa
  /// tunarudi kwenye [before].
  /// [missing] = ujumbe wa Kiswahili ikiwa njia hii haipo kwenye seva
  /// (404/405) — mf. kuongeza bidhaa kwenye risiti iliyoandikwa.
  Future<void> _run(Future<Receipt> Function() f, {Receipt? optimistic, String? missing}) async {
    final before = _r;
    setState(() {
      _busy = true;
      _err = null;
      if (optimistic != null) _r = optimistic;
    });
    if (optimistic != null) widget.onChanged?.call(optimistic);
    try {
      final r = await f();
      if (!mounted) return;
      setState(() => _r = r);
      widget.onChanged?.call(r);
      HomeBus.refresh();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 401) {
        Navigator.of(context, rootNavigator: true)
            .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PinScreen()), (_) => false);
        return;
      }
      // 404/405 ya kawaida ya router (route haipo) ndiyo inaonyeshwa kama
      // [missing]; 404 yenye ujumbe halisi ("Risiti haipo", "Bidhaa haipo")
      // inaonyeshwa kama ilivyo.
      final routeHaina = e.message.trim() == 'Not Found' ||
          e.message.trim() == 'Method Not Allowed' ||
          e.message.startsWith('Kuna tatizo (');
      setState(() {
        _r = before;
        _err = (missing != null && routeHaina && (e.status == 404 || e.status == 405)) ? missing : e.message;
      });
      widget.onChanged?.call(before);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _r = before;
        _err = '$e';
      });
      widget.onChanged?.call(before);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Gusa mstari (au ✏️) — idadi · bei · punguzo za bidhaa hiyo.
  Future<void> _open(ReceiptItem it, int index) async {
    final res = await showCenterDialog<({String action, int qty, int price, int discount})>(
      context,
      builder: (_) => _ItemDialog(item: it, number: _r.number),
    );
    if (res == null || !mounted || res.action != 'save') return;
    final id = it.id.isEmpty ? '$index' : it.id;
    final items = [..._r.items];
    items[index] = items[index].copyWith(qty: res.qty, price: res.price, discount: res.discount);
    await _run(
      () => Api.i.updateReceiptItem(_r.id, id, qty: res.qty, price: res.price, discount: res.discount),
      optimistic: _r.withItems(items),
    );
  }

  /// 🗑 — bidhaa inaondolewa kwenye risiti hii; stock yake inarudi.
  Future<void> _remove(ReceiptItem it, int index) async {
    final id = it.id.isEmpty ? '$index' : it.id;
    final ok = await confirmDelete(
      context,
      title: 'Futa bidhaa hii?',
      message: '${it.name} itaondolewa kwenye risiti na stock yake itarudi.',
    );
    if (!ok || !mounted) return;
    final left = [..._r.items]..removeAt(index);
    await _run(() => Api.i.deleteReceiptItem(_r.id, id), optimistic: _r.withItems(left));
  }

  /// + Ongeza bidhaa — mstari mpya kwenye risiti HII HII (namba haibadiliki).
  Future<void> _add() async {
    final res = await showCenterDialog<_NewItem>(
      context,
      builder: (_) => _AddItemDialog(number: _r.number),
    );
    if (res == null || !mounted) return;
    final added = ReceiptItem(
      variantId: res.variantId,
      name: res.name,
      qty: res.qty,
      price: res.price,
      discount: res.discount,
      buying: res.buying,
    );
    await _run(
      () => Api.i.addReceiptItem(_r.id,
          variantId: res.variantId,
          name: res.name,
          qty: res.qty,
          price: res.price,
          discount: res.discount,
          buying: res.buying),
      optimistic: _r.withItems([..._r.items, added]),
      missing: 'Seva haijawezesha kuongeza bidhaa kwenye risiti bado',
    );
  }

  bool get _lastItem => _err != null && _err!.contains('Bidhaa ya mwisho');

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DialogHeader('Bidhaa za risiti',
                over: 'Risiti Na. ${_r.number}',
                sub: '${_r.items.length} bidhaa · gusa bidhaa kuihariri'),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(children: [
                  for (final (i, it) in _r.items.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Opacity(
                        opacity: _busy ? .5 : 1,
                        child: Box(
                          onTap: _busy ? null : () => _open(it, i),
                          radius: 11,
                          border: C.cardLine,
                          padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(it.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 2),
                                Text(
                                    '${it.qty} × ${money(it.price)}'
                                    '${it.discount > 0 ? ' · punguzo ${money(it.discount)}' : ''}',
                                    style: const TextStyle(fontSize: 12, color: C.muted, fontFeatures: tabular)),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            Text(money(it.amount),
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                            const SizedBox(width: 6),
                            _RowAction(AppIcons.pencil, C.blue, const Color(0xFFE0F2FE),
                                label: 'Hariri ${it.name}', onTap: _busy ? null : () => _open(it, i)),
                            const SizedBox(width: 6),
                            _RowAction(AppIcons.trash, C.red, const Color(0xFFFEE2E2),
                                label: 'Futa ${it.name}', onTap: _busy ? null : () => _remove(it, i)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_err!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
              ),
            const SizedBox(height: 10),
            Container(height: 1, color: C.line),
            const SizedBox(height: 10),
            Row(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('JUMLA',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: C.muted, letterSpacing: .6)),
                Text(money(_r.paid), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, fontFeatures: tabular)),
              ]),
              const Spacer(),
              SmallButton('Ongeza bidhaa',
                  icon: const Icon(Icons.add_rounded, size: 16),
                  filled: true,
                  height: 34,
                  onTap: _busy ? null : _add),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              if (_lastItem)
                SmallButton('Futa risiti yote',
                    color: C.red,
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onDeleteReceipt();
                    }),
              const Spacer(),
              SmallButton('Funga', height: 34, onTap: () => Navigator.of(context).pop(_r)),
            ]),
          ]),
        ),
      );
}

/// Kitufe kidogo cha ikoni kwenye mstari wa bidhaa (✏️ hariri · 🗑 futa).
class _RowAction extends StatelessWidget {
  final String icon;
  final Color color;
  final Color bg;
  final String label;
  final VoidCallback? onTap;
  const _RowAction(this.icon, this.color, this.bg, {required this.label, this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
            child: AppIcon(icon, size: 16, color: color),
          ),
        ),
      );
}

/// Mstari wa jumla ndani ya dirisha: lebo kushoto, kiasi kulia.
class _DialogTotal extends StatelessWidget {
  final String label;
  final String value;
  const _DialogTotal(this.label, this.value);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: C.line),
        ),
        child: Row(children: [
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.muted)),
          const Spacer(),
          Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, fontFeatures: tabular)),
        ]),
      );
}

/// Bidhaa moja: qty · bei · punguzo, jumla inayobadilika papo hapo.
class _ItemDialog extends StatefulWidget {
  final ReceiptItem item;
  final String number;
  const _ItemDialog({required this.item, required this.number});
  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _qty = TextEditingController(text: '${widget.item.qty}');
  late final _price = TextEditingController(text: money(widget.item.price));
  late final _disc = TextEditingController(text: widget.item.discount == 0 ? '' : money(widget.item.discount));
  String? _err;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _disc.dispose();
    super.dispose();
  }

  /// Jumla ya mstari huu: idadi × (bei − punguzo).
  int get _total {
    final t = (int.tryParse(_qty.text) ?? 0) * (parseMoney(_price.text) - parseMoney(_disc.text));
    return t < 0 ? 0 : t;
  }

  void _save() {
    final q = int.tryParse(_qty.text) ?? 0;
    final p = parseMoney(_price.text);
    final d = parseMoney(_disc.text);
    if (q < 1) return setState(() => _err = 'Jaza idadi');
    if (p < 1) return setState(() => _err = 'Jaza bei');
    if (d > p) return setState(() => _err = 'Punguzo ni kubwa kuliko bei');
    Navigator.of(context).pop((action: 'save', qty: q, price: p, discount: d));
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DialogHeader(widget.item.name, over: 'Hariri bidhaa', sub: 'Risiti Na. ${widget.number}'),
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 100, child: Field(label: 'Idadi', controller: _qty, number: true, onChanged: (_) => setState(() {}))),
                const SizedBox(width: 10),
                Expanded(
                    child: Field(label: 'Bei', controller: _price, money: true, onChanged: (_) => setState(() {}))),
              ]),
              const SizedBox(height: 10),
              Field(label: 'Punguzo (kwa kila kimoja)', controller: _disc, money: true, hint: '0',
                  onChanged: (_) => setState(() {})),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_err!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
                ),
              const SizedBox(height: 12),
              _DialogTotal('Jumla', money(_total)),
              const SizedBox(height: 14),
              Row(children: [
                SmallButton('Ghairi', color: C.muted, onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                SmallButton('Hifadhi', filled: true, height: 34, onTap: _save),
              ]),
            ]),
          ),
        ),
      );
}

typedef _NewItem = ({String variantId, String name, int qty, int price, int discount, int buying});

/// Bidhaa MPYA kwenye risiti iliyoandikwa: tafuta stock au andika jina mwenyewe.
class _AddItemDialog extends StatefulWidget {
  final String number;
  const _AddItemDialog({required this.number});
  @override
  State<_AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<_AddItemDialog> {
  final _q = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _price = TextEditingController();
  final _disc = TextEditingController();
  List<Variant> _stock = const [];
  Variant? _sel;
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    _qty.dispose();
    _price.dispose();
    _disc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await Api.i.searchList();
      if (mounted) {
        setState(() {
          _stock = v;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Variant> get _matches {
    if (_sel != null) return const [];
    final q = _q.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final words = q.split(RegExp(r'\s+'));
    return _stock.where((v) => words.every((w) => v.name.toLowerCase().contains(w))).take(5).toList();
  }

  void _pick(Variant v) => setState(() {
        _sel = v;
        _q.text = v.name;
        _price.text = money(v.selling);
        _err = null;
      });

  int get _total {
    final t = (int.tryParse(_qty.text) ?? 0) * (parseMoney(_price.text) - parseMoney(_disc.text));
    return t < 0 ? 0 : t;
  }

  void _save() {
    final name = _q.text.trim();
    final q = int.tryParse(_qty.text) ?? 0;
    final p = parseMoney(_price.text);
    final d = parseMoney(_disc.text);
    if (name.isEmpty) return setState(() => _err = 'Chagua au andika bidhaa');
    if (q < 1) return setState(() => _err = 'Jaza idadi');
    if (p < 1) return setState(() => _err = 'Jaza bei');
    if (d > p) return setState(() => _err = 'Punguzo ni kubwa kuliko bei');
    final v = _sel;
    Navigator.of(context).pop((
      variantId: v != null && v.name == name ? v.id : '',
      name: name,
      qty: q,
      price: p,
      discount: d,
      buying: v?.buying ?? 0,
    ));
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DialogHeader('Ongeza bidhaa', over: 'Risiti Na. ${widget.number}', sub: 'Risiti ni ile ile — namba haibadiliki'),
              const SizedBox(height: 14),
              Field(
                  label: 'Bidhaa',
                  controller: _q,
                  hint: 'Mf. Mkoba wa ngozi',
                  onChanged: (_) {
                    if (_sel != null) {
                      setState(() => _sel = null);
                    } else {
                      setState(() {});
                    }
                  }),
              if (_loading)
                const Padding(padding: EdgeInsets.only(top: 8), child: DotsLoader(size: 5))
              else if (_matches.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: C.cardLine),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final (i, v) in _matches.indexed)
                        InkWell(
                          onTap: () => _pick(v),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                                border: i == _matches.length - 1
                                    ? null
                                    : const Border(bottom: BorderSide(color: Color(0xFFF1F3F5)))),
                            child: Row(children: [
                              Expanded(
                                child: Text(v.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              ),
                              Text(money(v.selling),
                                  style: const TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w700, color: C.blue, fontFeatures: tabular)),
                              const SizedBox(width: 10),
                              Text('zipo ${v.qty}', style: const TextStyle(fontSize: 11.5, color: C.muted)),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                )
              else if (_q.text.trim().length >= 2 && _sel == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Hakuna kwenye stock — itaandikwa kama bidhaa mpya',
                      style: TextStyle(fontSize: 11.5, color: C.muted)),
                ),
              if (_sel != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0xFFE0F2FE), borderRadius: BorderRadius.circular(8)),
                    child: Row(children: [
                      const AppIcon(AppIcons.check, size: 14, color: C.blue),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('Kwenye stock: ${_sel!.qty} · bei ${money(_sel!.selling)}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.blue)),
                      ),
                    ]),
                  ),
                ),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 100, child: Field(label: 'Idadi', controller: _qty, number: true, onChanged: (_) => setState(() {}))),
                const SizedBox(width: 10),
                Expanded(
                    child: Field(label: 'Bei', controller: _price, money: true, onChanged: (_) => setState(() {}))),
              ]),
              const SizedBox(height: 10),
              Field(label: 'Punguzo (kwa kila kimoja)', controller: _disc, money: true, hint: '0',
                  onChanged: (_) => setState(() {})),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_err!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.red)),
                ),
              const SizedBox(height: 12),
              _DialogTotal('Jumla ya mstari', money(_total)),
              const SizedBox(height: 14),
              Row(children: [
                SmallButton('Ghairi', color: C.muted, onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                SmallButton('Ongeza', filled: true, height: 34, onTap: _save),
              ]),
            ]),
          ),
        ),
      );
}

/// Mteja wa risiti: jina · simu · mahali (PATCH /receipts/{id}).
class _CustomerDialog extends StatefulWidget {
  final Receipt receipt;
  const _CustomerDialog({required this.receipt});
  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  late final _name = TextEditingController(text: widget.receipt.customerName);
  late final _phone = TextEditingController(text: widget.receipt.customerPhone);
  late final _place = TextEditingController(text: widget.receipt.customerAddress);

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            DialogHeader('Mteja', over: 'Risiti Na. ${widget.receipt.number}'),
            const SizedBox(height: 14),
            Field(label: 'Jina', controller: _name),
            const SizedBox(height: 10),
            Field(label: 'Simu', controller: _phone, number: true),
            const SizedBox(height: 10),
            Field(label: 'Mahali', controller: _place),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              SmallButton('Funga', color: C.muted, onTap: () => Navigator.of(context).pop()),
              const SizedBox(width: 10),
              SmallButton('Hifadhi',
                  filled: true,
                  onTap: () => Navigator.of(context)
                      .pop((name: _name.text, phone: _phone.text, address: _place.text))),
            ]),
          ]),
        ),
      );
}
