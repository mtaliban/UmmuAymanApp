import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../api/api.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/home_bus.dart';
import '../widgets/app_icons.dart';
import '../widgets/app_nav.dart';
import '../widgets/swipe_to_delete.dart';
import '../widgets/ui.dart';
import '../widgets/undo_delete.dart';

/// UKURASA WA BIDHAA (K1 · S04, S05, S07–S09, S12, S13)
///  - Kichwa: ← · jina · "aina 4" / "haina aina" · + Aina (kama ina aina)
///  - Zipo · Mtaji · Faida ukiuza
///  - Kadi za aina (CHAGUO A): ZIPO · BUYING · SELLING · FAIDA
///  - Gusa kadi → dirisha: Ongeza idadi · Buying · Selling · "Zitakuwa N"
///  - Kufuta: kadi ya aina kusukumwa, "Futa" ndani ya dirisha, au "Futa bidhaa"
///    chini ya ukurasa; makosa yanaonekana ndani ya dirisha
class ProductScreen extends StatefulWidget {
  final String productId;
  final StockProduct? initial;
  const ProductScreen({super.key, required this.productId, this.initial});
  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> with UndoDelete {
  late StockProduct? _p = widget.initial;
  Object? _error;
  String? _hl;
  String? _selected;
  bool _adding = false;

  // Kuchagua aina (kugandamiza kadi) kisha kufuta zilizochaguliwa — moja
  // baada ya nyingine, kama kwenye Stock na Risiti.
  bool _picking = false, _deletingMany = false;
  final Set<String> _picked = {};

  /// Scroll ya orodha pekee (fomu ni ya Stack, haiscroll nayo).
  final _list = ScrollController();

  /// Urefu HALISI wa fomu kwenye fremu (hupimwa, haukadiriwi) — orodha
  /// inapata padding sawa nao ili kadi ya mwisho iscroll hadi juu ya fomu.
  double _formH = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await Api.i.stockProduct(widget.productId);
      if (mounted) {
        setState(() {
          _p = p;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    flushDelete(); // ukiondoka ukurasani → kilichosubiri kufutwa kinafutwa sasa
    _list.dispose();
    super.dispose();
  }

  /// Aina zinazoonekana = zilizopo − zilizofichwa (zinasubiri kufutwa).
  List<StockVariant> get _vs => (_p?.variants ?? const <StockVariant>[]).where((v) => !hidden.contains(v.id)).toList();
  int get _sQty => _vs.fold(0, (a, v) => a + (v.qty < 0 ? 0 : v.qty));
  int get _sCap => _vs.fold(0, (a, v) => a + (v.qty < 0 ? 0 : v.qty) * v.buying);
  int get _sProf => _vs.fold(0, (a, v) => a + (v.qty < 0 ? 0 : v.qty) * (v.selling - v.buying));

  /// Kufuta bidhaa nzima na aina zake (K6) — kurudi Stock baada ya kufanikiwa.
  Future<void> _deleteProduct() async {
    final p = _p;
    if (p == null) return;
    final ok = await confirmDelete(
      context,
      title: 'Futa ${p.name}?',
      message: p.hasVariants
          ? '${p.name} na aina zake ${_vs.length} zitafutwa kwenye stock. Mauzo na risiti za zamani hazigusi.'
          : '${p.name} itafutwa kwenye stock. Mauzo na risiti za zamani hazigusi.',
    );
    if (!ok || !mounted) return;
    try {
      await Api.i.deleteStockProduct(p.id);
      if (!mounted) return;
      HomeBus.refresh();
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showErrorDialog(context, e is ApiException ? e.message : 'Hakuna mtandao — jaribu tena');
    }
  }

  /// Kufuta aina moja tu (K5).
  void _deleteVariant(StockVariant v) => softDelete<StockProduct>(
        id: v.id,
        text: '${v.name} imefutwa',
        api: () => Api.i.deleteStockVariant(v.id),
        onDone: (np) => _p = np,
      );

  // --------------------------------------------------- kufuta aina kwa wingi

  /// Namba ya uteuzi (1, 2, 3 …) kwa aina zilizochaguliwa.
  int? _pickNo(String id) {
    final i = _picked.toList().indexOf(id);
    return i < 0 ? null : i + 1;
  }

  /// Gandamiza kadi ya aina → unaanza kuchagua; gusa tena kuachana nayo.
  void _togglePick(String id) {
    if (_deletingMany) return;
    setState(() {
      if (!_picking) {
        _picking = true;
        _picked
          ..clear()
          ..add(id);
        return;
      }
      if (!_picked.remove(id)) _picked.add(id);
      if (_picked.isEmpty) _picking = false;
    });
  }

  void _cancelPick() => setState(() {
        _picking = false;
        _picked.clear();
      });

  /// Futa aina zilizochaguliwa — MOJA baada ya nyingine (K5 kwa kila moja).
  Future<void> _deletePicked() async {
    if (_picked.isEmpty || _deletingMany) return;
    final vs = _vs.where((v) => _picked.contains(v.id)).toList();
    if (vs.isEmpty) return;
    final ok = await confirmDelete(
      context,
      title: vs.length == 1 ? 'Futa ${vs.first.name}?' : 'Futa aina ${vs.length}?',
      message: vs.length == 1
          ? '${vs.first.name} itaondolewa kwenye stock. Mauzo na risiti za zamani hazigusi.'
          : 'Zitaondolewa kwenye stock moja baada ya nyingine. Mauzo na risiti za zamani hazigusi.',
    );
    if (!ok || !mounted) return;
    setState(() => _deletingMany = true);
    StockProduct? last;
    try {
      for (final v in vs) {
        last = await Api.i.deleteStockVariant(v.id);
      }
      if (mounted) HomeBus.refresh();
    } catch (e) {
      if (mounted) showErrorDialog(context, e is ApiException ? e.message : 'Hakuna mtandao — jaribu tena');
    } finally {
      if (mounted) {
        setState(() {
          if (last != null) _p = last;
          _deletingMany = false;
          _picking = false;
          _picked.clear();
        });
        if (last == null) _load();
      }
    }
  }

  /// Fomu ilipimwa upya (kibodi, hitilafu, nafasi iliyobaki): sasisha padding.
  void _measureForm(Size s) {
    if (!mounted || (s.height - _formH).abs() < .5) return;
    setState(() => _formH = s.height);
  }

  void _mark(String id) {
    setState(() => _hl = id);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hl = null);
    });
  }

