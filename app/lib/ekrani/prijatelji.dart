import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../analitika.dart';
import '../api.dart';
import '../medjusobni_poziv.dart';
import '../pozivnica.dart';
import '../tema.dart';
import '../u_kvizu.dart' show prikaziKoJeTu;
import 'dueli.dart';
import 'igra.dart';
import 'profil.dart' show imaSlovo;
import 'top.dart' show partija;
import '../avatari.dart';

/// Krug prijatelja: samo oni koje si svesno dodao (prihvaćen zahtev, oboje dodali jedno drugo posle
/// partije, lični link ili kod). Igrači sa kojima si samo igrao su u "Nedavni".
/// Gore tri okrugla dugmeta (Dodaj, Nedavni, Dueli), pa zahtevi za prijateljstvo ako ih ima,
/// pa spisak: dodir na red označava prijatelja, a dugme na dnu pravi sobu i šalje im poziv.
/// Prijatelji koji su sada u Kvizu imaju zelenu tačku i stoje na vrhu; ako su tu i drugi dostupni
/// igrači, red "Još N igrača za brzu igru" otvara njihov spisak (ekran se tada zatvara sa 'brza').
/// Meni pored imena: međusobni skor, ukloni, blokiraj, prijavi.
class PrijateljiEkran extends StatefulWidget {
  const PrijateljiEkran({super.key});
  @override
  State<PrijateljiEkran> createState() => _PrijateljiEkranState();
}

