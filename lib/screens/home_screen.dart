import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/live.dart';
import '../api/outbox.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/home_bus.dart';
import '../widgets/app_icons.dart';
import '../widgets/change_pin_dialog.dart';
import '../widgets/day_picker_dialog.dart';
import '../widgets/offline_note.dart';
import '../widgets/sale_card.dart';
import '../widgets/table.dart';
import '../widgets/ui.dart';
import 'pin_screen.dart';

/// NYUMBANI — muhtasari wa siku ya mwisho yenye mauzo.
///
/// API MOJA TU: GET /home (bila vigezo) au GET /home?date=YYYY-MM-DD.
/// Kitufe cha tarehe kwenye kichwa kinabadilisha siku; "Leo" ya kalenda
/// inarudisha siku ya leo. Jibu:
///   {"day": "2026-11-20" | null,
///    "summary": {sales, capital, expenses, product_profit, net},
///    "top": [{name, qty, selling, sales, capital, profit, out_of_stock}],
///    "expenses": [{name, amount}]}
///
/// `day == null` -> H1 (hakuna mauzo bado).
/// Ukurasa huu hauna sehemu ya risiti; bidhaa za risiti zimo ndani ya `top`.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeState();
}

class _HomeState extends State<HomeScreen> with WidgetsBindingObserver {
  HomeData? _h;
  bool _loaded = false;
  bool _offline = false;

  /// Siku inayoonyeshwa (YYYY-MM-DD); leo ndiyo ya kwanza.
  String _day = todayIso();
  bool get _isToday => _day == todayIso();
  Shop? _shop;
  StreamSubscription<void>? _bus;
  StreamSubscription<void>? _live;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Mauzo/Risiti zikibadilisha kitu -> HomeBus.refresh() -> pakia upya.
    _bus = HomeBus.stream.listen((_) => _load());
    // Data mpya imefika (cache ilionyeshwa kwanza) → ipakie upya.
    _live = Live.refresh.listen((_) {
      if (mounted) _load();
    });
    _load();
    // Jina la duka kwa menyu ya ⋮
    Api.i.shop().then((s) {
      if (mounted) setState(() => _shop = s);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _bus?.cancel();
    _live?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// App ikirudi kutoka background -> GET /home upya.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final isToday = _isToday;
    try {
      final h = await Api.i.home(date: isToday ? null : _day);
      if (!mounted) return;
      setState(() {
        _h = h;
        _offline = false;
        _loaded = true;
      });
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        _toPin();
        return;
      }
      // Kumbukumbu ya bila mtandao ni ya leo tu.
      final c = isToday ? await Api.i.lastHome() : null;
      if (!mounted) return;
      setState(() {
        _h = c;
        _offline = c == null; // data ya kumbukumbu ikiwepo, ionyeshwe
        _loaded = true;
      });
    }
  }

  /// Kitufe cha tarehe: 📅 Jumatano, 29 Nov 2026 ▾
  /// Tarehe inaonyesha siku ya data iliyopakiwa. `GET /home` bila tarehe
  /// hurudisha siku ya mwisho yenye mauzo — ikiwa leo hakuna mauzo bado,
  /// ni jana; kichwa kisidai leo wakati kadi ni ya jana.
  Widget _dateChip() {
    final d = _h?.day ?? DateTime.parse(_day);
    final isToday = dayOnly(d) == dayOnly(DateTime.now());
    final txt = isToday ? dateLong(d) : '${d.day} ${monthShort(d)} ${d.year}';
    return InkWell(
      onTap: _pickDay,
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

  Future<void> _pickDay() async {
    // Fungua kwenye siku inayoonekana (si `_day` ambayo inaweza kuwa leo tupu).
    final shown = _h?.day;
    final p = await DayPickerDialog.show(context, shown == null ? _day : iso(shown));
    if (p == null || p == _day || !mounted) return;
    setState(() {
      _day = p;
      _h = null;
      _loaded = false;
      _offline = false;
    });
    await _load();
  }

  void _toPin() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const PinScreen()), (_) => false);
  }

  /// Toka: papo hapo — token na cache zote zinafutwa, app inarudi kwenye PIN.
  /// Hakuna dirisha la kuthibitisha (K3). Kama kuna vitendo bado havijatumwa,
  /// maneno mekundu yanaonekana kwanza na foleni haifutwi (Awamu 2).
  Future<void> _logout() async {
    if (!Outbox.isEmpty) {
      await showCenterDialog<void>(
        context,
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Mauzo ${Outbox.length} bado hayajatumwa — washa mtandao',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.red),
            ),
            const SizedBox(height: 14),
            Align(alignment: Alignment.centerRight, child: SmallButton('Sawa', onTap: () => Navigator.of(c).pop())),
          ]),
        ),
      );
      if (!mounted) return;
    }
    Api.i.logout(); // haisubiri jibu — kutoka hakutegemei mtandao
    _toPin();
  }

  @override
  Widget build(BuildContext context) {
    final h = _h;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: pageBar(
        'Nyumbani',
        subtitleWidget: _dateChip(),
        action: HomeMenu(shop: _shop, onLogout: _logout),
      ),
      // Nyeupe wakati inapakia (hakuna mzunguko).
      body: Column(children: [
        const OfflineNote(),
        Expanded(
          child: !_loaded
              ? const SizedBox.expand()
              : _offline
                  ? _Offline(onRetry: _load)
                  : h == null || _empty(h)
                      ? Center(child: _NoSales(isToday: _isToday, day: h?.day ?? DateTime.parse(_day)))
                      : RefreshIndicator(color: C.blue, onRefresh: _load, child: _body(h)),
        ),
      ]),
    );
  }

  /// Siku haina kitu kabisa (mauzo 0 na gharama 0) → "Hakuna mauzo",
  /// si majedwali ya sifuri.
  bool _empty(HomeData h) => h.day == null || (h.summary.sales == 0 && h.summary.expenses == 0);

  Widget _body(HomeData h) {
    final day = h.day!;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
      SectionTitle(dayLabel(day), padding: const EdgeInsets.fromLTRB(2, 0, 2, 10)),
      _Summary(h.summary),
      const SizedBox(height: 24),
      _ProductCards(rows: h.top),
      const SizedBox(height: 26),
      ExpenseTable(rows: h.expenses, total: h.summary.expenses),
      const SizedBox(height: 26),
      _ProfitTable(h.summary),
    ]);
  }
}