  /// "+ Aina": fomu inafungukia ndani ya ukurasa (si dirisha) ili menyu ya chini
  /// ibaki. API na hesabu ni zile zile.
  void _addType() {
    if (_adding) return;
    setState(() {
      _selected = null;
      _adding = true;
    });
  }

  void _variantAdded(StockProduct np) {
    final old = _p?.variants ?? const <StockVariant>[];
    final added = np.variants.where((v) => !old.any((x) => x.id == v.id)).toList();
    // Fomu inabaki wazi (kama Mauzo) ili uongeze aina nyingine mfululizo;
    // inafungwa tu kwa ✕.
    setState(() => _p = np);
    if (added.isNotEmpty) {
      _mark(added.first.id);
      _scrollToNewVariant();
    }
  }

  /// Sogeza orodha hadi mwisho BAADA ya aina mpya kuwa kwenye fremu.
  /// Padding ya chini ya orodha ni urefu wa fomu, kwa hiyo mwisho wa orodha
  /// = kadi mpya ikiwa kikamilifu juu ya fomu.
  void _scrollToNewVariant([int tries = 8]) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_list.hasClients) return;
        final pos = _list.position;
        // Fremu ya kwanza baada ya setState inaweza kuwa bado inapima ukubwa.
        if (!pos.hasContentDimensions) {
          if (tries > 0) _scrollToNewVariant(tries - 1);
          return;
        }
        _list.animateTo(pos.maxScrollExtent,
            duration: const Duration(milliseconds: 340), curve: Curves.easeOutCubic);
      });

  Future<void> _edit(StockVariant v) async {
    final p = _p;
    if (p == null) return;
    setState(() => _selected = v.id);
    final np = await showEntryDialog<StockProduct>(context, builder: (_) => _EditVariantDialog(v));
    if (!mounted) return;
    setState(() => _selected = null);
    if (np == null) return;
    setState(() => _p = np);
    _mark(v.id);
    HomeBus.refresh(); // K4 imebadilisha stock — Nyumbani ipakie upya
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: pageBar(
        p?.name ?? '',
        subtitle: p == null ? null : (p.hasVariants ? 'aina ${_vs.length}' : 'haina aina'),
        // Kurudi mraba 42 kando ya jina 24, kila kitu kimeshuka 44px.
        flatBack: true,
        // "+ Aina" kwa kawaida; wakati wa kuchagua: Ghairi + Futa n.
        action: _picking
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
            : ((p?.hasVariants ?? false) ? HeaderButton('+ Aina', onTap: _addType) : null),
      ),
      bottomNavigationBar: const AppNav(index: 2),
      body: _error != null
          ? ErrorView(_error!, onRetry: _load)
          : p == null
              ? const Loading()
              : _body(p),
    );
  }

  Widget _body(StockProduct p) {
    final empty = p.hasVariants && _vs.isEmpty;
    return LayoutBuilder(builder: (context, cons) {
      // Fomu ina urefu wa nafasi iliyobaki (ukiachia kibodi), hivyo haikatwi.
      final maxForm = (cons.maxHeight - 24).clamp(140.0, 640.0);
      // Nafasi chini ya orodha = urefu HALISI wa fomu + 10 (ukingo wake wa
      // chini) + 12 (nafasi ya kupumua) ili kadi ya mwisho iscroll hadi juu
      // ya fomu. Fomu ikiwa wazi, nafasi ya kawaida ya ukurasa inabaki.
      final bottomPad = _adding ? _formH + 22 : 120.0;
      return Stack(children: [
        ListView(
          controller: _list,
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPad),
          children: [
            _ThreeStat(qty: _sQty, capital: _sCap, profit: _sProf),
            SectionTitle(p.hasVariants ? 'Aina' : 'Taarifa',
                trailing: p.hasVariants ? '${p.variants.length}' : null, padding: const EdgeInsets.fromLTRB(2, 18, 2, 10)),
            // S07: bidhaa yenye aina lakini bado tupu
            if (empty && !_adding) const _NoVariants(),
            for (final (i, v) in _vs.indexed) ...[
              SwipeToDelete(
                // Bidhaa isiyo na aina: kadi yake haisukumwi (inafutwa kwenye Stock).
                enabled: p.hasVariants && _selected == null && !_adding && !_picking,
                onDeleted: () => _deleteVariant(v),
                child: _VariantCard(
                  v,
                  rank: i + 1,
                  highlight: v.id == _hl || v.id == _selected || v.id == restoredId || _picked.contains(v.id),
                  selecting: _picking,
                  pickedNo: _pickNo(v.id),
                  onLongPress: (p.hasVariants && _selected == null && !_adding) ? () => _togglePick(v.id) : null,
                  onTap: () => _picking ? _togglePick(v.id) : _edit(v),
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 18),
            // Kitufe cha kufuta bidhaa: upana kamili, jekundu hafifu chenye
            // mpaka mwembamba — kiko mbali na vitendo vya kawaida ili
            // kisigusiwe kwa bahati mbaya.
            Box(
              radius: 12,
              color: C.redSoft,
              border: C.redLine,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              onTap: (_picking || _deletingMany) ? null : _deleteProduct,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: C.redLine, width: 1.2),
                  ),
                  child: const Center(child: AppIcon(AppIcons.trash, size: 15, color: C.red)),
                ),
                const SizedBox(width: 10),
                const Text('Futa bidhaa',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: C.red, letterSpacing: .2)),
              ]),
            ),
          ],
        ),
        undoBar(),
        // Fomu inakaa chini juu ya menyu, sawa na Mauzo — hivyo ulichoongeza
        // kinaonekana kikiongezeka kwenye orodha badala ya kufichwa.
        // Scaffold inapunguza ukurasa kwa urefu wa keyboard, hivyo "bottom: 10"
        // inatosha — fomu haipandi mara mbili na sehemu zake zote zinaonekana.
        if (_adding)
          AnimatedPositioned(
            duration: const Duration(milliseconds: 180),
            left: 12,
            right: 12,
            bottom: 10,
            child: _MeasureSize(
              onSize: _measureForm,
              child: Container(
                constraints: BoxConstraints(maxHeight: maxForm),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [BoxShadow(color: Color(0x2E111827), blurRadius: 24, offset: Offset(0, 8))],
                ),
                child: _NewVariantCard(p: p, onSaved: _variantAdded, onClose: () => setState(() => _adding = false)),
              ),
            ),
          ),
      ]);
    });
  }
}