class _PrijateljiEkranState extends State<PrijateljiEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.prijatelji();

  /// Zahtevi za prijateljstvo iz brze igre (odgovara se ovde).
  List<Map<String, dynamic>> _zahtevi = [];

  /// Koliko duela čeka da ih odigram (značka na dugmetu Dueli).
  int _dueli = 0;

  /// Prijatelji koji su sada u Kvizu (id -> stanje: pocetna, igra, drugo) i koliko je drugih dostupno
  /// za brzu igru.
  Map<String, String> _tu = {};
  int _ostali = 0;

  /// Prijatelji koji me već zovu u svoju sobu (id -> poziv): umesto nove sobe nudi se "Uđi".
  Map<String, Map<String, dynamic>> _zovu = {};

  @override
  void initState() {
    super.initState();
    Analitika.i.ekran('prijatelji');
    _ucitajSporedno();
  }

  Future<void> _ucitajSporedno() async {
    try {
      final z = await Api.i.zahtevi().timeout(const Duration(seconds: 6));
      if (mounted) setState(() => _zahtevi = z);
    } catch (_) {
      // Bez interneta: bez zahteva.
    }
    try {
      final d = await Api.i.dueli().timeout(const Duration(seconds: 6));
      if (mounted) setState(() => _dueli = (d['cekaju'] as List).length);
    } catch (_) {
      // Bez interneta: bez značke.
    }
    try {
      final z = zoveMe(await Api.i.pozivi().timeout(const Duration(seconds: 6)));
      if (mounted) setState(() => _zovu = {for (final p in z) p['id'] as String: p});
    } catch (_) {
      // Bez interneta: bez oznake "zove te".
    }
    try {
      final d = await Api.i.prisutni();
      if (!mounted) return;
      setState(() {
        _tu = stanjaPrijatelja(d);
        _ostali = (d['ostali'] as List? ?? const []).length;
      });
    } catch (_) {
      // Bez interneta: bez zelenih tačaka.
    }
  }

  void _osvezi() => setState(() => _lista = Api.i.prijatelji());

  Future<void> _dodaj(BuildContext c) async {
    if (await dodajPrijateljaSheet(c) && mounted) _osvezi();
  }

  Future<void> _odgovori(Map<String, dynamic> z, bool prihvati) async {
    final poruke = ScaffoldMessenger.of(context);
    setState(() => _zahtevi = _zahtevi.where((x) => x['id'] != z['id']).toList());
    try {
      final p = await Api.i.odgovoriNaZahtev(z['id'] as String, prihvati: prihvati);
      if (p != null) {
        poruke.showSnackBar(SnackBar(content: Text('${emojiAvatara(p['avatar'])} ${p['ime']} je sada u tvom krugu prijatelja.')));
        _osvezi();
      }
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  final Set<String> _izabrani = {};
  bool _radim = false;

  Future<void> _pozovi() async {
    if (_izabrani.isEmpty) return;
    setState(() => _radim = true);
    final nav = Navigator.of(context);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final izabrani = _izabrani.toList();
      // Neko od izabranih me je već pozvao u svoju sobu: nudi se njegova soba umesto nove.
      final zovu = await poziviOd(izabrani);
      var pitao = false;
      if (zovu.isNotEmpty) {
        pitao = true;
        if (!mounted) return;
        final imena = {for (final p in await _lista) p['id'] as String: p['ime'] as String? ?? ''};
        final ostali = izabrani.where((id) => !zovu.any((p) => p['id'] == id)).toList();
        if (!mounted) return;
        final izbor = await pitajVecPozvan(context, zovu, vodim: [for (final id in ostali) imena[id] ?? '']);
        if (izbor == null) return;
        if (izbor.isNotEmpty) {
          final domacin = zovu.firstWhere((p) => p['kod'] == izbor)['id'];
          await udjiKodPrijatelja(nav, izbor, povedi: izabrani.where((id) => id != domacin).toList());
          return;
        }
      }
      final kod = await Api.i.novaSoba();
      // Prvo uđi u sobu (server proverava da si u njoj), pa pošalji pozive.
      final soba = Api.i.udji(kod);
      await soba.stanja.first.timeout(const Duration(seconds: 8));
      // Ako je već odgovorio "Ipak napravi svoju sobu", poziv ide svima bez ponovnog pitanja.
      final ishodi = await Api.i.pozovi(kod, izabrani, medjusobno: !pitao);
      // Pozvali smo jedno drugo u istom trenutku: njegov poziv je stigao prvi.
      final on = ishodi.where((i) => i['ishod'] == 'vec').firstOrNull;
      if (on != null && mounted) {
        final poslato = ishodi.where((i) => i['ishod'] != 'vec').map((i) => i['id'] as String).toList();
        final cilj = await pitajIstovremeno(context, on, sama: poslato.isEmpty);
        if (cilj != null) {
          await predjiKodPrijatelja(nav, soba, cilj, povedi: poslato);
          return;
        }
      }
      soba.zatvori();
      poruke.showSnackBar(SnackBar(duration: const Duration(seconds: 6), content: Text(porukaOPozivu(ishodi))));
      if (!mounted) return;
      await nav.pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod, nova: true)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  /// "Uđi" pored prijatelja koji me zove: pravo u njegovu sobu.
  Future<void> _udjiKod(Map<String, dynamic> poziv) async {
    setState(() => _radim = true);
    final nav = Navigator.of(context);
    try {
      await udjiKodPrijatelja(nav, poziv['kod'] as String);
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final dugmad = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Builder(
            builder: (c) => KrugDugme(
              key: const Key('dodaj-prijatelja'),
              ikona: const Icon(Icons.person_add),
              tekst: 'Dodaj',
              glavno: true,
              onTap: () => _dodaj(c),
            ),
          ),
          const SizedBox(width: 22),
          KrugDugme(
            key: const Key('nedavni-igraci'),
            ikona: const Icon(Icons.history),
            tekst: 'Nedavni',
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NedavniEkran()));
              if (mounted) _osvezi();
            },
          ),
          const SizedBox(width: 22),
          KrugDugme(
            key: const Key('dueli'),
            ikona: const Text('⚔️'),
            tekst: 'Dueli',
            broj: _dueli,
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DueliEkran()));
              _ucitajSporedno();
            },
          ),
        ],
      ),
    );
    return KvizEkran(
      tema: t,
      naslov: 'Prijatelji',
      body: Column(
        children: [
          dugmad,
          for (final z in _zahtevi) _Zahtev(z: z, odgovori: (da) => _odgovori(z, da)),
          Expanded(
            child: FutureBuilder(
              future: _lista,
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text('${snap.error}'));
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final lista = snap.data!;
                if (lista.isEmpty) return const _PrazanKrug();
                // Ko je sada u Kvizu ide na vrh (redosled unutar grupa ostaje isti).
                final poredak = [
                  ...lista.where((p) => _tu.containsKey(p['id'])),
                  ...lista.where((p) => !_tu.containsKey(p['id'])),
                ];
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Text(
                        'Označi koga zoveš u igru',
                        textAlign: TextAlign.center,
                        style: t.tekstStil(
                          velicina: 13.5,
                          tezina: FontWeight.w600,
                          boja: t.tekst.withValues(alpha: .7),
                        ),
                      ),
                    ),
                    if (_ostali > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Material(
                          color: t.povrsina,
                          shape: StadiumBorder(side: BorderSide(color: t.ivica ?? t.tekst.withValues(alpha: .2))),
                          child: InkWell(
                            key: const Key('jos-za-brzu'),
                            customBorder: const StadiumBorder(),
                            onTap: () => prikaziKoJeTu(
                              context,
                              onPozovi: (p) => setState(() => _izabrani.add(p['id'] as String)),
                              onBrza: () => Navigator.of(context).pop('brza'),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(Icons.bolt, color: t.istaknut, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Još $_ostali ${_ostali == 1 ? 'igrač' : 'igrača'} za brzu igru',
                                      style: t.tekstStil(velicina: 14, boja: t.naPovrsini, tezina: FontWeight.w800),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, color: t.naPovrsini.withValues(alpha: .7)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListaPrijatelja(
                        lista: poredak,
                        stanja: _tu,
                        zovu: _zovu,
                        udji: _radim ? null : _udjiKod,
                        izabrani: _izabrani,
                        promena: () => setState(() {}),
                        meni: (p) async {
                          if (await meniIgraca(context, p, prijatelj: true)) {
                            _izabrani.remove(p['id']);
                            _osvezi();
                          }
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Opacity(
                        opacity: _izabrani.isEmpty ? .55 : 1,
                        child: TemaDugme(
                          key: const Key('pozovi-u-igru'),
                          glavno: true,
                          visina: 56,
                          poravnanje: MainAxisAlignment.center,
                          onTap: _izabrani.isEmpty || _radim ? null : _pozovi,
                          child: Text(
                            _izabrani.isEmpty ? 'Pozovi u igru' : 'Pozovi u igru (${_izabrani.length})',
                            style: t.naslov(velicina: 17, boja: t.naPrimarnoj),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Zahtev za prijateljstvo iz brze igre: avatar, nadimak, odbij / prihvati.
class _Zahtev extends StatelessWidget {
  const _Zahtev({required this.z, required this.odgovori});
  final Map<String, dynamic> z;
  final void Function(bool) odgovori;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: Color.alphaBlend(t.primarna.withValues(alpha: .14), t.povrsina2),
        borderRadius: BorderRadius.circular(t.zaobljenje),
        border: Border.all(color: t.primarna, width: 1.5),
      ),
      child: Row(
        children: [
          AvatarSlika(z['avatar'] as String? ?? '', velicina: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  z['ime'] as String? ?? 'Igrač',
                  overflow: TextOverflow.ellipsis,
                  style: t.naslov(velicina: 15, tezina: FontWeight.w800),
                ),
                Text(
                  'želi da ti bude prijatelj',
                  style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
                ),
              ],
            ),
          ),
          IconButton(tooltip: 'Odbij', icon: const Icon(Icons.close), onPressed: () => odgovori(false)),
          IconButton.filled(
            tooltip: 'Prihvati',
            style: IconButton.styleFrom(backgroundColor: t.primarna, foregroundColor: t.naPrimarnoj),
            icon: const Icon(Icons.check),
            onPressed: () => odgovori(true),
          ),
        ],
      ),
    );
  }
}

/// Prazan krug prijatelja: kratko objašnjenje (dugme Dodaj je odmah iznad).
class _PrazanKrug extends StatelessWidget {
  const _PrazanKrug();

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🦊 🐼', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            Text('Kviz je zabavniji u društvu!', textAlign: TextAlign.center, style: t.naslov(velicina: 18)),
            const SizedBox(height: 8),
            Text(
              'Dodirni Dodaj i pošalji svoj kod. Posle partije možeš dodati i igrače iz sobe.',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 14, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .75)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ime za prikaz: ime koje je samo emoji prikazuje se krupnije, da ne liči na sitnu sličicu.
Widget imeIgraca(KvizTema t, String ime, {double velicina = 16}) => Text(
  ime,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  style: t.naslov(velicina: imaSlovo(ime) ? velicina : velicina + 6, tezina: FontWeight.w800),
);

/// Spisak prijatelja kao kartice: dodir bilo gde na kartici označava prijatelja
/// (zlatan okvir i kvačica), tri tačke otvaraju meni.
class ListaPrijatelja extends StatelessWidget {
  const ListaPrijatelja({
    super.key,
    required this.lista,
    required this.izabrani,
    required this.promena,
    this.vecTu,
    this.meni,
    this.stanja = const {},
    this.zovu = const {},
    this.udji,
  });
  final List<Map<String, dynamic>> lista;
  final Set<String> izabrani;
  final VoidCallback promena;

  /// Ko je već u sobi (ne nudi se).
  final Set<String>? vecTu;

  /// Meni pored imena (ukloni, blokiraj, prijavi).
  final void Function(Map<String, dynamic>)? meni;

  /// Ko je sada u Kvizu (id -> stanje): tačka na avataru i stanje ispod imena.
  final Map<String, String> stanja;

  /// Ko me već zove u svoju sobu (id -> poziv): umesto kružića dugme "Uđi" ([udji]).
  final Map<String, Map<String, dynamic>> zovu;
  final void Function(Map<String, dynamic> poziv)? udji;

  /// Boja oznake "zove te u svoju sobu".
  static const plava = Color(0xFF38BDF8);

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ponudi = lista.where((p) => !(vecTu?.contains(p['id']) ?? false)).toList();
    final r = BorderRadius.circular(t.zaobljenje);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: ponudi.length,
      itemBuilder: (context, k) {
        final p = ponudi[k];
        final id = p['id'] as String;
        final n = p['partija'] as int? ?? 0;
        final iz = izabrani.contains(id);
        final st = stanja[id];
        final zove = zovu[id];
        final bojaStanja = zove != null ? plava : (st == 'igra' ? RedPozvanog.narandzasta : t.tacno);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            checked: iz,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: r,
                onTap: () {
                  iz ? izabrani.remove(id) : izabrani.add(id);
                  promena();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  constraints: const BoxConstraints(minHeight: 60),
                  padding: EdgeInsets.fromLTRB(12, 6, meni == null ? 12 : 0, 6),
                  decoration: BoxDecoration(
                    borderRadius: r,
                    color: iz ? Color.alphaBlend(t.primarna.withValues(alpha: .14), t.povrsina2) : t.povrsina2,
                    border: Border.all(
                      color: iz ? t.primarna : (t.ivica ?? t.tekst.withValues(alpha: .12)),
                      width: iz ? 1.8 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Text(
                              p['avatar'] as String? ?? '',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 28),
                            ),
                            if (st != null)
                              Positioned(
                                key: Key('u-kvizu-$id'),
                                right: 0,
                                bottom: 2,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: bojaStanja,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: t.povrsina2, width: 2),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            imeIgraca(t, p['oznaka'] as String? ?? p['ime'] as String? ?? ''),
                            // Moj privatni nadimak je gore, a ispod pravo ime koje vide svi.
                            if (p['oznaka'] != null)
                              Text(
                                p['ime'] as String? ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.tekstStil(
                                  velicina: 12.5,
                                  tezina: FontWeight.w600,
                                  boja: t.tekst.withValues(alpha: .65),
                                ),
                              ),
                            if (zove != null)
                              Text(
                                '📨 zove te u svoju sobu',
                                key: Key('zove-$id'),
                                style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w700, boja: plava),
                              )
                            else if (st != null)
                              Text(
                                st == 'igra' ? 'u partiji' : 'u Kvizu',
                                key: Key('stanje-$id'),
                                style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w700, boja: bojaStanja),
                              )
                            else if (n > 0)
                              Text(
                                '${partija(n)} zajedno',
                                style: t.tekstStil(
                                  velicina: 12.5,
                                  tezina: FontWeight.w600,
                                  boja: t.tekst.withValues(alpha: .65),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (zove != null && udji != null)
                        FilledButton(
                          key: Key('udji-$id'),
                          onPressed: () => udji!(zove),
                          style: FilledButton.styleFrom(
                            backgroundColor: plava,
                            foregroundColor: const Color(0xFF04121F),
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Uđi', style: TextStyle(fontWeight: FontWeight.w900)),
                        )
                      else
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: iz ? t.primarna : null,
                            border: Border.all(color: iz ? t.primarna : t.tekst.withValues(alpha: .35), width: 2),
                          ),
                          child: iz ? Icon(Icons.check, size: 17, color: t.naPrimarnoj) : null,
                        ),
                      if (meni != null)
                        IconButton(
                          tooltip: 'Više',
                          icon: Icon(Icons.more_vert, color: t.tekst.withValues(alpha: .6)),
                          onPressed: () => meni!(p),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Prijatelji koji su sada u Kvizu iz odgovora /api/prisutni: id -> stanje (pocetna, igra, drugo).
Map<String, String> stanjaPrijatelja(Map<String, dynamic> d) => {
  for (final p in (d['prijatelji'] as List? ?? const []))
    (p as Map)['id'] as String: p['stanje'] as String? ?? 'pocetna',
};

/// Kratko o pozivu: ko je dobio odmah, ko kad završi partiju, ko obaveštenje na telefon.
String porukaOPozivu(List<Map<String, dynamic>> sviIshodi) {
  // 'vec': taj me je već pozvao u svoju sobu, poziv mu nije poslat (o tome se pita posebno).
  final ishodi = sviIshodi.where((i) => i['ishod'] != 'vec').toList();
  if (ishodi.isEmpty) return 'Poziv je poslat.';
  List<String> imena(String ishod) => [for (final i in ishodi) if (i['ishod'] == ishod) i['ime'] as String? ?? ''];
  final ceka = imena('ceka');
  final push = imena('push');
  final delovi = <String>[ishodi.length == 1 ? 'Poziv je poslat.' : 'Poslato poziva: ${ishodi.length}.'];
  if (ceka.isNotEmpty) delovi.add('${ceka.join(', ')}: u partiji, poziv stiže čim završi.');
  if (push.isNotEmpty) delovi.add('${push.join(', ')}: nije u Kvizu, stiže obaveštenje.');
  return delovi.join(' ');
}

/// Dugme "Pozovi" u sobi: gore prijatelji iz Kviza (sa stanjem, više odjednom), dole link za sve
/// ostale (Viber, WhatsApp...). [slot] je moje slovo u sobi za kratak link.
Future<void> pozoviUSobu(
  BuildContext context,
  String kod,
  Set<String> vecTu, {
  String? slot,
  Soba? soba,
  @visibleForTesting Future<List<Object>>? podaciZaTest,
}) async {
  final poruke = ScaffoldMessenger.of(context);
  final izabrani = <String>{};
  final podaci =
      podaciZaTest ??
      Future.wait<Object>([
        Api.i.prijatelji(),
        Api.i.prisutni().then(stanjaPrijatelja).catchError((_) => <String, String>{}),
      ]);
  final posalji = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      final t = temaOd(c);
      final sitno = t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7));
      final link = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Divider(color: t.tekst.withValues(alpha: .2))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('Neko ko nije u Kvizu?', style: sitno),
              ),
              Expanded(child: Divider(color: t.tekst.withValues(alpha: .2))),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Builder(
                  builder: (b) => OutlinedButton.icon(
                    key: const Key('posalji-link'),
                    onPressed: () => podeliPozivnicu(b, kod, slot: slot),
                    icon: const Icon(Icons.share, size: 18),
                    label: const Text('Pošalji link'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Kopiraj link',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: tekstPozivnice(kod, slot: slot)));
                  poruke.showSnackBar(const SnackBar(content: Text('Link je kopiran.')));
                },
                icon: const Icon(Icons.link),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('Viber, WhatsApp, SMS… Link vodi pravo u ovu sobu.', textAlign: TextAlign.center, style: sitno),
        ],
      );
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .85),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
            child: FutureBuilder(
              future: podaci,
              builder: (c, snap) {
                final lista = (snap.data?[0] as List<Map<String, dynamic>>?) ?? const [];
                final stanja = (snap.data?[1] as Map<String, String>?) ?? const {};
                final ponudi = lista.where((p) => !vecTu.contains(p['id'])).toList();
                // Ko je sada u Kvizu ide na vrh.
                final poredak = [
                  ...ponudi.where((p) => stanja.containsKey(p['id'])),
                  ...ponudi.where((p) => !stanja.containsKey(p['id'])),
                ];
                return StatefulBuilder(
                  builder: (c, postavi) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text('Pozovi u igru', style: t.naslov(velicina: 21)),
                      ),
                      if (snap.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (poredak.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                          child: Text(
                            snap.hasError
                                ? 'Spisak prijatelja nije učitan. Pošalji link.'
                                : 'Ovde su prijatelji iz Kviza: oni sa kojima si igrao i oni koji su prihvatili '
                                      'tvoj link. Za sve ostale pošalji link.',
                            style: sitno,
                          ),
                        )
                      else ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                          child: Text('Prijatelji iz Kviza dobijaju poziv u aplikaciji.', style: sitno),
                        ),
                        Flexible(
                          child: ListaPrijatelja(
                            lista: poredak,
                            stanja: stanja,
                            izabrani: izabrani,
                            promena: () => postavi(() {}),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: FilledButton.icon(
                            key: const Key('posalji-poziv'),
                            onPressed: izabrani.isEmpty ? null : () => Navigator.pop(c, true),
                            icon: const Icon(Icons.send),
                            label: Text(izabrani.isEmpty ? 'Pošalji poziv' : 'Pošalji poziv (${izabrani.length})'),
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                          ),
                        ),
                      ],
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: link),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
  if (posalji != true || !context.mounted) return;
  final nav = Navigator.of(context);
  final lista = izabrani.toList();
  // Sam sam u sobi, a neko od izabranih me je već pozvao kod sebe: nudi se prelazak (sa društvom
  // u sobi se ostaje i poziv se šalje kao i ranije).
  final sam = soba != null && vecTu.length <= 1;
  var pitao = false;
  try {
    if (sam) {
      final zovu = await poziviOd(lista);
      if (zovu.isNotEmpty && context.mounted) {
        pitao = true;
        final imena = {
          for (final p in ((await podaci)[0] as List<Map<String, dynamic>>))
            p['id'] as String: p['ime'] as String? ?? '',
        };
        if (!context.mounted) return;
        final ostali = lista.where((id) => !zovu.any((p) => p['id'] == id)).toList();
        final izbor = await pitajVecPozvan(
          context,
          zovu,
          vodim: [for (final id in ostali) imena[id] ?? ''],
          drugo: 'Ne, pozovi ih ovde',
        );
        if (izbor == null) return;
        if (izbor.isNotEmpty) {
          final domacin = zovu.firstWhere((p) => p['kod'] == izbor)['id'];
          await predjiKodPrijatelja(nav, soba, izbor, povedi: lista.where((id) => id != domacin).toList());
          return;
        }
      }
    }
    final ishodi = await Api.i.pozovi(kod, lista, medjusobno: sam && !pitao);
    // Pozvali smo jedno drugo u istom trenutku: njegov poziv je stigao prvi.
    final on = ishodi.where((i) => i['ishod'] == 'vec').firstOrNull;
    if (on != null && soba != null && context.mounted) {
      final poslato = ishodi.where((i) => i['ishod'] != 'vec').map((i) => i['id'] as String).toList();
      final cilj = await pitajIstovremeno(context, on, sama: poslato.isEmpty);
      if (cilj != null) {
        await predjiKodPrijatelja(nav, soba, cilj, povedi: poslato);
        return;
      }
    }
    poruke.showSnackBar(SnackBar(duration: const Duration(seconds: 6), content: Text(porukaOPozivu(ishodi))));
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Meni za drugog igrača: nadimak, ukloni iz kruga, blokiraj, prijavi. Vraća true ako je nešto
/// promenjeno (nadimak, ili igrač više nije u krugu). [prijatelj]: nudi se nadimak i uklanjanje.
/// [zahtevIzSobe]: kod sobe, pa se nudi "Dodaj za prijatelja" (zahtev).
Future<bool> meniIgraca(
  BuildContext context,
  Map<String, dynamic> igrac, {
  bool prijatelj = false,
  String? zahtevIzSobe,
}) async {
  final poruke = ScaffoldMessenger.of(context);
  final id = igrac['id'] as String;
  final ime = igrac['ime'] as String? ?? 'Igrač';
  final izbor = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final t = temaOd(c);
      final crveno = t.svetla ? const Color(0xFFC62828) : const Color(0xFFFF7B74);
      Widget akcija(IconData ikona, String tekst, String vrednost, {bool opasno = false}) => ListTile(
        leading: Icon(ikona, color: opasno ? crveno : t.tekst.withValues(alpha: .8)),
        title: Text(tekst, style: t.tekstStil(velicina: 16, boja: opasno ? crveno : null)),
        onTap: () => Navigator.pop(c, vrednost),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvatarSlika(igrac['avatar'] as String? ?? '', velicina: 54),
              const SizedBox(height: 4),
              imeIgraca(t, igrac['oznaka'] as String? ?? ime, velicina: 22),
              if (igrac['oznaka'] != null) Text(ime, style: t.tekstStil(velicina: 13.5)),
              // Međusobni skor: partije u kojima ste oboje igrali.
              if (prijatelj)
                FutureBuilder(
                  future: Api.i.medjusobno(id),
                  builder: (_, snap) => MedjusobniSkor(m: snap.data, ime: ime),
                ),
              const SizedBox(height: 8),
              if (zahtevIzSobe != null) akcija(Icons.person_add, 'Dodaj za prijatelja', 'zahtev'),
              if (prijatelj && zahtevIzSobe == null) akcija(Icons.edit_outlined, 'Nadimak (vidiš samo ti)', 'nadimak'),
              if (prijatelj) akcija(Icons.person_remove, 'Ukloni iz prijatelja', 'ukloni'),
              akcija(Icons.block, 'Blokiraj', 'blokiraj', opasno: true),
              akcija(Icons.flag, 'Prijavi igrača', 'prijavi', opasno: true),
            ],
          ),
        ),
      );
    },
  );
  if (izbor == null || !context.mounted) return false;
  try {
    if (izbor == 'zahtev') {
      final ishod = await Api.i.posaljiZahtev(zahtevIzSobe!, id);
      poruke.showSnackBar(SnackBar(content: Text(ishod.poruka)));
      return false;
    }
    if (izbor == 'nadimak') {
      final tekst = await _upisiNadimak(context, ime, igrac['oznaka'] as String? ?? '');
      if (tekst == null) return false;
      await Api.i.postaviOznaku(id, tekst);
      return true;
    }
    if (izbor == 'prijavi') {
      final razlog = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Prijavi: $ime'),
          children: [
            for (final (k, opis) in const [
              ('ime', 'Uvredljivo ime'),
              ('ponasanje', 'Ponašanje u igri'),
              ('drugo', 'Drugo'),
            ])
              SimpleDialogOption(onPressed: () => Navigator.pop(c, k), child: Text(opis)),
          ],
        ),
      );
      if (razlog == null) return false;
      await Api.i.prijaviIgraca(id, razlog, '');
      poruke.showSnackBar(
        const SnackBar(
          content: Text('Hvala, prijava je poslata (vidi Podešavanja → Moje prijave). Možeš i da ga blokiraš.'),
        ),
      );
      return false;
    }
    final blok = izbor == 'blokiraj';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(blok ? 'Blokiraj: $ime?' : 'Ukloni: $ime?'),
        content: Text(
          blok
              ? 'Nestaćete jedno drugom sa listi prijatelja i top lista, ne možete da se zovete, '
                    'i $ime ne može da uđe u tvoje sobe. Možeš da poništiš u Podešavanjima.'
              : 'Nestaćete jedno drugom sa listi prijatelja i top lista i ne možete da se zovete. '
                    'Nova zajednička partija vas ne vraća u krug, samo novi link. Možeš da poništiš u Podešavanjima.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(blok ? 'Blokiraj' : 'Ukloni')),
        ],
      ),
    );
    if (ok != true) return false;
    await Api.i.raskini(id, blok: blok);
    poruke.showSnackBar(SnackBar(content: Text(blok ? '$ime je blokiran.' : '$ime više nije u tvom krugu.')));
    return true;
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
}

/// Uklonjeni i blokirani igrači (Podešavanja): vraćanje u krug ili odblokiranje.
class RaskidiEkran extends StatefulWidget {
  const RaskidiEkran({super.key});
  @override
  State<RaskidiEkran> createState() => _RaskidiEkranState();
}

class _RaskidiEkranState extends State<RaskidiEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.raskidi();

  Future<void> _vrati(Map<String, dynamic> r) async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      await Api.i.vratiRaskid(r['id'] as String);
      poruke.showSnackBar(
        SnackBar(
          content: Text(
            r['blok'] == 1
                ? '${r['ime']} je odblokiran.'
                : 'Poništeno. Ako ste igrali zajedno, ${r['ime']} je opet u tvom krugu.',
          ),
        ),
      );
      setState(() => _lista = Api.i.raskidi());
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Uklonjeni i blokirani',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Nikog nisi uklonio ni blokirao.')),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              for (final r in lista)
                ListTile(
                  leading: AvatarSlika(r['avatar'] as String, velicina: 28),
                  title: Text(r['ime'] as String),
                  subtitle: Text(r['blok'] == 1 ? 'Blokiran' : 'Uklonjen iz prijatelja'),
                  trailing: TextButton(
                    onPressed: () => _vrati(r),
                    child: Text(r['blok'] == 1 ? 'Odblokiraj' : 'Poništi'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Nedavni igrači (iz bilo koje partije, poslednjih 30 dana) koji ti još nisu prijatelji, i dugme
/// "Dodaj" (zahtev). Prijatelji postajete kad on prihvati, ili odmah ako je i on tebe dodao.
class NedavniEkran extends StatefulWidget {
  const NedavniEkran({super.key});
  @override
  State<NedavniEkran> createState() => _NedavniEkranState();
}

class _NedavniEkranState extends State<NedavniEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.nedavni();
  final Set<String> _poslato = {};
  final Set<String> _prijatelji = {};

  Future<void> _posalji(Map<String, dynamic> p) async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      final ishod = await Api.i.posaljiZahtev(null, p['id'] as String);
      setState(() => (ishod.prijatelji ? _prijatelji : _poslato).add(p['id'] as String));
      poruke.showSnackBar(SnackBar(content: Text(ishod.poruka)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _kada(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inHours < 1) return 'malopre';
    if (d.inHours < 24) return 'pre ${d.inHours} h';
    return d.inDays == 1 ? 'juče' : 'pre ${d.inDays} dana';
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Nedavni igrači',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Ovde su igrači sa kojima si igrao u poslednjih 30 dana, a još vam nisu prijatelji. '
                  'Za sada ih nema.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _lista = Api.i.nedavni());
              await _lista;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Sa njima si igrao u poslednjih 30 dana. Dodaj ih i postaćete prijatelji kad prihvate.',
                  textAlign: TextAlign.center,
                  style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w500),
                ),
                const SizedBox(height: 12),
                for (final p in lista)
                  RedTeme(
                    child: Row(
                      children: [
                        AvatarSlika(p['avatar'] as String, velicina: 26),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p['ime'] as String, style: t.naslov(velicina: 16, tezina: FontWeight.w700)),
                              Text(
                                p['meni'] == 0 && !_prijatelji.contains(p['id'])
                                    ? 'želi da ti bude prijatelj'
                                    : '${partija(p['partija'] as int)} · ${_kada(p['poslednja'] as int)}',
                                style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        if (_prijatelji.contains(p['id']))
                          Text('Prijatelji ✓', style: t.tekstStil(velicina: 13, tezina: FontWeight.w700))
                        else if (p['zahtev'] != null || _poslato.contains(p['id']))
                          Text('Zahtev poslat', style: t.tekstStil(velicina: 13))
                        else
                          FilledButton.icon(
                            onPressed: () => _posalji(p),
                            icon: const Icon(Icons.person_add, size: 18),
                            label: Text(p['meni'] == 0 ? 'Prihvati' : 'Dodaj'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Međusobni skor u meniju prijatelja: broj zajedničkih partija, pobede kao krupni brojevi i traka.
class MedjusobniSkor extends StatelessWidget {
  const MedjusobniSkor({super.key, required this.m, required this.ime});

  /// Odgovor servera ({partija, ja, on}); null dok se učitava.
  final Map<String, dynamic>? m;
  final String ime;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final slabo = t.tekst.withValues(alpha: .68);
    final m = this.m;
    if (m == null) return const SizedBox(height: 22);
    final n = m['partija'] as int? ?? 0;
    if (n == 0) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          'Još niste igrali zajedno',
          style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w600, boja: slabo),
        ),
      );
    }
    final ja = m['ja'] as int? ?? 0, on = m['on'] as int? ?? 0;
    final ukupno = ja + on;
    Widget broj(int b, String ko, {bool moj = false}) => Column(
      children: [
        Text('$b', style: t.naslov(velicina: 30, boja: moj ? t.istaknut : t.tekst)),
        Text(
          ko,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.tekstStil(velicina: 12.5, boja: slabo),
        ),
      ],
    );
    return Column(
      children: [
        Text(
          '${partija(n)} zajedno',
          style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w600, boja: slabo),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(8, 14, 8, 0),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          decoration: BoxDecoration(
            color: t.povrsina2,
            borderRadius: BorderRadius.circular(t.zaobljenje + 2),
            border: Border.all(color: t.ivica ?? t.tekst.withValues(alpha: .12)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(alignment: Alignment.centerLeft, child: broj(ja, 'Ti', moj: true)),
                  ),
                  Text(
                    'POBEDE',
                    style: t.tekstStil(velicina: 12, boja: slabo, tezina: FontWeight.w800).copyWith(letterSpacing: 1.5),
                  ),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: broj(on, ime)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 8,
                  child: ukupno == 0
                      ? ColoredBox(color: t.tekst.withValues(alpha: .15))
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (ja > 0)
                              Expanded(
                                flex: ja,
                                child: ColoredBox(color: t.istaknut),
                              ),
                            if (on > 0)
                              Expanded(
                                flex: on,
                                child: ColoredBox(color: t.tekst.withValues(alpha: .5)),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dijalog za privatni nadimak prijatelja; vraća novi tekst (prazan briše) ili null (otkazano).
Future<String?> _upisiNadimak(BuildContext context, String ime, String sada) {
  final k = TextEditingController(text: sada);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Nadimak za: $ime'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Vidiš ga samo ti, npr. „Ana sestra”. Drugi i dalje vide pravo ime.'),
          const SizedBox(height: 8),
          TextField(
            controller: k,
            autofocus: true,
            maxLength: 20,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Nadimak'),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
        ],
      ),
      actions: [
        if (sada.isNotEmpty) TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Obriši')),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Otkaži')),
        FilledButton(onPressed: () => Navigator.pop(c, k.text.trim()), child: const Text('Sačuvaj')),
      ],
    ),
  );
}

/// Kod prijatelja za prikaz: "K7QX 8M2P" (lakše se čita i diktira).
String lepKod(String kod) => kod.length == 8 ? '${kod.substring(0, 4)} ${kod.substring(4)}' : kod;

/// "Dodaj prijatelja": moj kod (kopiraj, podeli link, napravi novi) i unos koda prijatelja.
/// Vraća true ako je dodat novi prijatelj.
Future<bool> dodajPrijateljaSheet(BuildContext context) async {
  Analitika.i.dogadjaj('dodaj_prijatelja');
  final kod = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => const SafeArea(top: false, child: _DodajSheet()),
  );
  if (kod == null || !context.mounted) return false;
  return await dodajPoKodu(context, kod) != null;
}

class _DodajSheet extends StatefulWidget {
  const _DodajSheet();
  @override
  State<_DodajSheet> createState() => _DodajSheetState();
}

class _DodajSheetState extends State<_DodajSheet> {
  String? _link;
  String? _greska;
  final _unos = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ucitaj();
  }

  Future<void> _ucitaj({bool novi = false}) async {
    try {
      final l = await Api.i.licniLink(novi: novi);
      if (mounted) setState(() => _link = l);
    } on Exception catch (e) {
      if (mounted) setState(() => _greska = '$e');
    }
  }

  Future<void> _noviKod() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Napravi novi kod?'),
        content: const Text(
          'Stari kod i link prestaju da važe, pa te preko njih niko više ne može dodati. '
          'Prijatelji koje već imaš ostaju.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Napravi novi')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _link = null);
    await _ucitaj(novi: true);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final link = _link;
    final kod = link?.split('/').last;
    final slabo = t.tekst.withValues(alpha: .7);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Dodaj prijatelja', textAlign: TextAlign.center, style: t.naslov(velicina: 21)),
          const SizedBox(height: 14),
          Text(
            'MOJ KOD',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12, boja: slabo, tezina: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          if (kod == null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Center(child: _greska != null ? Text(_greska!) : const CircularProgressIndicator()),
            )
          else
            SelectableText(
              lepKod(kod),
              key: const Key('moj-kod'),
              textAlign: TextAlign.center,
              style: t.naslov(velicina: 32).copyWith(letterSpacing: 3),
            ),
          const SizedBox(height: 4),
          Text(
            'Pošalji ga prijatelju ili mu ga izdiktiraj. Kad ga upiše, odmah ste prijatelji.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 13, boja: slabo),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('podeli-moj-link'),
                  onPressed: link == null ? null : () => podeliLicniLink(context, link),
                  icon: const Icon(Icons.share),
                  label: const Text('Pošalji link'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Kopiraj kod',
                onPressed: kod == null
                    ? null
                    : () {
                        Clipboard.setData(ClipboardData(text: kod));
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kod je kopiran.')));
                      },
                icon: const Icon(Icons.copy),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            'KOD PRIJATELJA',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12, boja: slabo, tezina: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('kod-prijatelja'),
                  controller: _unos,
                  maxLength: 9,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(hintText: 'npr. K7QX 8M2P', counterText: ''),
                  onSubmitted: (v) => _potvrdi(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _potvrdi, child: const Text('Dodaj')),
            ],
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: link == null ? null : _noviKod,
            child: Text('Napravi novi kod', style: t.tekstStil(velicina: 13, boja: slabo)),
          ),
        ],
      ),
    );
  }

  void _potvrdi() {
    final k = _unos.text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (k.length != 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kod prijatelja ima 8 znakova.')));
      return;
    }
    Navigator.pop(context, k);
  }
}

