import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/live.dart';
import '../api/outbox.dart';
import '../utils/format.dart';
import '../utils/tab_aware.dart';
import '../widgets/app_nav.dart';
import 'home_screen.dart';
import 'receipts_screen.dart';
import 'reports_screen.dart';
import 'sales_screen.dart';
import 'stock_screen.dart';

/// Menyu ya chini: Nyumbani · Mauzo · Stock · Ripoti · Risiti
/// Kurasa zinaundwa mara moja tu (IndexedStack) — kurudi kwenye tab
/// hakupakui data upya wala kufuta kile ulichokuwa umeandika.
class Shell extends StatefulWidget {
  const Shell({super.key});
  static ShellState? of(BuildContext c) => c.findAncestorStateOfType<ShellState>();
  @override
  State<Shell> createState() => ShellState();
}

class ShellState extends State<Shell> {
  static const _count = 5;

  int _tab = 0;

  /// Kurasa zilizotembelewa; ile isiyotembelewa ni tupu (haipaki kitu mapema).
  final List<Widget?> _pages = List<Widget?>.filled(_count, null);

  /// Hali za kurasa — ili tab inapofunguliwa tuweze kumwambia ukurasa
  /// (mf. Mauzo inarudi leo, Risiti inapakua upya).
  final List<GlobalKey<State>> _keys = List<GlobalKey<State>>.generate(_count, (_) => GlobalKey<State>());

  late final void Function(int) _link = go;
  StreamSubscription<List<ConnectivityResult>>? _net;

  @override
  void initState() {
    super.initState();
    AppNav.onSelect = _link;
    _pages[0] = _build(0);
    // Cache inajazwa mapema (kimya kimya) ili kurasa zifunguke papo hapo.
    _prefetch();
    // Awamu 2: vitendo vilivyohifadhiwa bila mtandao vinatumwa sasa.
    Outbox.load().then((_) => Outbox.flush());
    // Mtandao ukirudi: tuma foleni, sasisha cache na kurasa zilizo hai.
    _net = Connectivity().onConnectivityChanged.listen((r) {
      if (r.contains(ConnectivityResult.none)) return;
      Outbox.flush();
      _prefetch();
      Live.dataChanged();
    });
  }

  @override
  void dispose() {
    _net?.cancel();
    if (identical(AppNav.onSelect, _link)) AppNav.onSelect = null;
    super.dispose();
  }

  /// Sheria 7: Nyumbani, Mauzo ya leo, orodha ya bidhaa, Stock, Historia,
  /// Ripoti za kipindi cha sasa na Risiti — zipakuliwe kimya kimya.
  void _prefetch() {
    final t = todayIso();
    Api.i.prefetch([
      '/home',
      '/daily/$t',
      '/products/search-list',
      '/stock',
      '/daily/history?limit=40',
      '/reports/day/$t',
      '/reports/week?date=$t',
      '/reports/month?date=$t',
      '/reports/year?date=$t',
      '/receipts?date=$t',
    ]);
  }

  Widget _build(int i) {
    switch (i) {
      case 1:
        return SalesScreen(key: _keys[1]);
      case 2:
        return StockScreen(key: _keys[2]);
      case 3:
        return ReportsScreen(key: _keys[3]);
      case 4:
        return ReceiptsScreen(key: _keys[4]);
      default:
        return HomeScreen(key: _keys[0]);
    }
  }

  void go(int i) {
    if (i == _tab) return;
    setState(() {
      _tab = i;
      _pages[i] ??= _build(i); // mara ya kwanza pekee
    });
    // Baada ya fremu: ukurasa ujue umeonekana tena (Mauzo inarudi leo).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (_keys[i].currentState) {
        case final TabAware s:
          s.onTabShown();
        default:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [for (var i = 0; i < _count; i++) _pages[i] ?? const SizedBox.shrink()],
        ),
        // Icons za mstari mwembamba (Chaguo B) — zinatofautishwa kwa rangi
        bottomNavigationBar: AppNav(index: _tab),
      );
}