/// Zipo · Mtaji · Faida ukiuza (bluu)
class _ThreeStat extends StatelessWidget {
  final int qty, capital, profit;
  const _ThreeStat({required this.qty, required this.capital, required this.profit});
  @override
  // Kadi inajipima kwa maudhui yake: hakuna nafasi tupu chini (label moja
  // kwa mstari, namba 18 w700, padding 10 juu/chini).
  Widget build(BuildContext context) => Box(
        radius: 14,
        border: C.rule,
        child: IntrinsicHeight(
          child: Row(children: [
            Expanded(child: _cell('Zipo', '$qty', false)),
            const VerticalDivider(width: 1, thickness: 1, color: C.rule),
            Expanded(child: _cell('Mtaji', money(capital), false)),
            const VerticalDivider(width: 1, thickness: 1, color: C.rule),
            Expanded(child: _cell('Faida ukiuza', money(profit), true)),
          ]),
        ),
      );

  Widget _cell(String label, String value, bool blue) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.label),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, style: Txt.stat.copyWith(color: blue ? C.profit : C.ink)),
          ),
        ]),
      );
}

/// Kadi ya aina: safu 62 : 100 : 100 : 100, nafasi 12, namba ndani ya FittedBox
class _VariantCard extends StatelessWidget {
  final StockVariant v;
  final int rank;
  final bool highlight;