/// Dodavanje po ličnom kodu (link /p/KOD ili ukucan kod): prvo se vidi čiji je kod, pa "Dodaj".
/// Vraća novog prijatelja ili null (odustao, moj kod, greška).
Future<Map<String, dynamic>?> dodajPoKodu(BuildContext context, String kod) async {
  final poruke = ScaffoldMessenger.of(context);
  try {
    final p = await Api.i.licniPregled(kod);
    if (!context.mounted) return null;
    if (p['ja'] == true) {
      poruke.showSnackBar(const SnackBar(content: Text('To je tvoj kod. Pošalji ga prijatelju.')));
      return null;
    }
    final ime = p['ime'] as String? ?? 'Igrač';
    if (p['prijatelj'] == true) {
      poruke.showSnackBar(SnackBar(content: Text('${emojiAvatara(p['avatar'])} $ime ti je već prijatelj.')));
      return p;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) {
        final t = temaOd(c);
        return AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvatarSlika(p['avatar'] as String? ?? '', velicina: 54),
              const SizedBox(height: 6),
              imeIgraca(t, ime, velicina: 22),
              const SizedBox(height: 10),
              const Text(
                'Dodaj za prijatelja? Moći ćete da se zovete u igru i takmičite na top listi.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ne sada')),
            FilledButton.icon(
              onPressed: () => Navigator.pop(c, true),
              icon: const Icon(Icons.person_add),
              label: const Text('Dodaj'),
            ),
          ],
        );
      },
    );
    if (ok != true) return null;
    final n = await Api.i.prihvatiLink(licni: kod);
    if (n == null) {
      poruke.showSnackBar(const SnackBar(content: Text('Ovaj kod više ne važi.')));
      return null;
    }
    poruke.showSnackBar(SnackBar(content: Text('${emojiAvatara(n['avatar'])} ${n['ime']} je sada tvoj prijatelj.')));
    return n;
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
    return null;
  }
}