/// MAUZO YA JUMAMOSI, 21 NOV · LEO   (jana -> · JANA; siku za nyuma -> bila kiambishi)
String dayLabel(DateTime d, {String lead = 'MAUZO YA'}) {
  final t = dayOnly(DateTime.now());
  final diff = t.difference(dayOnly(d)).inDays;
  const days = ['JUMATATU', 'JUMANNE', 'JUMATANO', 'ALHAMISI', 'IJUMAA', 'JUMAMOSI', 'JUMAPILI'];
  const months = ['JAN', 'FEB', 'MAC', 'APR', 'MEI', 'JUN', 'JUL', 'AGO', 'SEP', 'OKT', 'NOV', 'DES'];
  final base = '$lead ${days[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';
  if (diff <= 0) return '$base · LEO';
  if (diff == 1) return '$base · JANA';
  return base;
}

/// H1 — bado hakuna mauzo yoyote (au siku iliyochaguliwa haina mauzo)
class _NoSales extends StatelessWidget {
  final bool isToday;
  final DateTime day;
  const _NoSales({required this.isToday, required this.day});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(color: C.blue2, shape: BoxShape.circle),
            child: const Center(child: AppIcon(AppIcons.house, size: 28, color: C.text)),
          ),
          const SizedBox(height: 16),
          Text(isToday ? 'Bado hakuna mauzo' : 'Hakuna mauzo tarehe hii',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 6),
          Text(
              isToday
                  ? 'Ukiandika mauzo kwenye ukurasa wa Mauzo,\nyataonekana hapa.'
                  : 'Hakuna kilichouzwa ${dateLong(day)}.\nBonyeza tarehe juu kubadilisha siku.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: C.label, height: 1.5)),
        ]),
      );
}

/// Hakuna mtandao na hakuna data ya kumbukumbu
class _Offline extends StatelessWidget {
  final Future<void> Function() onRetry;
  const _Offline({required this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Hakuna mtandao', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: C.label)),
          const SizedBox(height: 12),
          SmallButton('Jaribu tena', onTap: onRetry),
        ]),
      );
}

/// Kadi ya faida: namba kubwa ya FAIDA HALISI pamoja na maneno yake,
/// kisha safu tatu — Mauzo · Mtaji · Gharama (kila moja na ikoni na "Sh").
class _Summary extends StatelessWidget {
  final Summary s;
  const _Summary(this.s);

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.rule, width: .8),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: Column(children: [
              const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.trending_up_rounded, size: 16, color: C.profit),
                SizedBox(width: 6),
                Text('Faida halisi', style: Txt.label),
              ]),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(money(s.net), style: Txt.big),
                    const SizedBox(width: 6),
                    const Text('Shilingi', style: Txt.label),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(amountInWords(s.net),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: C.ink)),
            ]),
          ),
          const Divider(height: .8, thickness: .8, color: C.line),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Stat(icon: Icons.shopping_cart_outlined, label: 'Mauzo', value: s.sales),
              const VerticalDivider(width: .8, thickness: .8, color: C.line),
              _Stat(icon: Icons.account_balance_wallet_outlined, label: 'Mtaji', value: s.capital),
              const VerticalDivider(width: .8, thickness: .8, color: C.line),
              _Stat(icon: Icons.receipt_long_outlined, label: 'Gharama', value: s.expenses),
            ]),
          ),
        ]),
      );
}