  /// Wakati wa kuchagua: namba ya kadi inakuwa duara la uteuzi.
  final bool selecting;
  final int? pickedNo;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const _VariantCard(this.v,
      {required this.rank,
      required this.highlight,
      this.selecting = false,
      this.pickedNo,
      required this.onTap,
      this.onLongPress});

  Widget _cell(String label, String value, {bool blue = false}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.label),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, style: Txt.stat.copyWith(color: blue ? C.profit : C.ink)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => Box(
        radius: 12,
        color: highlight ? C.blue3 : null,
        border: highlight ? C.blue : C.rule,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: selecting
                  ? PickBadge(no: pickedNo)
                  : Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: C.rankBg, shape: BoxShape.circle),
                      child: Text('$rank', style: Txt.badge),
                    ),
            ),
            Expanded(
              child: Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.item),
            ),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 62, child: _cell('ZIPO', '${v.qty}')),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: _cell('BUYING', money(v.buying))),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: _cell('SELLING', money(v.selling))),
            const SizedBox(width: 12),
            Expanded(flex: 100, child: _cell('FAIDA', money(v.profitEach), blue: true)),
          ]),
        ]),
      );
}

/// S05 / S13: Ongeza idadi · Buying · Selling · Zitakuwa N
class _EditVariantDialog extends StatefulWidget {
  final StockVariant v;
  const _EditVariantDialog(this.v);
  @override
  State<_EditVariantDialog> createState() => _EditVariantDialogState();
}