/// Kraj partije: "+ Dodaj" pored igrača koji mi još nisu prijatelji (jedan dodir šalje zahtev; ako
/// je i on mene dodao, odmah smo prijatelji). Domaćin sobe sa društvom ima i "Dodaj sve".
class DodajPosleIgre extends StatefulWidget {
  const DodajPosleIgre({super.key, required this.kod, required this.igraci, this.domacin = false});
  final String kod;

  /// Drugi igrači iz partije (bez mene i bez senke).
  final List<Map<String, dynamic>> igraci;
  final bool domacin;

  @override
  State<DodajPosleIgre> createState() => _DodajPosleIgreState();
}

class _DodajPosleIgreState extends State<DodajPosleIgre> {
  /// Id-jevi mojih prijatelja (null dok se učitava ili bez interneta: tada se ništa ne nudi).
  Set<String>? _prijatelji;

  /// id -> 'saljem' | 'poslato' | 'prijatelj'.
  final Map<String, String> _stanje = {};
  bool _sviRadim = false;

  @override
  void initState() {
    super.initState();
    Api.i
        .prijatelji()
        .timeout(const Duration(seconds: 8))
        .then((l) {
          if (mounted) setState(() => _prijatelji = {for (final p in l) p['id'] as String});
        })
        .catchError((_) {});
  }

