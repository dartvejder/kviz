// Veza sa serverom: HTTP za nalog, sobe i top listu, WebSocket za igru.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'analitika.dart';
import 'ime.dart';
import 'provera.dart';
import 'uredjaj.dart';
import 'avatari.dart';

/// Platforma i build aplikacije (npr. android-2115). Server ga upisuje uz rezultat partije.
/// Puni ga [ucitajOznakuVerzije] na startu.
String oznakaVerzije = '';

const server = String.fromEnvironment('KVIZ_SERVER', defaultValue: 'https://kviz.dartbyte.app');

class GreskaServera implements Exception {
  GreskaServera(this.poruka);
  final String poruka;
  @override
  String toString() => poruka;
}

class Nalog {
  Nalog({required this.id, required this.token, required this.ime, required this.avatar, List<String>? prijave})
    : prijave = prijave ?? [];
  final String id;
  final String token;
  String ime;
  String avatar;

  /// Stari nadimak za brzu igru, izabran sa liste (null ako ga nije birao). Važi dok [javno] nije potvrđeno.
  String? nadimak;

  /// Igrač je potvrdio da [ime] vide svi (jedno ime za sve, lib/ime.dart). Dok nije, nepoznati vide nadimak.
  bool javno = false;

  /// Google/Apple nalozi koji čuvaju ovaj Kviz nalog (prazno = nije sačuvan).
  List<String> prijave;
  String get auth => 'Bearer $id.$token';
}

class Api {
  Api._();
  static final Api i = Api._();

  Nalog? nalog;

  /// Jedna stalna veza ka serveru: svaki zahtev ne otvara novu (TCP + TLS rukovanje traje
  /// 100-300 ms na mobilnoj mreži). Po zoni, da testovi sa http.runWithClient dobiju svoj klijent.
  static final _klijenti = Expando<http.Client>();
  http.Client get _k => _klijenti[Zone.current] ??= _noviKlijent();
  static http.Client _noviKlijent() {
    final c = http.Client();
    if (c is! IOClient) return c;
    c.close();
    return IOClient(HttpClient()..idleTimeout = const Duration(minutes: 2));
  }

  /// Poslednja lista obaveštenja (za nalog [_porukeZa]): zvonce je prikaže odmah, a nova stiže u pozadini.
  List<Map<String, dynamic>>? _poruke;
  String? _porukeZa;

  /// Broj nepročitanih obaveštenja (zvonce na početnom ekranu); stiže uz pozive na 3 min.
  final neprocitano = ValueNotifier<int>(0);