class _EditVariantDialogState extends State<_EditVariantDialog> {
  /// Idadi tayari ina idadi iliyopo SASA, na imechaguliwa yote:
  /// ukiandika 1 inachukua nafasi ya 9 (idadi inabadilishwa, haiongezwi).
  late final _qty = TextEditingController(text: '${widget.v.qty}');
  late final _buy = TextEditingController(text: money(widget.v.buying));
  late final _sell = TextEditingController(text: money(widget.v.selling));
  final _fQty = FocusNode(), _fBuy = FocusNode(), _fSell = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _qty.selection = TextSelection(baseOffset: 0, extentOffset: _qty.text.length);
    // Kisanduku kikiguswa, dirisha linajisogeza hadi kionekane juu ya kibodi.
    for (final f in [_fQty, _fBuy, _fSell]) {
      f.addListener(() => keepFieldInView(f));
    }
  }

  /// Hifadhi inawaka tu kama kimoja kati ya Idadi, Buying au Selling kimebadilika.
  bool get _changed {
    if (_busy || _qty.text.isEmpty) return false;
    final q = parseMoney(_qty.text), b = parseMoney(_buy.text), s = parseMoney(_sell.text);
    return s >= 1 && (q != widget.v.qty || b != widget.v.buying || s != widget.v.selling);
  }

  /// K5 — futa aina hii (stock inaondolewa kabisa).
  Future<void> _delete() async {
    final v = widget.v;
    final ok = await confirmDelete(
      context,
      title: 'Futa ${v.name}?',
      message: '${v.name} itaondolewa kwenye stock. Mauzo na risiti za zamani hazigusi.',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final np = await Api.i.deleteStockVariant(v.id);
      if (mounted) Navigator.pop(context, np);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final v = widget.v;
    final q = parseMoney(_qty.text), b = parseMoney(_buy.text), s = parseMoney(_sell.text);
    if (_qty.text.isEmpty) {
      setState(() => _error = 'Jaza idadi');
      return;
    }
    if (s < 1) {
      setState(() => _error = 'Jaza selling');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // K4: qty ni idadi mpya KAMILI; tunatuma vilivyobadilika tu.
      final np = await Api.i.editStockVariant(v.id, qty: q != v.qty ? q : null, buying: b != v.buying ? b : null, selling: s != v.selling ? s : null);
      if (mounted) Navigator.pop(context, np);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EntryHeader(v.name),
        const SizedBox(height: 4),
        Text('Zipo sasa ${v.qty}', style: const TextStyle(fontSize: 11.5, color: C.muted)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          DialogField(
              label: 'Idadi',
              controller: _qty,
              focus: _fQty,
              number: true,
              width: 84,
              align: TextAlign.center,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _fBuy.requestFocus()),
          const SizedBox(width: 8),
          DialogField(
              label: 'Buying',
              controller: _buy,
              focus: _fBuy,
              money: true,
              width: 86,
              align: TextAlign.center,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _fSell.requestFocus()),
          const SizedBox(width: 8),
          DialogField(
              label: 'Selling',
              controller: _sell,
              focus: _fSell,
              money: true,
              width: 86,
              align: TextAlign.center,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save()),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          SmallButton(
            'Futa',
            color: C.red,
            icon: const AppIcon(AppIcons.trash, size: 15, color: C.red),
            onTap: _busy ? null : _delete,
          ),
          const Spacer(),
          PrimaryButton('Hifadhi', busy: _busy, onTap: _changed ? _save : null),
        ]),
        if (_error != null) ErrorText(_error!),
      ]),
    );
  }
}

/// S07: bidhaa yenye aina lakini bado tupu
class _NoVariants extends StatelessWidget {
  const _NoVariants();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(color: C.blue2, shape: BoxShape.circle),
            child: const Center(child: AppIcon(AppIcons.package, size: 28, color: C.text)),
          ),
          const SizedBox(height: 16),
          const Text('Hakuna aina bado', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
      );
}