/// Safu moja ya kadi: ikoni · jina, namba (inapungua ikiwa ndefu), "Sh".
class _Stat extends StatelessWidget {
  final IconData icon;
  final String label;
  final int value;
  const _Stat({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 14, color: C.label),
              const SizedBox(width: 4),
              Text(label, style: Txt.label),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(money(value), style: Txt.value),
            ),
            const SizedBox(height: 2),
            const Text('Sh', style: Txt.label),
          ]),
        ),
      );
}

/// MAUZO YA BIDHAA: kadi kama zile za Mauzo — namba yenye duara hafifu,
/// jina, kisha IDADI · SELLING · BUYING · FAIDA.
class _ProductCards extends StatelessWidget {
  final List<TopItem> rows;
  const _ProductCards({required this.rows});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const TblHead('Mauzo ya bidhaa'),
        const SizedBox(height: 8),
        for (final (i, r) in rows.indexed)
          SaleCard(
            rank: i + 1,
            title: r.name,
            profit: r.profit,
            cols: [
              ('IDADI', '${r.qty}'),
              ('SELLING', money(r.selling)),
              ('BUYING', money(r.qty == 0 ? 0 : (r.capital / r.qty).round())),
              ('FAIDA', money(r.profit)),
            ],
          ),
      ]);
}

/// HESABU YA FAIDA: faida ya bidhaa − gharama = FAIDA HALISI (bluu).
class _ProfitTable extends StatelessWidget {
  final Summary s;
  const _ProfitTable(this.s);

  static const _cell = Txt.cell;
  static const _amount = Txt.amount;

  @override
  Widget build(BuildContext context) {
    const bottom = Border(bottom: BorderSide(color: C.rule));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const TblHead('Hesabu ya faida'),
      Tbl.frame([
        Tbl.pair(const Text('MAELEZO', style: TblHead.col), 'KIASI (SH)', TblHead.amount,
            bg: C.headBg, border: bottom, vpad: 10),
        Tbl.pair(const Text('Faida ya bidhaa', style: _cell), money(s.productProfit), _amount, border: bottom),
        Tbl.pair(const Text('Toa: Jumla ya gharama', style: _cell), money(s.expenses), _amount, border: bottom),
        Tbl.pair(
          const Text('FAIDA HALISI', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.netInk)),
          money(s.net),
          const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.profit, fontFeatures: tabular),
          bg: C.netBg,
          vpad: 15,
        ),
      ]),
    ]);
  }
}

/// K1 — menyu ya ⋮: duka (jina + simu) · Badilisha PIN · Toka.
class HomeMenu extends StatelessWidget {
  final Shop? shop;
  final VoidCallback onLogout;
  const HomeMenu({super.key, this.shop, required this.onLogout});

  static const _blueSoft = Color(0xFFE0F2FE);
  static const _redSoft = Color(0xFFFEE2E2);
  static const _line = Color(0xFFF1F3F5);

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert_rounded, color: C.text),
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 10,
        shadowColor: Colors.black26,
        offset: const Offset(0, 46),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 262),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFEEF0F3)),
        ),
        onSelected: (v) {
          if (v == 'pin') ChangePinDialog.show(context);
          if (v == 'out') onLogout();
        },
        itemBuilder: (_) => [
          // Kichwa: jina la duka (haibonyezeki)
          PopupMenuItem<String>(
            enabled: false,
            height: 64,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Row(children: [
              _box(AppIcons.store, C.blue, _blueSoft, size: 40, iconSize: 21),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        (shop?.name ?? '').isEmpty ? 'UMMU AYMAN OUTFITS' : shop!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.text),
                      ),
                      const SizedBox(height: 1),
                      Text(shop?.phone ?? '', style: const TextStyle(fontSize: 12, color: C.muted)),
                    ]),
              ),
            ]),
          ),
          const PopupMenuDivider(height: 1),
          _item('pin', AppIcons.key, 'Badilisha PIN', C.blue, _blueSoft, chevron: true),
          PopupMenuItem<String>(
            enabled: false,
            height: 1,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(height: 1, color: _line),
          ),
          _item('out', AppIcons.logOut, 'Toka', C.red, _redSoft, textColor: C.red),
        ],
      );

  static Widget _box(String svg, Color fg, Color bg, {double size = 36, double iconSize = 19}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * .28)),
        alignment: Alignment.center,
        child: AppIcon(svg, size: iconSize, color: fg),
      );

  PopupMenuItem<String> _item(String v, String icon, String t, Color fg, Color bg,
          {bool chevron = false, Color textColor = C.text}) =>
      PopupMenuItem<String>(
        value: v,
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          _box(icon, fg, bg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(t,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textColor)),
          ),
          if (chevron) const AppIcon(AppIcons.chevronRight, size: 18, color: Color(0xFF9CA3AF)),
        ]),
      );
}