  List<Map<String, dynamic>> get _ostali =>
      widget.igraci.where((i) => !(_prijatelji?.contains(i['id']) ?? true)).toList();

  Future<void> _dodaj(Map<String, dynamic> i, {bool tiho = false}) async {
    final id = i['id'] as String;
    if (_stanje[id] != null) return;
    final poruke = ScaffoldMessenger.of(context);
    setState(() => _stanje[id] = 'saljem');
    try {
      final ishod = await Api.i.posaljiZahtev(widget.kod, id);
      if (!mounted) return;
      setState(() => _stanje[id] = ishod.prijatelji ? 'prijatelj' : 'poslato');
      if (!tiho) poruke.showSnackBar(SnackBar(content: Text(ishod.poruka)));
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _stanje.remove(id));
      if (!tiho) poruke.showSnackBar(SnackBar(content: Text('$e')));
      if (tiho) rethrow;
    }
  }

  Future<void> _dodajSve() async {
    final poruke = ScaffoldMessenger.of(context);
    setState(() => _sviRadim = true);
    var n = 0;
    try {
      for (final i in _ostali) {
        if (_stanje[i['id']] != null) continue;
        await _dodaj(i, tiho: true);
        n++;
      }
      poruke.showSnackBar(
        SnackBar(content: Text('Poslato $n ${n == 1 ? 'zahtev' : 'zahteva'}. Ko prihvati, biće ti prijatelj.')),
      );
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _sviRadim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ostali = _ostali;
    if (ostali.isEmpty) return const SizedBox.shrink();
    final t = temaOd(context);
    final slabo = t.tekst.withValues(alpha: .7);
    final nijedan = ostali.every((i) => _stanje[i['id']] == null);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        key: const Key('dodaj-posle-igre'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Dodaj za prijatelja',
            textAlign: TextAlign.center,
            style: t.naslov(velicina: 16, tezina: FontWeight.w800),
          ),
          Text(
            'Pa se zovite u igru kad god poželite.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12.5, boja: slabo),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final i in ostali)
                ActionChip(
                  key: Key('dodaj-${i['id']}'),
                  avatar: AvatarSlika(i['avatar'] as String, velicina: 16),
                  label: Text(switch (_stanje[i['id']]) {
                    'prijatelj' => '${i['ime']} ✓',
                    'poslato' => '${i['ime']} · poslato',
                    _ => '+ ${i['ime']}',
                  }),
                  onPressed: _stanje[i['id']] != null || _sviRadim ? null : () => _dodaj(i),
                ),
            ],
          ),
          if (widget.domacin && ostali.length > 1 && nijedan) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                key: const Key('dodaj-sve'),
                onPressed: _sviRadim ? null : _dodajSve,
                icon: const Icon(Icons.group_add),
                label: Text('Dodaj sve (${ostali.length})'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