  Future<Nalog?> ucitajNalog() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString('id'), token = p.getString('token');
    if (id == null || token == null) return null;
    nalog = Nalog(
      id: id,
      token: token,
      ime: p.getString('ime') ?? '',
      avatar: p.getString('avatar') ?? prviAvatar,
      prijave: p.getStringList('prijave'),
    )
      ..nadimak = p.getString('nadimak')
      ..javno = p.getBool('javno') ?? false;
    return nalog;
  }

  Future<void> _sacuvaj(Nalog n) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('id', n.id);
    await p.setString('token', n.token);
    await p.setString('ime', n.ime);
    await p.setString('avatar', n.avatar);
    await p.setStringList('prijave', n.prijave);
    final nad = n.nadimak;
    if (nad != null) await p.setString('nadimak', nad);
    await p.setBool('javno', n.javno);
  }

  /// Ime je sakriveno posle prijava drugih igrača; igrač treba da izabere novo.
  bool promeniIme = false;

  /// Do kada ime ne može ponovo da se promeni (jednom u 24 h); null = može.
  DateTime? imeDo;

  /// Moj nalog je moderator (ADMIN_IDS na serveru): u Podešavanjima se vidi "Prijave igrača".
  bool admin = false;

  /// Poruka servera ako je nalog zabranjen (403), inače null.
  String? zabrana;

  /// Osvežava ime, avatar i prijave sa servera (npr. posle prijave na drugom telefonu).
  Future<void> osveziNalog() async {
    final n = nalog;
    if (n == null) return;
    final odg = await _k.get(Uri.parse('$server/api/igraci/ja'), headers: _zaglavlja);
    zabrana = null;
    if (odg.statusCode == 403) {
      zabrana = (jsonDecode(odg.body) as Map)['greska'] as String? ?? 'Nalog je zabranjen.';
      return;
    }
    final r = _json(odg);
    promeniIme = r['promeniIme'] == true;
    final doKad = (r['imeDo'] as num?)?.toInt() ?? 0;
    imeDo = doKad > 0 ? DateTime.fromMillisecondsSinceEpoch(doKad) : null;
    admin = r['admin'] == true;
    n
      ..ime = r['ime'] as String? ?? n.ime
      ..avatar = r['avatar'] as String? ?? n.avatar
      ..prijave = ((r['prijave'] as List?) ?? const []).cast<String>()
      ..nadimak = r['nadimak'] as String? ?? n.nadimak
      ..javno = r['javno'] == true;
    await _sacuvaj(n);
  }

  /// Prijava preko Google/Apple naloga. Vraća stanje: "povezan", "vec", "nov" ili "vracen".
  /// Kod "vracen" se nalog NE menja sam: vraća se nalog sa servera, pa korisnik potvrdi prelazak ([predjiNa]).
  Future<(String, Nalog?)> prijava(String provajder, String idToken, {String? ime, String? avatar}) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/prijava'),
        headers: _zaglavlja,
        body: jsonEncode({'provajder': provajder, 'id_token': idToken, 'ime': ?ime, 'avatar': ?avatar}),
      ),
    );
    final stanje = r['stanje'] as String;
    Analitika.i.dogadjaj('prijava_nalogom', podaci: {'provajder': provajder, 'stanje': stanje});
    if (stanje == 'povezan' || stanje == 'vec') {
      if (!nalog!.prijave.contains(provajder)) nalog!.prijave.add(provajder);
      await _sacuvaj(nalog!);
      return (stanje, nalog);
    }
    final novi = Nalog(id: r['id'], token: r['token'], ime: r['ime'], avatar: r['avatar'], prijave: [provajder]);
    if (stanje == 'nov') {
      nalog = novi;
      await _sacuvaj(novi);
    }
    return (stanje, novi);
  }

  /// Prelazak na nalog koji čuva Google/Apple (posle potvrde).
  Future<void> predjiNa(Nalog n) async {
    nalog = n;
    await _sacuvaj(n);
    await osveziNalog().catchError((_) {});
  }

  Map<String, dynamic> _json(http.Response r) {
    final telo = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body);
    if (r.statusCode >= 400) {
      throw GreskaServera(telo is Map && telo['greska'] is String ? telo['greska'] : 'Greška ${r.statusCode}');
    }
    return telo is Map<String, dynamic> ? telo : {'lista': telo};
  }

  Map<String, String> get _zaglavlja => {
    'content-type': 'application/json',
    if (nalog != null) 'authorization': nalog!.auth,
    // Zaštita servera: potvrda prave aplikacije (provera.dart) i verzija (bez potvrde znači stara verzija).
    if (Provera.i.potvrda != null) 'x-firebase-appcheck': Provera.i.potvrda!,
    if (oznakaVerzije.isNotEmpty) 'x-verzija': oznakaVerzije,
  };

  /// Predlog za kockicu: ime koje niko još nema (server); bez interneta nasumičan sa telefona.
  Future<String> predlogImena() async {
    try {
      final r = _json(await _k.get(Uri.parse('$server/api/ime/predlog'), headers: _zaglavlja).timeout(const Duration(seconds: 4)));
      return r['ime'] as String;
    } catch (_) {
      await ucitajImena();
      return nasumicanPredlog();
    }
  }

  /// Pravi nalog ili menja ime/avatar postojećeg. Nova aplikacija uvek šalje prihvaćena pravila ponašanja:
  /// ime je posle toga javno (vide ga i nepoznati). Ekrani zato traže pristanak pre prvog čuvanja.
  Future<Nalog> postaviIgraca(String ime, String avatar) async {
    if (nalog == null) {
      final robot = await testUredjaj();
      final r = _json(
        await _k.post(
          Uri.parse('$server/api/igraci'),
          headers: _zaglavlja,
          body: jsonEncode({'ime': ime, 'avatar': avatar, 'pravila': verzijaPravila, if (robot) 'robot': true}),
        ),
      );
      nalog = Nalog(id: r['id'], token: r['token'], ime: r['ime'], avatar: r['avatar'])..javno = r['javno'] == true;
      Analitika.i.dogadjaj('profil_napravljen');
    } else {
      final r = _json(
        await _k.put(
          Uri.parse('$server/api/igraci/ja'),
          headers: _zaglavlja,
          body: jsonEncode({'ime': ime, 'avatar': avatar, 'pravila': verzijaPravila}),
        ),
      );
      // Dobrovoljna promena javnog imena zaključava novu promenu na 24 h (ne posle prijava).
      final promenjeno = r['ime'] != nalog!.ime && nalog!.javno && !promeniIme;
      nalog!
        ..ime = r['ime']
        ..avatar = r['avatar']
        ..javno = r['javno'] == true;
      promeniIme = false;
      if (promenjeno) {
        imeDo = DateTime.now().add(const Duration(hours: 24));
      }
    }
    await _sacuvaj(nalog!);
    return nalog!;
  }

  /// Analitika (vidi analitika.dart): dnevni zbirovi događaja i dan aktivnosti igrača.
  Future<void> analitika(String platforma, List<String> dogadjaji, {bool dnevno = false}) async {
    final r = await _k
        .post(
          Uri.parse('$server/api/analitika'),
          headers: _zaglavlja,
          body: jsonEncode({'platforma': platforma, 'dogadjaji': dogadjaji, if (dnevno) 'dnevno': true}),
        )
        .timeout(const Duration(seconds: 10));
    _json(r);
  }

  Future<void> obrisiNalog() async {
    _json(await _k.delete(Uri.parse('$server/api/igraci/ja'), headers: _zaglavlja));
    final p = await SharedPreferences.getInstance();
    await p.clear();
    nalog = null;
  }

  /// Nova soba. [opcije]: npr. tema nedelje (jedna oblast); [ponovi]: pitanja koja nisam znao.
  /// [sam]: "Igraj sam" (server odmah bira pitanja i partija kreće čim se aplikacija poveže).
  Future<String> novaSoba({Map<String, dynamic>? opcije, List<int>? ponovi, bool sam = false}) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/sobe'),
        headers: _zaglavlja,
        body: jsonEncode({'opcije': ?opcije, 'ponovi': ?ponovi, if (sam) 'sam': true}),
      ),
    );
    return r['kod'];
  }

  /// Pregled sobe za "Moje sobe"; null ako je soba istekla.
  Future<Map<String, dynamic>?> pregledSobe(String kod) async {
    final r = await _k.get(Uri.parse('$server/api/sobe/$kod'), headers: _zaglavlja);
    if (r.statusCode == 404) return null;
    return _json(r);
  }

  Future<List<Map<String, dynamic>>> oblasti() async {
    final r = _json(await _k.get(Uri.parse('$server/api/oblasti')));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Top lista mog kruga prijatelja: "lista" i "svi" ({mesto, od}: moje mesto među svima, bez imena).
  Future<Map<String, dynamic>> top(String period, String poredak) async =>
      _json(await _k.get(Uri.parse('$server/api/top?period=$period&poredak=$poredak'), headers: _zaglavlja));

  /// Novi pokušaj dnevnog izazova; vraća kod sobe. Ako je već odigran, baca GreskaServera.
  Future<String> izazov() async {
    final r = _json(await _k.post(Uri.parse('$server/api/izazov'), headers: _zaglavlja));
    return r['kod'];
  }

  /// Današnja top lista izazova i moj rezultat ("ja", ili null ako nisam igrao).
  Future<Map<String, dynamic>> izazovTop() async =>
      _json(await _k.get(Uri.parse('$server/api/izazov/top'), headers: _zaglavlja));

  /// Prijavljuje (ili odjavljuje) push ključ ovog telefona za jutarnju poruku izazova.
  /// [izazov] i [pozivi]: koje vrste pusha igrač želi (jutarnji rezultat, pozivi i ulazak u sobu).
  Future<void> pushKljuc(
    String token,
    String platforma, {
    bool odjavi = false,
    bool? izazov,
    bool? pozivi,
    bool? vece,
    bool? ulazak,
  }) async {
    final telo = jsonEncode({
      'token': token,
      'platforma': platforma,
      'izazov': ?izazov,
      'pozivi': ?pozivi,
      'vece': ?vece,
      'ulazak': ?ulazak,
    });
    final u = Uri.parse('$server/api/push');
    _json(
      odjavi
          ? await _k.delete(u, headers: _zaglavlja, body: telo)
          : await _k.post(u, headers: _zaglavlja, body: telo),
    );
  }

  Future<Map<String, dynamic>> statistika() async =>
      _json(await _k.get(Uri.parse('$server/api/igraci/ja/statistika'), headers: _zaglavlja));

  /// Prijava lošeg pitanja: razlog je netacan, nejasno, zastarelo ili drugo.
  Future<void> prijaviPitanje(int id, String razlog, String napomena) async {
    _json(
      await _k.post(
        Uri.parse('$server/api/pitanja/$id/prijava'),
        headers: _zaglavlja,
        body: jsonEncode({'razlog': razlog, 'napomena': napomena}),
      ),
    );
  }

  /// Admin: sve prijave (na čekanju prvo).
  Future<List<Map<String, dynamic>>> adminPrijave() async {
    final r = _json(await _k.get(Uri.parse('$server/api/admin/prijave'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Admin: odluka o prijavi; [mera] za igrača: sakrij_ime ili zabrani. Vraća da li je push poslat.
  Future<bool> adminOdluka({
    required String vrsta,
    required String cilj,
    required String prijavio,
    required bool prihvati,
    required String komentar,
    String? mera,
  }) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/admin/prijave/odluka'),
        headers: _zaglavlja,
        body: jsonEncode({
          'vrsta': vrsta,
          'cilj': cilj,
          'prijavio': prijavio,
          'stanje': prihvati ? 'prihvacena' : 'odbijena',
          'komentar': komentar,
          'mera': ?mera,
        }),
      ),
    );
    return r['push'] == true;
  }

  /// Moje prijave: vrsta (pitanje/igrac), naslov, avatar, razlog, napomena, vreme,
  /// stanje (ceka/prihvacena/odbijena), komentar moderatora i odluka_vreme.
  Future<List<Map<String, dynamic>>> mojePrijave() async {
    final r = _json(await _k.get(Uri.parse('$server/api/prijave/moje'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Sve značke ("sve": id, ikona, naziv, opis) i moje osvojene ("moje": znacka, vreme).
  Future<Map<String, dynamic>> znacke() async =>
      _json(await _k.get(Uri.parse('$server/api/igraci/ja/znacke'), headers: _zaglavlja));

  /// Krug prijatelja: id, ime, avatar, partija, poslednja, oznaka (moj privatni nadimak, ako postoji).
  Future<List<Map<String, dynamic>>> prijatelji() async {
    final r = _json(await _k.get(Uri.parse('$server/api/prijatelji'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// "Izazovi prijatelje": prijatelji iz kruga igraju ista pitanja protiv mog snimka; vraća broj poslatih.
  Future<int> izazovi(int snimak, List<String> kome) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/dueli'),
        headers: _zaglavlja,
        body: jsonEncode({'snimak': snimak, 'kome': kome}),
      ),
    );
    return r['poslato'] as int? ?? 0;
  }

  /// Istorija partija: "partije" (id, vrsta, kraj, poeni, tacnih, pitanja, detalji, mesto, svih,
  /// protivnici), "jos" (ima još starijih) i "zbir" (samo prva strana bez filtera).
  Future<Map<String, dynamic>> istorija({int? pre, String? vrsta}) async => _json(
    await _k.get(
      Uri.parse('$server/api/istorija').replace(queryParameters: {if (pre != null) 'pre': '$pre', 'vrsta': ?vrsta}),
      headers: _zaglavlja,
    ),
  );

  /// Jedna partija iz istorije: poredak ("igraci") i "pitanja" kao pregled posle partije (null za stare).
  Future<Map<String, dynamic>> partija(String id) async =>
      _json(await _k.get(Uri.parse('$server/api/istorija/$id'), headers: _zaglavlja));

  /// Dueli: "cekaju" (izazovi za mene: snimak, vreme, ime, avatar, pitanja) i "moji" (snimak, vreme,
  /// poeni, igraci: ime, avatar, poeni ili null dok ne odigra).
  Future<Map<String, dynamic>> dueli() async =>
      _json(await _k.get(Uri.parse('$server/api/dueli'), headers: _zaglavlja));

  /// Zove prijatelje u sobu; vraća šta je sa svakim pozivom (id, ime, avatar, ishod: stiglo = u
  /// Kvizu je i video je poziv, ceka = usred partije je i dobiće ga kad završi, push = nije u Kvizu).
  /// [medjusobno]: ako me je neko od njih već pozvao u svoju sobu, poziv mu se ne šalje, nego
  /// stiže ishod 'vec' sa kodom njegove sobe (aplikacija nudi prelazak kod njega).
  Future<List<Map<String, dynamic>>> pozovi(String kod, List<String> kome, {bool medjusobno = false}) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/pozivi'),
        headers: _zaglavlja,
        body: jsonEncode({'kod': kod, 'kome': kome, if (medjusobno) 'medjusobno': true}),
      ),
    );
    return ((r['ishodi'] as List?) ?? const []).cast<Map<String, dynamic>>();
  }

  /// Pozvani kaže "Ne sada" (onaj ko zove to vidi u sobi).
  Future<void> odbijPoziv(String kod) async {
    await _k.post(Uri.parse('$server/api/pozivi/$kod/ne'), headers: _zaglavlja);
  }

  /// Pozivi za mene: kod, vreme, id, ime, avatar (ko zove), tu (on je sada u toj sobi).
  Future<List<Map<String, dynamic>>> pozivi() async {
    final r = _json(await _k.get(Uri.parse('$server/api/pozivi'), headers: _zaglavlja));
    final n = r['poruke'];
    if (n is int) neprocitano.value = n;
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Obaveštenja u aplikaciji (najnovija prva): tag, naslov, tekst, podaci {tip, kod...}, vreme, novo.
  Future<List<Map<String, dynamic>>> poruke() async {
    final r = _json(await _k.get(Uri.parse('$server/api/poruke'), headers: _zaglavlja));
    final lista = (r['lista'] as List).cast<Map<String, dynamic>>();
    neprocitano.value = lista.where((p) => p['novo'] == true).length;
    final za = nalog?.id;
    _poruke = lista;
    _porukeZa = za;
    SharedPreferences.getInstance()
        .then((p) => p.setString('poruke', jsonEncode({'za': za, 'lista': lista})))
        .catchError((_) => true);
    return lista;
  }

  /// Poslednja lista obaveštenja ovog naloga (iz memorije ili sačuvana na telefonu), ili null.
  Future<List<Map<String, dynamic>>?> sacuvanePoruke() async {
    final za = nalog?.id;
    if (za == null) return null;
    if (_porukeZa == za && _poruke != null) return _poruke;
    try {
      final t = (await SharedPreferences.getInstance()).getString('poruke');
      if (t == null) return null;
      final m = jsonDecode(t) as Map<String, dynamic>;
      if (m['za'] != za) return null;
      _porukeZa = za;
      return _poruke = (m['lista'] as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  /// Označava pročitanim jedno obaveštenje ([tag]) ili sva (bez taga).
  Future<void> procitano([String? tag]) async {
    _json(
      await _k.post(Uri.parse('$server/api/poruke/procitano'), headers: _zaglavlja, body: jsonEncode({'tag': ?tag})),
    );
  }

  Future<void> skloniPoziv(String kod) async {
    _json(await _k.delete(Uri.parse('$server/api/pozivi/$kod'), headers: _zaglavlja));
  }

  /// Dodavanje preko ličnog linka ili ukucanog koda prijatelja [licni] (posle dodira "Dodaj").
  /// Vraća novog prijatelja (id, ime, avatar) ili null (moj kod, ili me je ta osoba uklonila).
  Future<Map<String, dynamic>?> prihvatiLink({required String licni}) async {
    final r = _json(
      await _k.post(Uri.parse('$server/api/prijatelji'), headers: _zaglavlja, body: jsonEncode({'licni': licni})),
    );
    return r['dodat'] == true ? r['prijatelj'] as Map<String, dynamic>? : null;
  }

  /// Čiji je lični kod: {id, ime, avatar, prijatelj (već smo prijatelji), ja (moj kod)}.
  Future<Map<String, dynamic>> licniPregled(String kod) async =>
      _json(await _k.get(Uri.parse('$server/api/licni/${Uri.encodeComponent(kod)}'), headers: _zaglavlja));

  /// Moj lični link "Dodaj me u Kviz" ([novi]: napravi novi kod, stari prestaje da važi).
  Future<String> licniLink({bool novi = false}) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/licni-link'),
        headers: _zaglavlja,
        body: jsonEncode({if (novi) 'novi': true}),
      ),
    );
    final link = r['link'] as String;
    _licniKod = link.split('/').last;
    return link;
  }

  /// Moj privatni nadimak za prijatelja (prazan tekst ga briše); vidim ga samo ja.
  Future<void> postaviOznaku(String id, String tekst) async {
    _json(
      await _k.put(
        Uri.parse('$server/api/prijatelji/${Uri.encodeComponent(id)}/oznaka'),
        headers: _zaglavlja,
        body: jsonEncode({'tekst': tekst}),
      ),
    );
  }

  String? _licniKod;

  /// Moj lični kod (poslednji deo ličnog linka), zapamćen posle prvog poziva.
  Future<String> licniKod() async => _licniKod ??= (await licniLink()).split('/').last;

  /// Poziv otvoren u pregledaču pre instalacije (ista adresa, do 2 sata), ili null.
  Future<String?> odlozeniPoziv() async {
    final r = _json(await _k.get(Uri.parse('$server/api/odlozeni'), headers: _zaglavlja));
    return r['link'] as String?;
  }

  /// Ukloni iz kruga ([blok]: i ne može da uđe u moje sobe).
  Future<void> raskini(String id, {bool blok = false}) async {
    _json(
      await _k.post(
        Uri.parse('$server/api/raskidi'),
        headers: _zaglavlja,
        body: jsonEncode({'id': id, 'blok': blok}),
      ),
    );
  }

  /// Uklonjeni i blokirani: id, ime, avatar, blok (0/1).
  Future<List<Map<String, dynamic>>> raskidi() async {
    final r = _json(await _k.get(Uri.parse('$server/api/raskidi'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Poništava uklanjanje ili blokadu.
  Future<void> vratiRaskid(String id) async {
    _json(await _k.delete(Uri.parse('$server/api/raskidi/$id'), headers: _zaglavlja));
  }

  /// Prijava igrača: razlog je ime, ponasanje ili drugo.
  Future<void> prijaviIgraca(String id, String razlog, String napomena) async {
    _json(
      await _k.post(
        Uri.parse('$server/api/igraci/$id/prijava'),
        headers: _zaglavlja,
        body: jsonEncode({'razlog': razlog, 'napomena': napomena}),
      ),
    );
  }

  /// Brza igra sa nepoznatima: čeka u redu do 12 s; vraća kod sobe ili null (niko nije stigao).
  Future<String?> brza() async {
    final r = _json(
      await _k.post(Uri.parse('$server/api/brza'), headers: _zaglavlja).timeout(const Duration(seconds: 25)),
    );
    return r['kod'] as String?;
  }

  /// Igra protiv senke (snimljena partija drugog igrača): kod sobe i ko je senka ({ime, avatar}).
  /// null ako još nema snimljenih partija.
  /// [duel]: tačno taj snimak (link "Pobedi moj rezultat"); bez njega nasumična senka.
  Future<(String, Map<String, dynamic>)?> senka({int? duel}) async {
    final r = await _k.post(Uri.parse('$server/api/senka'), headers: _zaglavlja, body: jsonEncode({'id': ?duel}));
    if (r.statusCode == 404 && duel == null) return null;
    final m = _json(r);
    return (m['kod'] as String, (m['senka'] as Map).cast<String, dynamic>());
  }

  /// Međusobni skor sa igračem: {partija, ja, on} (broj pobeda).
  Future<Map<String, dynamic>> medjusobno(String id) async =>
      _json(await _k.get(Uri.parse('$server/api/medjusobno/${Uri.encodeComponent(id)}'), headers: _zaglavlja));

  /// Nedavni igrači (iz bilo koje partije, 30 dana) koji mi nisu prijatelji: id, ime, avatar, poslednja,
  /// partija, zahtev (moj: null = nije poslat, 0 čeka, 1 prihvaćen, 2 odbijen), meni (njegov meni).
  Future<List<Map<String, dynamic>>> nedavni() async {
    final r = _json(await _k.get(Uri.parse('$server/api/nedavni'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Ko je sada u Kvizu: {prijatelji: [{id, ime, avatar}], ostali: [{avatar, nadimak}], skriveni: n}.
  Future<Map<String, dynamic>> prisutni() async =>
      _json(await _k.get(Uri.parse('$server/api/prisutni'), headers: _zaglavlja).timeout(const Duration(seconds: 8)));

  Future<void> odustaniBrza() async {
    _json(await _k.delete(Uri.parse('$server/api/brza'), headers: _zaglavlja));
  }

  /// Zahtev za prijateljstvo igraču [kome] iz sobe [kod] ("+ Dodaj" na kraju partije), ili sa liste
  /// nedavnih igrača (bez koda). Ako je i on meni poslao zahtev, odmah smo prijatelji.
  Future<ZahtevIshod> posaljiZahtev(String? kod, String kome) async {
    final r = _json(
      await _k.post(
        Uri.parse('$server/api/zahtevi'),
        headers: _zaglavlja,
        body: jsonEncode({'kod': ?kod, 'kome': kome}),
      ),
    );
    if (r['prijatelji'] == true) return const ZahtevIshod('I on je tebe dodao: sada ste prijatelji!', prijatelji: true);
    if (r['vec'] == true) return const ZahtevIshod('Već ste prijatelji.', prijatelji: true);
    if (r['poslat'] == true) return const ZahtevIshod('Zahtev je poslat. Kad ga prihvati, bićete prijatelji.');
    return ZahtevIshod(r['poruka'] as String? ?? 'Zahtev je već poslat.');
  }

  /// Zahtevi za prijateljstvo koji čekaju mene: id, ime (nadimak iz brze igre), avatar.
  Future<List<Map<String, dynamic>>> zahtevi() async {
    final r = _json(await _k.get(Uri.parse('$server/api/zahtevi'), headers: _zaglavlja));
    return (r['lista'] as List).cast<Map<String, dynamic>>();
  }

  /// Prihvata ili odbija zahtev; kod prihvatanja vraća novog prijatelja (puno ime).
  Future<Map<String, dynamic>?> odgovoriNaZahtev(String od, {required bool prihvati}) async {
    final r = _json(
      await _k.post(Uri.parse('$server/api/zahtevi/$od/${prihvati ? 'prihvati' : 'odbij'}'), headers: _zaglavlja),
    );
    return r['prijatelj'] as Map<String, dynamic>?;
  }

  Soba udji(String kod) => Soba(kod, nalog!);
}

/// Jedna otvorena soba: šalje poruke i prima stanje.
class Soba {
  Soba(this.kod, this.ja, {bool povezi = true}) {
    if (povezi) _povezi();
  }

  final String kod;
  final Nalog ja;
  final _stanja = StreamController<Map<String, dynamic>>.broadcast();
  WebSocketChannel? _kanal;
  bool _zatvoreno = false;
  int _pokusaj = 0;
  Map<String, dynamic>? poslednje;

  /// Da li je veza sa sobom živa (stiglo je stanje posle poslednjeg povezivanja).
  final povezan = ValueNotifier<bool>(true);

  /// Odgovor (i džoker) poslat dok veze nije bilo: šalje se ponovo posle povezivanja ako je isto
  /// pitanje još otvoreno. Ranije se takav odgovor tiho gubio i igrač je dobijao 0 poena.
  final _naCekanju = <Map<String, dynamic>>[];

  /// Razlika sat servera − lokalni sat, da tajmer bude tačan.
  int pomakSata = 0;

  Stream<Map<String, dynamic>> get stanja => _stanja.stream;

  void _povezi() {
    final ws = server.replaceFirst('http', 'ws');
    final v = oznakaVerzije.isEmpty ? '' : '&v=$oznakaVerzije';
    final k = WebSocketChannel.connect(Uri.parse('$ws/ws/$kod?id=${ja.id}&token=${ja.token}$v'));
    _kanal = k;
    var kraj = false;
    // Greška i kraj veze stižu oba za isti priključak; ponovo se povezuje samo jednom,
    // i samo ako je to i dalje trenutni priključak. Inače dve nove veze istog igrača
    // jedna drugu zatvaraju (4000) i ekran pogrešno kaže "sa drugog uređaja".
    void gotovo() {
      if (kraj) return;
      kraj = true;
      if (identical(_kanal, k)) _ponovo(k);
    }

    k.stream.listen(
      (poruka) {
        if (!identical(_kanal, k)) return;
        _pokusaj = 0;
        final m = jsonDecode(poruka as String) as Map<String, dynamic>;
        if (m['t'] == 'stanje') {
          pomakSata = (m['sad'] as int) - DateTime.now().millisecondsSinceEpoch;
          poslednje = m;
          _stanjaPrimljeno++;
          if (!povezan.value) {
            povezan.value = true;
            _posaljiNaCekanju(m);
          } else if (m['faza'] != 'pitanje') {
            _naCekanju.clear();
          }
        }
        _stanja.add(m);
      },
      onDone: gotovo,
      onError: (_) => gotovo(),
      cancelOnError: true,
    );
  }

  void _ponovo(WebSocketChannel k) {
    if (_zatvoreno) return;
    povezan.value = false;
    final kod = k.closeCode;
    // 4000: ušao sa drugog uređaja, 4001: soba istekla, 4003: ne može u sobu (puna, blokiran...),
    // 4004: soba ne postoji. Tada nema ponovnog povezivanja (ranije se vrtelo zauvek).
    if (kod == 4000 || kod == 4001 || kod == 4003 || kod == 4004) {
      _stanja.add({'t': 'zatvoreno', 'kod': kod, 'razlog': k.closeReason});
      return;
    }
    _pokusaj++;
    Future.delayed(Duration(milliseconds: 500 * _pokusaj.clamp(1, 10)), () {
      if (!_zatvoreno && identical(_kanal, k)) _povezi();
    });
  }

  /// Ako posle odgovora za nekoliko sekundi ne stigne nijedno stanje, veza je verovatno mrtva
  /// (telefon je izgubio mrežu, a to još ne zna): povezuje se ponovo umesto da čeka.
  Timer? _cuvar;
  int _stanjaPrimljeno = 0;

  void posalji(Map<String, dynamic> m) {
    // Odgovor i džoker se pamte do sledećeg pitanja, za slučaj prekida veze.
    if (m['t'] == 'odgovor' || m['t'] == 'dzoker') {
      _naCekanju.removeWhere((x) => x['pitanje'] != m['pitanje']);
      _naCekanju.add(m);
      final pre = _stanjaPrimljeno;
      _cuvar?.cancel();
      if (_kanal != null) {
        _cuvar = Timer(const Duration(seconds: 4), () {
          if (!_zatvoreno && _stanjaPrimljeno == pre && povezan.value) povezSeOpet();
        });
      }
    }
    if (!povezan.value) return;
    try {
      _kanal?.sink.add(jsonEncode(m));
    } catch (_) {
      // Veza se upravo zatvara; odgovor ostaje na čekanju.
    }
  }

  /// Napušta trenutnu vezu (možda mrtvu) i odmah otvara novu.
  @visibleForTesting
  void povezSeOpet() {
    final stari = _kanal;
    povezan.value = false;
    _kanal = null;
    try {
      stari?.sink.close();
    } catch (_) {}
    _povezi();
  }

  /// Posle ponovnog povezivanja: pošalji odgovor (i džokere) koje server nije primio, ako je isto
  /// pitanje još otvoreno. Server odbija duplikat, pa je bezbedno i kad je prvo slanje ipak stiglo.
  void _posaljiNaCekanju(Map<String, dynamic> stanje) {
    final zaSlanje = zaPonovnoSlanje(_naCekanju, stanje, ja.id);
    _naCekanju
      ..clear()
      ..addAll(zaSlanje);
    for (final m in zaSlanje) {
      try {
        _kanal?.sink.add(jsonEncode(m));
      } catch (_) {}
    }
  }

  /// Koje od poruka na čekanju treba poslati ponovo za ovo stanje sobe.
  @visibleForTesting
  static List<Map<String, dynamic>> zaPonovnoSlanje(
    List<Map<String, dynamic>> naCekanju,
    Map<String, dynamic> stanje,
    String mojId,
  ) {
    final p = stanje['pitanje'] as Map<String, dynamic>?;
    final ja = (stanje['igraci'] as List?)?.cast<Map<String, dynamic>>().where((i) => i['id'] == mojId).firstOrNull;
    if (stanje['faza'] != 'pitanje' || p == null || ja?['odgovorio'] == true) return [];
    return naCekanju.where((m) => m['pitanje'] == p['n']).toList();
  }

  /// Izlazim iz sobe zauvek (server me briše sa spiska igrača) i zatvaram vezu.
  void izadji() {
    posalji({'t': 'izadji'});
    zatvori();
  }

  void zatvori() {
    _zatvoreno = true;
    _cuvar?.cancel();
    _kanal?.sink.close();
    _stanja.close();
  }
}

/// Ishod zahteva za prijateljstvo: poruka za korisnika i da li smo sada prijatelji.
class ZahtevIshod {
  const ZahtevIshod(this.poruka, {this.prijatelji = false});
  final String poruka;
  final bool prijatelji;
}
