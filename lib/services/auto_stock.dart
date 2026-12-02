import '../api/api.dart';
import '../api/live.dart';
import '../api/outbox.dart';
import '../models/models.dart';

/// Bidhaa mpya iliyouzwa (haipo kwenye stock) inaingizwa **stock yenyewe**, ili
/// mara ijayo ichaguliwe kwenye orodha badala ya kuandikwa upya kila mara.
///
/// - Jina, bei ya kuuza na buying zinahifadhiwa; **idadi huwekwa 0** — vipande
///   halisi huongezwa kwenye Stock (mauzo yenyewe hupunguza idadi, hivyo
///   kuiandika hapa kungehesabu mara mbili).
/// - Bidhaa ikiwa tayari ipo (jina lile lile), hakuna kinachotokea: server
///   hukataa marudio na hatuonyeshi kosa kwa mtumiaji.
/// - Bila mtandao, ombi linaingia kwenye foleni na litatumwa mtandao uliporudi.
class AutoStock {
  AutoStock._();

  static Future<void> remember({
    required String name,
    required int selling,
    int buying = 0,
    List<Variant> known = const [],
  }) async {
    final nm = name.trim();
    if (nm.isEmpty || selling <= 0) return;
    final low = nm.toLowerCase();
    if (known.any((v) => v.name.trim().toLowerCase() == low)) return;

    final by = buying < 0 ? 0 : buying;
    try {
      await Api.i.createProduct(
        name: nm,
        hasTypes: false,
        qty: 0,
        buying: by,
        selling: selling,
      );
    } on ApiException catch (e) {
      // 0 = hakuna mtandao → foleni; vinginevyo (ipo tayari, jina si sahihi)
      // hakuna cha kufanya — mauzo yenyewe yameshafanikiwa.
      if (e.status != 0) return;
      await Outbox.add(
        'POST',
        '/products',
        {'name': nm, 'has_types': false, 'qty': 0, 'buying': by, 'selling': selling},
        label: 'Bidhaa $nm kwenye stock',
      );
      return;
    } catch (_) {
      return;
    }
    // Stock na orodha za bidhaa zijipakie upya mara moja.
    Live.dataChanged();
  }
}
