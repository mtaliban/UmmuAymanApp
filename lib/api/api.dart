import 'dart:convert';
import 'dart:io' show File;

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/models.dart';
import '../utils/format.dart';
import 'disk_cache.dart';
import 'live.dart';
import 'mock_api.dart';

class ApiException implements Exception {
  final String message;
  final int status;
  ApiException(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

/// Kila skrini inaongea na `Api.i`.
/// kUseMock=true -> MockApi (data za mfano), kUseMock=false -> HttpApi (FastAPI).
/// Endpoints zote zimeelezwa kwenye API-FASTAPI-MONGODB.md (zipo 27).
abstract class Api {
  static final Api i = kUseMock ? MockApi() : HttpApi();

  // Auth
  Future<bool> hasSession();
  Future<void> loginPin(String pin); // inatupa ApiException ikiwa si sahihi
  Future<void> logout();
  Future<void> changePin(String oldPin, String newPin);
  Future<Shop> shop();
  Future<void> registerDevice(String fcmToken, String platform);

  /// Kupakua cache mapema (kimya kimya) — Nyumbani, Mauzo, Stock, Historia…
  Future<void> prefetch(List<String> paths);

  /// Ombi lolote la kuandika kwa njia ile ile ya HTTP — foleni ya Awamu 2
  /// (Outbox) inaitumia kutumia vitendo vilivyohifadhiwa bila mtandao.
  Future<dynamic> raw(String method, String path, {Object? body});

  // Nyumbani — API moja tu: GET /home (au GET /home?date=YYYY-MM-DD)
  Future<HomeData> home({String? date});
  Future<HomeData?> lastHome(); // kumbukumbu ya mwisho (bila mtandao)

  // Stock
  Future<List<Product>> products();
  Future<Product> createProduct({required String name, required bool hasTypes, int qty = 0, int buying = 0, int selling = 0});
  Future<void> renameProduct(String id, String name);
  Future<void> deleteProduct(String id);
  Future<Variant> addVariant(String productId, {required String name, required int qty, required int buying, required int selling});
  Future<Variant> updateVariant(String id, {int addQty = 0, int? buying, int? selling, String? name});
  Future<void> deleteVariant(String id);

  // Stock — K0–K6
  Future<StockList> stock(); // K0 GET /stock
  Future<StockProduct> stockProduct(String id); // K1 GET /stock/products/{id}
  Future<StockProduct> addStockProduct({required String name, required bool hasVariants, int? qty, int? buying, int? selling}); // K2
  Future<StockProduct> addStockVariant(String productId, {required String name, required int qty, required int buying, required int selling}); // K3

  /// K4 — `qty` ni idadi mpya KAMILI (inabadilisha, haiongezwi).
  Future<StockProduct> editStockVariant(String variantId, {int? qty, int? buying, int? selling});
  Future<StockProduct> deleteStockVariant(String variantId); // K5 DELETE /stock/variants/{id}
  Future<StockList> deleteStockProduct(String productId); // K6 DELETE /stock/products/{id}
  Future<CalendarMonth> calendar(String month); // S12 GET /daily/calendar?month=YYYY-MM

  // Mauzo ya leo / siku ya Historia
  Future<DailySheet> daily(DateTime date); // S1 GET /daily/{date}
  Future<DailySheet> daySheet(String date); // S1 (tarehe kama YYYY-MM-DD)
  Future<List<Variant>> searchList(); // S0 GET /products/search-list
  Future<DailySheet> addLine(String date, {String? variantId, required String name, required int qty, required int selling, int? buying}); // S2
  Future<DailySheet> updateLine(String date, String id, {int? qty, int? selling, int? buying}); // S3
  Future<DailySheet> addExpense(String date, String name, int amount); // S4
  Future<DailySheet> updateExpense(String date, String id, {String? name, int? amount}); // S5
  Future<DailySheet> deleteLine(String date, String id); // S3b DELETE /daily/{date}/lines/{id}
  Future<DailySheet> deleteExpense(String date, String id); // S5b DELETE /daily/{date}/expenses/{id}
  Future<DailySheet> closeDay(String date); // S6 Hifadhi
  Future<DailySheet> scanNotebook(String date, File image); // S13 POST /daily/{date}/scan
  Future<DailySheet> reopenDay(String date); // S7 Hariri
  Future<History> history({String? before}); // S8
  Future<List<String>> expenseNames();

  // Risiti
  Future<TodayReceipts> receipts(DateTime date); // C0
  Future<Receipt> createReceipt({required String name, required String phone, String location, required List<ReceiptItem> items}); // C1
  Future<Receipt> receipt(String id); // C2
  Future<ReceiptHistory> receiptHistory({String q = '', String? before}); // C3
  Future<void> cancelReceipt(String id);

  /// PATCH /receipts/{id}/items/{item_id} — hubadilisha bidhaa moja (qty,
  /// price, discount, buying, name) na kurudisha risiti KAMILI mpya.
  /// Jumla na stock zinahesabiwa server.
  Future<Receipt> updateReceiptItem(String id, String itemId, {int? qty, int? price, int? discount, int? buying, String? name});

  /// DELETE /receipts/{id}/items/{item_id} — bidhaa inaondolewa, stock inarudi,
  /// risiti iliyobaki inarudishwa.
  Future<Receipt> deleteReceiptItem(String id, String itemId);

  /// POST /receipts/{id}/items — bidhaa MPYA inaongezwa kwenye risiti
  /// iliyoandikwa: risiti ni ile ile, namba haibadiliki. Stock inatolewa kwa
  /// mstari mpya na jumla zinahesabiwa upya server.
  Future<Receipt> addReceiptItem(String id,
      {String? variantId, required String name, required int qty, required int price, int? discount, int? buying});

  /// PATCH /receipts/{id} — mteja (jina · simu · mahali) na/au tarehe ya risiti.
  Future<Receipt> updateReceipt(String id, {String? name, String? phone, String? address, String? date});

  /// DELETE /receipts/{id} — risiti yote inafutwa; stock ya bidhaa zake inarudi.
  Future<void> deleteReceipt(String id);

  // Ripoti — P1 GET /reports/day/{date} · P2–P4 GET /reports/{period}?date=
  // `period` = 'day' | 'week' | 'month' | 'year' (date = tarehe yoyote ndani ya kipindi)
  Future<Report> report(String period, DateTime date);
}

/// Kila ombi lina sekunde 12 pekee; ikipita ni sawa na “hakuna mtandao”.
const _kTimeout = Duration(seconds: 12);

class HttpApi extends Api {
  String? _token;

  Future<String?> _getToken() async {
    if (_token != null) return _token;
    final sp = await SharedPreferences.getInstance();
    _token = sp.getString('token');
    return _token;
  }

  /// Jibu la kila GET linahifadhiwa kwenye diski ([DiskCache]). Ombi la
  /// kuandika linafuta kashe yote (data isiwe ya zamani), lakini kutoka
  /// (logout) HAKUIFUTI — kurasa zilizofunguliwa zinaonekana papo hapo.
  final Map<String, Future<dynamic>> _inflight = {};

  /// Jibu la mwisho kutoka server — linatumika papo hapo bila kuandika tena.
  final Map<String, ({dynamic data, DateTime at})> _fresh = {};

  /// GET: **cache kwanza** (papo hapo) kisha sasisho la kimya kimya.
  /// Hakuna ukurasa mweupe: mtandao ukikosekana, data ya mwisho inabaki na
  /// [Live.offline] inawekwa ili ukurasa uandike “Bila mtandao · ya saa …”.
  Future<dynamic> _send(String method, String path,
      {Object? body, Map<String, String>? query, bool force = false}) async {
    final t = await _getToken();
    final uri = Uri.parse('$kBaseUrl$path').replace(queryParameters: query);
    if (method != 'GET') return _load(method, uri, t, body, null);

    final key = uri.query.isEmpty ? uri.path : '${uri.path}?${uri.query}';
    final running = _inflight[key];
    if (running != null) return running;

    final fresh = _fresh[key];
    if (!force && fresh != null && DateTime.now().difference(fresh.at) < const Duration(seconds: 30)) {
      return fresh.data;
    }

    final hit = await DiskCache.read(key);
    if (hit != null) {
      // Onyesha data ya mwisho mara moja; ombi jipya linaenda nyuma ya pazia.
      final f = _load('GET', uri, t, body, key).catchError((Object e) {
        if (e is ApiException && e.status == 401) return Future<dynamic>.error(e);
        Live.offline.value = hit.savedAt;
        return hit.json;
      });
      _track(key, f);
      return fresh?.data ?? hit.json;
    }
    return _track(key, _load('GET', uri, t, body, key));
  }

  Future<dynamic> _track(String key, Future<dynamic> f) {
    _inflight[key] = f;
    f.then<void>((_) {}, onError: (_) {}).whenComplete(() => _inflight.remove(key));
    return f;
  }

  /// Ombi halisi + kuhifadhi cache + kufuta cache baada ya kuandika.
  Future<dynamic> _load(String method, Uri uri, String? t, Object? body, String? key) async {
    try {
      final data = await _request(method, uri, t, body);
      if (key != null) {
        final hadOffline = Live.offline.value != null;
        _fresh[key] = (data: data, at: DateTime.now());
        Live.offline.value = null;
        // Data ipya ikiwa imefika kimya kimya (cache ilionyeshwa kwanza),
        // ukurasa ujipakishe upya — BILA mzunguko wa kupakia.
        final changed = await DiskCache.write(key, jsonEncode(data));
        if (hadOffline || changed) Live.dataChanged();
      } else {
        // Data ilibadilika — cache yote si sahihi tena.
        _fresh.clear();
        await DiskCache.clear();
        Live.offline.value = null;
      }
      return data;
    } catch (e) {
      // Bila mtandao: ukurasa unabaki na cache (au unaonyesha kosa + Jaribu tena).
      rethrow;
    }
  }

  /// Kupakua cache mapema, ombi moja baada ya jingine (mtandao wa polepole).
  @override
  Future<void> prefetch(List<String> paths) async {
    for (final p in paths) {
      try {
        final t = await _getToken();
        await _load('GET', Uri.parse('$kBaseUrl$p'), t, null, p);
      } catch (_) {}
    }
  }

  @override
  Future<dynamic> raw(String method, String path, {Object? body}) => _send(method, path, body: body);

  Future<dynamic> _request(String method, Uri uri, String? t, Object? body) async {
    final headers = {'Content-Type': 'application/json', if (t != null) 'Authorization': 'Bearer $t'};
    http.Response r;
    try {
      switch (method) {
        case 'GET':
          r = await http.get(uri, headers: headers).timeout(_kTimeout);
          break;
        case 'POST':
          r = await http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_kTimeout);
          break;
        case 'PUT':
          r = await http.put(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_kTimeout);
          break;
        case 'PATCH':
          r = await http.patch(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(_kTimeout);
          break;
        case 'DELETE':
          r = await http.delete(uri, headers: headers).timeout(_kTimeout);
          break;
        default:
          throw ApiException('Method si sahihi');
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Hakuna mtandao. Jaribu tena.');
    }
    final txt = utf8.decode(r.bodyBytes);
    final data = txt.isEmpty ? null : jsonDecode(txt);
    if (r.statusCode >= 400) {
      final msg = (data is Map && data['detail'] is String) ? data['detail'] as String : 'Kuna tatizo (${r.statusCode})';
      throw ApiException(msg, r.statusCode);
    }
    return data;
  }

  Map<String, dynamic> _m(dynamic d) => Map<String, dynamic>.from(d as Map);
  List<Map<String, dynamic>> _list(dynamic d) => (d as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  @override
  Future<bool> hasSession() async => (await _getToken()) != null;

  @override
  Future<void> loginPin(String pin) async {
    final d = await _send('POST', '/auth/pin', body: {'pin': pin});
    _token = d['token'] as String;
    final sp = await SharedPreferences.getInstance();
    await sp.setString('token', _token!);
  }

  /// Kutoka: hakuna kusubiri server — mtumiaji anatoka papo hapo.
  ///
  /// Cache ya diski HAIHIFUTWA: ukirudi kwa PIN, kurasa zilizofunguliwa awali
  /// zinaonekana papo hapo (data ya mwisho) kisha sasisho linakuja kimya
  /// kimya. Token pekee inaondolewa — bila PIN hakuna anayeweza kufikia data.
  @override
  Future<void> logout() async {
    final t = _token;
    if (t != null) {
      // Haichukui muda: matokeo hayatumiki.
      _request('POST', Uri.parse('$kBaseUrl/auth/logout'), t, null).ignore();
    }
    _token = null;
    _fresh.clear();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove('token');
    } catch (_) {}
  }

  @override
  Future<void> changePin(String oldPin, String newPin) async => _send('PUT', '/auth/pin', body: {'old_pin': oldPin, 'new_pin': newPin});

  @override
  Future<Shop> shop() async => Shop.fromJson(_m(await _send('GET', '/me')));

  @override
  Future<void> registerDevice(String fcmToken, String platform) async => _send('POST', '/devices', body: {'fcm_token': fcmToken, 'platform': platform});

  static const _homeCacheKey = 'home_cache';

  @override
  Future<HomeData> home({String? date}) async {
    final d = _m(await _send('GET', '/home', query: date == null ? null : {'date': date}));
    final h = HomeData.fromJson(d);
    // Kumbukumbu ya bila mtandao ni ya siku ya leo tu (date == null).
    if (date != null) return h;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_homeCacheKey, jsonEncode(d));
    } catch (_) {}
    return h;
  }

  @override
  Future<HomeData?> lastHome() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final s = sp.getString(_homeCacheKey);
      if (s == null || s.isEmpty) return null;
      return HomeData.fromJson(_m(jsonDecode(s)));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Product>> products() async => _list(await _send('GET', '/products')).map(Product.fromJson).toList();

  @override
  Future<Product> createProduct({required String name, required bool hasTypes, int qty = 0, int buying = 0, int selling = 0}) async =>
      Product.fromJson(_m(await _send('POST', '/products', body: {
        'name': name,
        'has_types': hasTypes,
        if (!hasTypes) ...{'qty': qty, 'buying': buying, 'selling': selling},
      })));

  @override
  Future<void> renameProduct(String id, String name) async => _send('PATCH', '/products/$id', body: {'name': name});

  @override
  Future<void> deleteProduct(String id) async => _send('DELETE', '/products/$id');

  @override
  Future<Variant> addVariant(String productId, {required String name, required int qty, required int buying, required int selling}) async =>
      Variant.fromJson(_m(await _send('POST', '/products/$productId/variants', body: {'name': name, 'qty': qty, 'buying': buying, 'selling': selling})));

  @override
  Future<Variant> updateVariant(String id, {int addQty = 0, int? buying, int? selling, String? name}) async =>
      Variant.fromJson(_m(await _send('PATCH', '/variants/$id', body: {
        'add_qty': addQty,
        if (buying != null) 'buying': buying,
        if (selling != null) 'selling': selling,
        if (name != null) 'name': name,
      })));

  @override
  Future<void> deleteVariant(String id) async => _send('DELETE', '/variants/$id');

  @override
  Future<DailySheet> daily(DateTime date) async => DailySheet.fromJson(_m(await _send('GET', '/daily/${iso(date)}')));

  @override
  Future<DailySheet> daySheet(String date) async => DailySheet.fromJson(_m(await _send('GET', '/daily/$date')));

  @override
  Future<List<Variant>> searchList() async => _list(await _send('GET', '/products/search-list')).map(Variant.fromJson).toList();

  @override
  Future<DailySheet> addLine(String date, {String? variantId, required String name, required int qty, required int selling, int? buying}) async =>
      DailySheet.fromJson(_m(await _send('POST', '/daily/$date/lines', body: {
        'variant_id': variantId,
        if (variantId == null) 'name': name,
        'qty': qty,
        'selling': selling,
        // Ikiwa null, server ichukue buying ya stock.
        if (buying != null) 'buying': buying,
      })));

  @override
  Future<DailySheet> updateLine(String date, String id, {int? qty, int? selling, int? buying}) async =>
      DailySheet.fromJson(_m(await _send('PATCH', '/daily/$date/lines/$id', body: {
        if (qty != null) 'qty': qty,
        if (selling != null) 'selling': selling,
        if (buying != null) 'buying': buying,
      })));

  @override
  Future<DailySheet> addExpense(String date, String name, int amount) async =>
      DailySheet.fromJson(_m(await _send('POST', '/daily/$date/expenses', body: {'name': name, 'amount': amount})));

  @override
  Future<DailySheet> updateExpense(String date, String id, {String? name, int? amount}) async =>
      DailySheet.fromJson(_m(await _send('PATCH', '/daily/$date/expenses/$id', body: {
        if (name != null) 'name': name,
        if (amount != null) 'amount': amount,
      })));

  @override
  Future<DailySheet> deleteLine(String date, String id) async =>
      DailySheet.fromJson(_m(await _send('DELETE', '/daily/$date/lines/$id')));

  @override
  Future<DailySheet> deleteExpense(String date, String id) async =>
      DailySheet.fromJson(_m(await _send('DELETE', '/daily/$date/expenses/$id')));

  @override
  Future<DailySheet> closeDay(String date) async => DailySheet.fromJson(_m(await _send('POST', '/daily/$date/close')));

  @override
  Future<DailySheet> reopenDay(String date) async => DailySheet.fromJson(_m(await _send('POST', '/daily/$date/reopen')));

  @override
  Future<History> history({String? before}) async =>
      History.fromJson(_m(await _send('GET', '/daily/history', query: {'limit': '40', if (before != null) 'before': before})));

  @override
  Future<List<String>> expenseNames() async => ((await _send('GET', '/expenses/names')) as List).map((e) => '$e').toList();

  @override
  @override
  Future<TodayReceipts> receipts(DateTime date) async =>
      TodayReceipts.fromJson(_m(await _send('GET', '/receipts', query: {'date': iso(date)})));

  @override
  Future<Receipt> createReceipt({required String name, required String phone, String location = '', required List<ReceiptItem> items}) async => Receipt.fromJson(_m(await _send('POST', '/receipts', body: {
        'date': todayIso(),
        // A1: `address` ni nyongeza ya API; `location` inabaki kwa server za zamani.
        'customer': {
          'name': name.trim(),
          'phone': phone.replaceAll(RegExp(r'\D'), ''),
          'address': location.trim(),
          'location': location.trim(),
        },
        'items': items.map((e) => e.toJson()).toList(),
      })));

  @override
  Future<Receipt> receipt(String id) async => Receipt.fromJson(_m(await _send('GET', '/receipts/$id')));

  @override
  Future<ReceiptHistory> receiptHistory({String q = '', String? before}) async => ReceiptHistory.fromJson(_m(await _send('GET', '/receipts/history', query: {
        'limit': '50',
        if (q.trim().isNotEmpty) 'q': q.trim(),
        if (before != null) 'before': before,
      })));

  @override
  Future<void> cancelReceipt(String id) async => _send('POST', '/receipts/$id/cancel');

  @override
  Future<Receipt> updateReceiptItem(String id, String itemId, {int? qty, int? price, int? discount, int? buying, String? name}) async =>
      Receipt.fromJson(_m(await _send('PATCH', '/receipts/$id/items/$itemId', body: {
        if (qty != null) 'qty': qty,
        if (price != null) 'price': price,
        if (discount != null) 'discount': discount,
        if (buying != null) 'buying': buying,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      })));

  @override
  Future<Receipt> deleteReceiptItem(String id, String itemId) async =>
      Receipt.fromJson(_m(await _send('DELETE', '/receipts/$id/items/$itemId')));

  @override
  Future<Receipt> addReceiptItem(String id,
          {String? variantId, required String name, required int qty, required int price, int? discount, int? buying}) async =>
      Receipt.fromJson(_m(await _send('POST', '/receipts/$id/items', body: {
        'variant_id': (variantId == null || variantId.isEmpty) ? null : variantId,
        'name': name.trim(),
        'qty': qty,
        'price': price,
        'discount': discount ?? 0,
        if (buying != null) 'buying': buying,
      })));

  @override
  Future<Receipt> updateReceipt(String id, {String? name, String? phone, String? address, String? date}) async {
    final customer = {
      if (name != null) 'name': name.trim(),
      if (phone != null) 'phone': phone.replaceAll(RegExp(r'\D'), ''),
      if (address != null) 'address': address.trim(),
    };
    return Receipt.fromJson(_m(await _send('PATCH', '/receipts/$id', body: {
      if (customer.isNotEmpty) 'customer': customer,
      if (date != null) 'date': date,
    })));
  }

  @override
  Future<void> deleteReceipt(String id) async => _send('DELETE', '/receipts/$id');

  @override
  Future<StockList> stock() async => StockList.fromJson(_m(await _send('GET', '/stock')));

  @override
  Future<StockProduct> stockProduct(String id) async => StockProduct.fromJson(_m(await _send('GET', '/stock/products/$id')));

  @override
  Future<StockProduct> addStockProduct({required String name, required bool hasVariants, int? qty, int? buying, int? selling}) async =>
      StockProduct.fromJson(_m(await _send('POST', '/stock/products', body: {
        'name': name,
        'has_variants': hasVariants,
        if (!hasVariants) ...{'qty': qty ?? 0, 'buying': buying ?? 0, 'selling': selling ?? 0},
      })));

  @override
  Future<StockProduct> addStockVariant(String productId, {required String name, required int qty, required int buying, required int selling}) async =>
      StockProduct.fromJson(_m(await _send('POST', '/stock/products/$productId/variants', body: {
        'name': name,
        'qty': qty,
        'buying': buying,
        'selling': selling,
      })));

  @override
  Future<StockProduct> editStockVariant(String variantId, {int? qty, int? buying, int? selling}) async =>
      StockProduct.fromJson(_m(await _send('PATCH', '/stock/variants/$variantId', body: {
        if (qty != null) 'qty': qty,
        if (buying != null) 'buying': buying,
        if (selling != null) 'selling': selling,
      })));

  @override
  Future<StockProduct> deleteStockVariant(String variantId) async =>
      StockProduct.fromJson(_m(await _send('DELETE', '/stock/variants/$variantId')));

  @override
  Future<StockList> deleteStockProduct(String productId) async =>
      StockList.fromJson(_m(await _send('DELETE', '/stock/products/$productId')));

  @override
  Future<CalendarMonth> calendar(String month) async =>
      CalendarMonth.fromJson(_m(await _send('GET', '/daily/calendar', query: {'month': month})));

  @override
  Future<DailySheet> scanNotebook(String date, File image) async {
    final t = await _getToken();
    // Seva inakataa sehemu ya multipart isiyo na Content-Type wa picha:
    // `application/octet-stream` (ile ya kawaida ya Dart) hurudisha 422
    // “Picha si sahihi” kila mara, kwa hiyo tunaitaja kulingana na faili.
    final png = await _isPng(image);
    final req = http.MultipartRequest('POST', Uri.parse('$kBaseUrl/daily/$date/scan'))
      ..headers['Authorization'] = 'Bearer $t'
      ..files.add(await http.MultipartFile.fromPath(
        'image',
        image.path,
        filename: png ? 'daftari.png' : 'daftari.jpg',
        contentType: MediaType('image', png ? 'png' : 'jpeg'),
      ));
    final http.StreamedResponse s;
    try {
      s = await req.send().timeout(const Duration(seconds: 90));
    } catch (_) {
      throw ApiException('Hakuna mtandao — jaribu tena');
    }
    final r = await http.Response.fromStream(s);
    final txt = utf8.decode(r.bodyBytes, allowMalformed: true);
    dynamic data;
    try {
      data = txt.trim().isEmpty ? null : jsonDecode(txt);
    } catch (_) {
      // Jibu si JSON (mf. 413 “Request Entity Too Large” kutoka kwa seva).
      data = null;
    }
    if (r.statusCode >= 400) {
      final detail = data is Map ? data['detail'] : null;
      final msg = detail is String
          ? detail
          : r.statusCode == 413
              ? 'Picha ni kubwa mno — piga picha ndogo'
              : 'Seva haikupokea picha (${r.statusCode}) — jaribu tena';
      throw ApiException(msg, r.statusCode);
    }
    // Mauzo yameingia — cache yote inafutwa, kurasa zipakie upya.
    _fresh.clear();
    await DiskCache.clear();
    Live.dataChanged();
    return DailySheet.fromJson(_m(data));
  }

  /// Faili ni PNG? (vinginevyo tunaituma kama JPEG)
  static Future<bool> _isPng(File f) async {
    try {
      final raf = await f.open();
      final h = await raf.read(8);
      await raf.close();
      return h.length > 7 && h[0] == 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Report> report(String period, DateTime date) async {
    final ds = iso(date);
    final path = period == 'day' ? '/reports/day/$ds' : '/reports/$period';
    return Report.fromJson(_m(await _send('GET', path, query: period == 'day' ? null : {'date': ds})));
  }
}