/// Hupima urefu halisi wa mtoto wake baada ya layout na kuurudisha kwa
/// `onSize`. Hutumika kupata urefu wa fomu badala ya namba ya kubahatisha.
class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _MeasureSize({required this.onSize, required super.child});

  @override
  _RenderMeasureSize createRenderObject(BuildContext context) => _RenderMeasureSize(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureSize renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onSize);
  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    final s = size;
    // Tunaripoti tu ikibadilika — setState ya kila fremu ingesababisha mzunguko.
    if (s == _last) return;
    _last = s;
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(s));
  }
}

/// S08: Aina mpya ya {bidhaa} — fomu ndani ya ukurasa (menyu ya chini inabaki).
/// Idadi na Buying mstari mmoja; Selling mstari unaofuata kama kwenye Mauzo.
class _NewVariantCard extends StatefulWidget {
  final StockProduct p;
  final ValueChanged<StockProduct> onSaved;
  final VoidCallback onClose;
  const _NewVariantCard({required this.p, required this.onSaved, required this.onClose});
  @override
  State<_NewVariantCard> createState() => _NewVariantCardState();
}

class _NewVariantCardState extends State<_NewVariantCard> {
  final _name = TextEditingController(), _qty = TextEditingController(), _buy = TextEditingController(), _sell = TextEditingController();
  final _fName = FocusNode(), _fQty = FocusNode(), _fBuy = FocusNode(), _fSell = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Kisanduku kikiguswa, kadi inajisogeza hadi kionekane juu ya kibodi.
    for (final f in [_fName, _fQty, _fBuy, _fSell]) {
      f.addListener(() => keepFieldInView(f));
    }
  }

  bool get _canSave => !_busy && _name.text.trim().isNotEmpty && _qty.text.isNotEmpty && _buy.text.isNotEmpty && parseMoney(_sell.text) > 0;

  @override
  void dispose() {
    for (final c in [_name, _qty, _buy, _sell]) {
      c.dispose();
    }
    for (final f in [_fName, _fQty, _fBuy, _fSell]) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final np = await Api.i.addStockVariant(widget.p.id,
          name: _name.text.trim(), qty: parseMoney(_qty.text), buying: parseMoney(_buy.text), selling: parseMoney(_sell.text));
      if (!mounted) return;
      widget.onSaved(np);
      // Fomu inabaki wazi kwa aina inayofuata (inafunbugwa kwa ✕ pekee).
      for (final c in [_name, _qty, _buy, _sell]) {
        c.clear();
      }
      _fName.requestFocus();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Box(
      radius: 12,
      border: C.cardLine,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      // Kadi haizidi nafasi iliyopo; ikiwa ndogo, inajisogeza yenyewe.
      child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('Aina mpya ya ${widget.p.name}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: C.text)),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: widget.onClose,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: C.soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.line)),
              child: const Icon(Icons.close_rounded, size: 16, color: C.text),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        DialogField(
          controller: _name,
          focus: _fName,
          hint: 'Jina la aina...',
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _fQty.requestFocus(),
        ),
        const SizedBox(height: 12),
        // Mstari 1: Idadi · Buying
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 2,
            child: DialogField(label: 'Idadi', controller: _qty, focus: _fQty, number: true, hint: '0', align: TextAlign.center, onChanged: (_) => setState(() {}), onSubmitted: (_) => _fBuy.requestFocus()),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: DialogField(label: 'Buying', controller: _buy, focus: _fBuy, money: true, hint: '0', align: TextAlign.center, onChanged: (_) => setState(() {}), onSubmitted: (_) => _fSell.requestFocus()),
          ),
        ]),
        const SizedBox(height: 10),
        // Mstari 2: Selling · Hifadhi
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 4,
            child: DialogField(label: 'Selling', controller: _sell, focus: _fSell, money: true, hint: '0', align: TextAlign.center, onChanged: (_) => setState(() {}), onSubmitted: (_) => _save()),
          ),
          const SizedBox(width: 10),
          PrimaryButton('Hifadhi', onTap: _canSave ? _save : null, busy: _busy),
        ]),
        if (_error != null) ErrorText(_error!),
      ])),
    );
  }
}
