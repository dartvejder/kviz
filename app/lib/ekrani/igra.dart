import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analitika.dart';
import '../api.dart';
import '../moje_sobe.dart';
import '../pozivnica.dart';
import '../prisustvo.dart';
import '../tema.dart';
import '../tokom_igre.dart';
import '../push.dart';
import '../obavestenja.dart';
import '../zvuk.dart';
import '../konfete.dart';
import '../znacke.dart';
import '../oblasti.dart';
import '../ponavljanje.dart';
import '../revans.dart';
import 'dueli.dart';
import 'pregled.dart';
import 'prijatelji.dart';

/// Soba: čekaonica, pitanja, otkrivanje i kraj, sve iz stanja sa servera.
class IgraEkran extends StatefulWidget {
  const IgraEkran({
    super.key,
    required this.kod,
    this.solo = false,
    this.izazov = false,
    this.nova = false,
    this.poLinku = false,
    this.od,
  });
  final String kod;
  final bool solo;

  /// Ušao sam preko linka (Viber...): posle ulaska postajem prijatelj sa [od] (ko je podelio link;
  /// bez njega moderator sobe).
  final bool poLinku;
  final String? od;

  /// Upravo napravljena soba: moderator odmah vidi opcije (oblasti, težina, timovi).
  final bool nova;

  /// Dnevni izazov: igra se sam, jednom.
  final bool izazov;
  @override
  State<IgraEkran> createState() => _IgraEkranState();
}

class _IgraEkranState extends State<IgraEkran> with WidgetsBindingObserver {
  late final Soba _soba = Api.i.udji(widget.kod);
  StreamSubscription? _sub;
  Map<String, dynamic>? _s;
  String? _greska;
  bool _soloPokrenut = false;
  final _reakcije = <_Reakcija>[];
  int _rid = 0;

  /// Poruka posle otkrivanja ("Preuzimaš vođstvo!"), sa brojem da se ne pomeša sa prethodnom.
  (int, Trenutak)? _trenutak;

  /// 50:50: koje odgovore ne prikazujem, po broju pitanja.
  final Map<int, List<int>> _sakriveno = {};
  String? _faza;
  int? _pitanje;
  bool _prelazim = false;
  bool _linkPrihvacen = false;

  /// Posle ulaska preko linka: onaj ko je podelio link ulazi u moj krug prijatelja.
  Future<void> _prihvatiLink() async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      final p = await Api.i.prihvatiLink(kod: widget.kod, od: widget.od);
      if (p == null) return;
      final tekst = '${p['ime']} je sada u tvom krugu prijatelja.';
      if (TokomIgre.i.uPartiji) {
        TokomIgre.i.dodaj(Propusteno(tekst: tekst, avatar: p['avatar'] as String?));
      } else {
        poruke.showSnackBar(SnackBar(content: Text('${p['avatar']} $tekst')));
      }
    } catch (_) {
      // Nije bitno za igru.
    }
  }

  /// "Igraj ponovo": moderator je napravio novu sobu, svi prelaze tamo.
  void _predjiU(String kod) {
    if (_prelazim) return;
    _prelazim = true;
    MojeSobe.zaboravi(widget.kod);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod)));
    });
  }

  /// Poziv telefonom ili druga aplikacija: kad igraš sam, server zaustavlja sat (izazov, brza igra
  /// i igra sa društvom idu dalje, server sam odlučuje).
  @override
  void didChangeAppLifecycleState(AppLifecycleState stanje) {
    if (stanje == AppLifecycleState.paused || stanje == AppLifecycleState.hidden) {
      if (widget.solo) _soba.posalji({'t': 'pauza'});
    } else if (stanje == AppLifecycleState.resumed) {
      if (widget.solo) _soba.posalji({'t': 'nastavi'});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TokomIgre.i.otvorenEkranIgre();
    // Da se posle "Nazad" vratim u sobu sa početnog ekrana.
    if (!widget.solo && !widget.izazov) MojeSobe.zapamti(widget.kod);
    _sub = _soba.stanja.listen((m) {
      if (!mounted) return;
      if (m['t'] == 'greska') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m['poruka'])));
      } else if (m['t'] == 'reakcija') {
        final id = ++_rid;
        final igrac = _igraci(_s ?? const {'igraci': []}).where((i) => i['id'] == m['id']).firstOrNull;
        setState(() => _reakcije.add(_Reakcija(id, m['e'], igrac?['ime'] ?? '')));
        Future.delayed(const Duration(milliseconds: 2600), () {
          if (mounted) setState(() => _reakcije.removeWhere((r) => r.id == id));
        });
      } else if (m['t'] == 'pola') {
        Zvuk.i.pola();
        setState(() => _sakriveno[m['pitanje'] as int] = (m['sakrij'] as List).cast<int>());
      } else if (m['t'] == 'zatvoreno') {
        if (m['kod'] == 4001 || m['kod'] == 4004) MojeSobe.zaboravi(widget.kod);
        setState(() => _greska = porukaZatvaranja(m['kod'] as int?, m['razlog'] as String?));
      } else {
        // Kad partija krene, nijedna traka sa dna ne sme da ostane preko odgovora.
        if (m['faza'] == 'pitanje' && _s?['faza'] != 'pitanje' && _s?['faza'] != 'otkriveno') {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
        }
        _zvukZa(m);
        setState(() {
          _s = m;
          // 50:50 važi samo za partiju u kojoj je iskorišćen. Bez ovoga bi posle
          // "Još jednom" ista pozicija pitanja u novoj partiji ostala bez dva
          // odgovora, a među njima je mogao biti i tačan.
          if (m['faza'] == 'kraj' || m['faza'] == 'cekaonica') _sakriveno.clear();
        });
        // Ko je rekao "Ne ovaj put", ostaje na kraju partije (može da se predomisli).
        if (prelaziURevans(m, Api.i.nalog?.id)) _predjiU(m['sledeca'] as String);
        if (widget.poLinku && !_linkPrihvacen && _igraci(m).any((i) => i['id'] == Api.i.nalog!.id)) {
          _linkPrihvacen = true;
          _prihvatiLink();
        }
        // Nova soba se otvara odmah (čekaonica sa kodom i pozivom); opcije se menjaju tu, dok ekipa stiže.
        // "Vežbaj sam" i izazov: soba se odmah pokreće.
        if ((widget.solo || widget.izazov) && !_soloPokrenut && m['faza'] == 'cekaonica') {
          _soloPokrenut = true;
          _soba.posalji({'t': 'pokreni'});
        }
      }
    });
  }

  @override
  void dispose() {
    // Gotova partija ne ostaje u "Tvoje sobe" na početnom ekranu.
    if (_s?['faza'] == 'kraj') MojeSobe.zaboravi(widget.kod);
    TokomIgre.i.uPartiji = false;
    TokomIgre.i.zatvorenEkranIgre();
    Prisustvo.i.uPartiji = false;
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _soba.zatvori();
    super.dispose();
  }

  bool get _moderator => _s?['moderatorId'] == Api.i.nalog!.id;

  /// Zvuk i vibracija kad se odgovor otkrije i na kraju partije.
  void _zvukZa(Map<String, dynamic> m) {
    final faza = m['faza'] as String?;
    final p = m['pitanje'] as Map<String, dynamic>?;
    final n = p?['n'] as int?;
    if (faza == 'otkriveno' && (_faza != 'otkriveno' || _pitanje != n)) {
      final moj = (p?['odgovori'] as Map?)?[Api.i.nalog!.id];
      final ja = _igraci(m).where((i) => i['id'] == Api.i.nalog!.id).firstOrNull;
      if (moj != null) {
        moj == p!['tacan'] ? Zvuk.i.tacno() : Zvuk.i.netacno();
      } else if (ja?['uIgri'] == true) {
        Zvuk.i.isteklo();
      }
      final tr = trenutakOtkrivanja(m, Api.i.nalog!.id);
      if (tr != null) {
        final id = ++_rid;
        _trenutak = (id, tr);
        if (tr.vodstvo) Future.delayed(const Duration(milliseconds: 450), Zvuk.i.vodstvo);
        Future.delayed(const Duration(milliseconds: 2700), () {
          if (mounted && _trenutak?.$1 == id) setState(() => _trenutak = null);
        });
      }
      // "5 tačnih zaredom": leti preko ekrana kao reakcija.
      for (final i in _igraci(m)) {
        final poruka = porukaZaredom(i['zaredom'] as int? ?? 0);
        if (i['uIgri'] != true || poruka == null) continue;
        final id = ++_rid;
        final ja = i['id'] == Api.i.nalog!.id;
        _reakcije.add(_Reakcija(id, '🔥', ja ? 'Ti: $poruka' : '${i['ime']}: $poruka'));
        Future.delayed(const Duration(milliseconds: 2600), () {
          if (mounted) setState(() => _reakcije.removeWhere((r) => r.id == id));
        });
      }
    }
    if (faza == 'kraj' && _faza != null && _faza != 'kraj') {
      _pobedio(m) ? Zvuk.i.pobeda() : Zvuk.i.kraj();
      Analitika.i.jednom('prva_partija');
      final vrsta = widget.izazov
          ? 'izazov'
          : widget.solo
          ? 'sam'
          : m['nasumicna'] == true
          ? 'brza'
          : 'soba';
      Analitika.i.dogadjaj('partija_zavrsena', podaci: {'vrsta': vrsta}, samoFirebase: true);
    }
    _faza = faza;
    _pitanje = n;
  }

  /// Da li sam pobedio (sam ili sa timom, nerešeno se računa). U igri
  /// bez protivnika nema pobede, pa se čuje običan zvuk kraja.
  bool _pobedio(Map<String, dynamic> m) {
    final igraci = _igraci(m).where((i) => i['uIgri'] == true).toList();
    final ja = igraci.where((i) => i['id'] == Api.i.nalog!.id).firstOrNull;
    if (ja == null || igraci.length < 2) return false;
    final timovi = (m['timovi'] as List?)?.cast<Map<String, dynamic>>();
    if (timovi != null && timovi.length == 2 && timovi.every((x) => (x['igraca'] as int) > 0)) {
      final moj = timovi.where((x) => x['tim'] == ja['tim']).firstOrNull;
      final drugi = timovi.where((x) => x['tim'] != ja['tim']).firstOrNull;
      if (moj != null && drugi != null) return (moj['prosek'] as num) >= (drugi['prosek'] as num);
    }
    final max = igraci.map((i) => i['poeni'] as int).reduce((a, b) => a > b ? a : b);
    return ja['poeni'] == max;
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    // Dok traje pitanje ili otkrivanje, pozivi i obaveštenja ne iskaču preko igre.
    TokomIgre.i.uPartiji = s?['faza'] == 'pitanje' || s?['faza'] == 'otkriveno';
    // Server zna da je igrač usred partije: pozivi prijatelja čekaju kraj.
    Prisustvo.i.uPartiji = TokomIgre.i.uPartiji;
    Widget telo;
    if (_greska != null) {
      telo = Center(child: Text(_greska!));
    } else if (s == null) {
      telo = const Center(child: CircularProgressIndicator());
    } else {
      telo = switch (s['faza']) {
        'cekaonica' => Cekaonica(s: s, soba: _soba, moderator: _moderator),
        'pitanje' ||
        'otkriveno' => PitanjeView(
          s: s,
          soba: _soba,
          sakriveno: _sakriveno,
          solo: widget.solo || widget.izazov,
          komentar: _trenutak != null && s['faza'] == 'otkriveno'
              ? TrenutakTraka(key: ValueKey(_trenutak!.$1), tr: _trenutak!.$2)
              : null,
        ),
        _ => Kraj(s: s, soba: _soba, moderator: _moderator, solo: widget.solo, izazov: widget.izazov),
      };
      {
        telo = Stack(
          children: [
            Positioned.fill(child: telo),
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: IgnorePointer(
                child: Column(
                  children: [for (final r in _reakcije) _LetecaReakcija(key: ValueKey(r.id), r: r)],
                ),
              ),
            ),
            // Dole, da ne pokrije tajmer i pitanje.
            Positioned(left: 12, right: 12, bottom: 14, child: VezaTraka(povezan: _soba.povezan)),
          ],
        );
      }
    }
    return KvizEkran(
      tema: temaOd(context),
      naslov: _naslov(s),
      akcije: [
        ZvonceIgre(onUdji: Push.i.uSobu),
        if (!widget.solo && !widget.izazov)
          Builder(
            builder: (c) => IconButton(
              tooltip: 'Pozovi',
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: () => pozoviUSobu(
                c,
                widget.kod,
                {for (final i in (_s?['igraci'] as List?) ?? const []) (i as Map)['id'] as String},
                slot: mojSlot(_s),
                soba: _soba,
              ),
            ),
          ),
      ],
      body: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: telo),
      ),
    );
  }
}

extension on _IgraEkranState {
  /// Tokom pitanja zaglavlje pokazuje broj pitanja; kod sobe se deli iz čekaonice.
  String _naslov(Map<String, dynamic>? s) {
    final p = s?['pitanje'] as Map<String, dynamic>?;
    final igra = (s?['faza'] == 'pitanje' || s?['faza'] == 'otkriveno') && p != null;
    final broj = igra ? '${(p['n'] as int) + 1} / ${p['ukupno']}' : null;
    if (widget.izazov) return broj == null ? 'Dnevni izazov' : 'Izazov · $broj';
    if (s?['ponovi'] == true) return broj == null ? 'Ponavljanje' : 'Ponavljanje · $broj';
    if (widget.solo) return broj == null ? 'Igraj sam' : 'Sam · $broj';
    if (s?['faza'] == 'kraj') return 'Kraj partije';
    if ((s?['senka'] as Map?)?['duel'] == true) return broj == null ? 'Duel' : 'Duel · $broj';
    if (s?['senka'] != null) return broj == null ? 'Protiv snimka' : 'Snimak · $broj';
    if (s?['nasumicna'] == true) return broj == null ? 'Brza igra' : 'Brza · $broj';
    return broj == null ? 'Soba ${widget.kod}' : 'Pitanje $broj';
  }
}

/// Brza igra: "Počinje za 7 s" dok traje odbrojavanje, inače "Čekamo još bar jednog igrača".
class Odbrojavanje extends StatefulWidget {
  const Odbrojavanje({super.key, required this.startU, required this.pomak});
  final int startU;
  final int pomak;
  @override
  State<Odbrojavanje> createState() => _OdbrojavanjeState();
}

class _OdbrojavanjeState extends State<Odbrojavanje> {
  Timer? _tik;

  @override
  void initState() {
    super.initState();
    _tik = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tik?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final sad = DateTime.now().millisecondsSinceEpoch + widget.pomak;
    final ostalo = widget.startU > 0 ? ((widget.startU - sad) / 1000).ceil().clamp(0, 99) : -1;
    return Container(
      key: const Key('odbrojavanje'),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
      decoration: BoxDecoration(
        color: ostalo >= 0 ? t.primarna : t.povrsina2,
        borderRadius: BorderRadius.circular(t.zaobljenje + 4),
      ),
      child: Column(
        children: [
          if (ostalo >= 0) ...[
            Text('Počinje za', style: t.tekstStil(boja: t.naPrimarnoj)),
            Text(
              '$ostalo',
              style: t.naslov(velicina: 44, boja: t.naPrimarnoj, tezina: FontWeight.w900),
            ),
            Text('Ko uđe do tada, igra.', style: t.tekstStil(velicina: 13, boja: t.naPrimarnoj)),
          ] else ...[
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(height: 10),
            Text('Čekamo još bar jednog igrača…', style: t.tekstStil(), textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

List<Map<String, dynamic>> _igraci(Map<String, dynamic> s) => (s['igraci'] as List).cast<Map<String, dynamic>>();

class Cekaonica extends StatelessWidget {
  const Cekaonica({super.key, required this.s, required this.soba, required this.moderator});
  final Map<String, dynamic> s;
  final Soba soba;
  final bool moderator;

  @override
  Widget build(BuildContext context) {
    final igraci = _igraci(s);
    final ja = igraci.firstWhere((i) => i['id'] == Api.i.nalog!.id, orElse: () => {});
    final opcije = s['opcije'] as Map<String, dynamic>;
    final spremni = igraci.where((i) => i['spreman'] == true || i['id'] == s['moderatorId']).length;
    final prozivka = (s['prozivkaDo'] as int) > 0;
    final timovi = opcije['timovi'] == true;
    final t = temaOd(context);
    final nasumicna = s['nasumicna'] == true;
    final opisOpcija =
        '${opcije['vreme']} s po pitanju · pauza ${opcije['pauza'] ?? 5} s · ${opcije['brojPitanja']} pitanja · '
        '${opcije['dzokeri'] == false ? 'bez džokera' : 'džokeri'} · '
        '${tezine[opcije['tezina']] ?? 'sve težine'}${timovi ? ' · timovi' : ''} · '
        '${(opcije['oblasti'] as List).isEmpty ? 'sve oblasti' : (opcije['oblasti'] as List).join(', ')}';
    // Sve na jedan ekran: kratka kartica sa kodom, igrači, trajanje u jednom redu, pa dugme za
    // pokretanje i reakcije ispod njega.
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(color: t.povrsina2, borderRadius: BorderRadius.circular(t.zaobljenje + 4)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'KOD',
                    style: t
                        .tekstStil(velicina: 12, tezina: FontWeight.w800, boja: t.tekst.withValues(alpha: .7))
                        .copyWith(letterSpacing: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SelectableText(
                      s['kod'],
                      style: t
                          .naslov(velicina: 28, boja: t.istaknut, tezina: FontWeight.w800)
                          .copyWith(letterSpacing: 5),
                    ),
                  ),
                  if (!nasumicna)
                    Text(
                      'čeka 24 h',
                      style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .6)),
                    ),
                ],
              ),
              if (nasumicna) ...[
                if (ja['ime'] != null)
                  Text(
                    'Tvoj nadimak: ${ja['avatar'] ?? ''} ${ja['ime']}',
                    style: t.naslov(velicina: 16, boja: t.istaknut, tezina: FontWeight.w800),
                  ),
                const SizedBox(height: 4),
                Text(
                  s['senka'] != null
                      ? 'Igraš protiv snimka: ranije odigrane partije pravog igrača na istim pitanjima. '
                            'Odgovara onda kad je odgovorio i on.'
                      : 'Brza igra sa nepoznatima: svi igraju pod nadimkom, prava imena se ne vide. '
                            'Partija kreće sama čim su bar dvojica u sobi.',
                  style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .8)),
                ),
              ] else ...[
                const SizedBox(height: 8),
                // Jedno dugme: prijatelji iz Kviza (sa stanjem) i link za sve ostale.
                Builder(
                  builder: (c) => FilledButton.icon(
                    key: const Key('pozovi-prijatelje'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                    onPressed: () => pozoviUSobu(
                      c,
                      s['kod'],
                      {for (final i in igraci) i['id'] as String},
                      slot: mojSlot(s),
                      soba: soba,
                    ),
                    icon: const Icon(Icons.person_add_alt_1, size: 20),
                    label: const Text('Pozovi'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (prozivka)
          Card(
            color: t.primarna,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Moderator proziva: svi da potvrde da su spremni!',
                style: t.tekstStil(boja: t.naPrimarnoj),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        const SizedBox(height: 10),
        Text(
          nasumicna ? 'Igrači (${igraci.length})' : 'Igrači ($spremni/${igraci.length} spremno)',
          style: t.naslov(velicina: 15, tezina: FontWeight.w700),
        ),
        if (timovi) ...[
          for (final tim in const [0, 1]) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 14, color: _bojaTima(tim)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(tim == 0 ? 'Plavi' : 'Crveni', style: t.naslov(velicina: 16, tezina: FontWeight.w800)),
                  ),
                  if (ja.isNotEmpty && ja['tim'] != tim)
                    TextButton(
                      onPressed: () => soba.posalji({'t': 'tim', 'tim': tim}),
                      child: Text(tim == 0 ? 'Pređi u Plave' : 'Pređi u Crvene'),
                    ),
                ],
              ),
            ),
            for (final i in igraci.where((i) => i['tim'] == tim)) _redIgraca(context, i),
          ],
          if (moderator)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => soba.posalji({'t': 'izmesaj'}),
                icon: const Icon(Icons.shuffle),
                label: const Text('Izmešaj timove'),
              ),
            ),
        ] else
          for (final i in igraci) _redIgraca(context, i),
        // Prijatelji pozvani iz Kviza: šta je sa pozivom (nestaju kad uđu).
        if (((s['pozvani'] as List?) ?? const []).isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Pozvani', style: t.naslov(velicina: 15, tezina: FontWeight.w700)),
          for (final p in (s['pozvani'] as List).cast<Map<String, dynamic>>()) RedPozvanog(p: p),
        ],
        const SizedBox(height: 10),
        // Brza igra i senka: nema moderatora, partija kreće sama.
        if (nasumicna)
          Odbrojavanje(startU: s['startU'] as int? ?? 0, pomak: soba.pomakSata)
        else if (moderator) ...[
          // Trajanje u jednom redu; sve ostalo (oblasti, težina, timovi...) iza ikone "Prilagodi".
          Row(
            children: [
              for (final (ikona, naziv, vreme, broj) in _OpcijeSheetState._brzi) ...[
                Expanded(
                  child: _Trajanje(
                    tekst: '$ikona $naziv',
                    izabrano: opcije['vreme'] == vreme && opcije['brojPitanja'] == broj,
                    onTap: () => soba.posalji({...opcije, 't': 'opcije', 'vreme': vreme, 'brojPitanja': broj}),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              IconButton.outlined(
                key: const Key('prilagodi'),
                tooltip: 'Prilagodi (oblasti, težina, timovi…)',
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => OpcijeSheet(opcije: opcije, soba: soba),
                ),
                icon: const Icon(Icons.tune),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
            child: Text(
              opisOpcija,
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .65)),
            ),
          ),
          Row(
            children: [
              if (igraci.length > 1) ...[
                IconButton.outlined(
                  tooltip: 'Prozovi sve (da potvrde da su spremni)',
                  onPressed: () => soba.posalji({'t': 'prozovi'}),
                  icon: const Icon(Icons.campaign),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: TemaDugme(
                  key: const Key('pokreni'),
                  glavno: true,
                  visina: 54,
                  poravnanje: MainAxisAlignment.center,
                  onTap: () => soba.posalji({'t': 'pokreni'}),
                  child: Text(
                    spremni < igraci.length ? 'Počni bez njih ($spremni)' : 'Pokreni',
                    style: t.naslov(velicina: 18, boja: t.naPrimarnoj),
                  ),
                ),
              ),
            ],
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              opisOpcija,
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .65)),
            ),
          ),
          FilledButton(
            onPressed: () => soba.posalji({'t': 'spreman', 'da': ja['spreman'] != true}),
            child: Text(ja['spreman'] == true ? 'Nisam spreman' : 'Spreman sam'),
          ),
        ],
        const SizedBox(height: 14),
        ReakcijeTraka(soba: soba),
      ],
    );
  }

  Widget _redIgraca(BuildContext context, Map<String, dynamic> i) {
    final t = temaOd(context);
    final spreman = i['spreman'] == true || i['id'] == s['moderatorId'];
    final ja = i['id'] == Api.i.nalog!.id;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      // Dodir na drugog igrača: ukloni iz kruga, blokiraj, prijavi.
      onTap: ja || i['senka'] == true
          ? null
          : () => s['nasumicna'] == true
                ? meniIgraca(context, i, zahtevIzSobe: s['kod'] as String)
                : meniIgraca(context, i, prijatelj: true),
      leading: Text(i['avatar'], style: const TextStyle(fontSize: 26)),
      title: Text(
        i['ime'] + (i['id'] == s['moderatorId'] ? '  (moderator)' : ''),
        style: t.tekstStil(velicina: 15.5, tezina: FontWeight.w700),
      ),
      subtitle: Text(i['povezan'] == true ? 'u sobi' : 'nije tu'),
      trailing: Icon(spreman ? Icons.check_circle : Icons.hourglass_empty, color: spreman ? t.tacno : null),
    );
  }
}

/// Pozvani prijatelj u čekaonici: stigao mu je poziv, čeka kraj svoje partije, dobio je
/// obaveštenje na telefon, ili je rekao "Ne sada".
class RedPozvanog extends StatelessWidget {
  const RedPozvanog({super.key, required this.p});
  final Map<String, dynamic> p;

  static const narandzasta = Color(0xFFF2A33A);

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final (opis, ikona, boja) = switch (p['stanje']) {
      'ceka' => ('u partiji · poziv stiže čim završi', Icons.schedule, narandzasta),
      'push' => ('nije u Kvizu · poslato obaveštenje', Icons.notifications_none, t.tekst.withValues(alpha: .7)),
      'ne' => ('ne sada', Icons.close, t.netacno),
      'igra' => ('u drugoj partiji · poziv je video', Icons.sports_esports_outlined, narandzasta),
      'otisao' => ('izašao iz Kviza', Icons.logout, t.tekst.withValues(alpha: .7)),
      _ => ('u Kvizu · poziv je stigao', Icons.mark_email_read_outlined, t.tacno),
    };
    return Opacity(
      opacity: .8,
      child: ListTile(
        key: Key('pozvan-${p['id']}'),
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Text(p['avatar'] as String? ?? '🙂', style: const TextStyle(fontSize: 26)),
        title: Text(p['ime'] as String? ?? '', style: t.tekstStil(velicina: 15.5, tezina: FontWeight.w700)),
        subtitle: Text(opis, style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w600, boja: boja)),
        trailing: Icon(ikona, color: boja),
      ),
    );
  }
}

/// Prečica za trajanje partije u čekaonici (Brzo / Klasično / Maraton), jedna do druge.
class _Trajanje extends StatelessWidget {
  const _Trajanje({required this.tekst, required this.izabrano, required this.onTap});
  final String tekst;
  final bool izabrano;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final r = BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999);
    return Semantics(
      selected: izabrano,
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: r,
          onTap: onTap,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: r,
              color: izabrano ? t.primarna : t.povrsina,
              border: Border.all(color: izabrano ? t.primarna : (t.ivica ?? t.tekst.withValues(alpha: .2))),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tekst,
                maxLines: 1,
                style: t.tekstStil(velicina: 14.5, tezina: FontWeight.w800, boja: izabrano ? t.naPrimarnoj : null),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const tezine = {'lako': 'lakša pitanja', 'srednje': 'srednja pitanja', 'tesko': 'teža pitanja'};

Color _bojaTima(int tim) => tim == 0 ? const Color(0xFF2F80ED) : const Color(0xFFE5484D);

class OpcijeSheet extends StatefulWidget {
  const OpcijeSheet({super.key, required this.opcije, required this.soba});
  final Map<String, dynamic> opcije;
  final Soba soba;
  @override
  State<OpcijeSheet> createState() => _OpcijeSheetState();
}

class _OpcijeSheetState extends State<OpcijeSheet> {
  late double _vreme = ((widget.opcije['vreme'] as int).clamp(5, 30)).toDouble();
  late double _pauza = ((widget.opcije['pauza'] as int? ?? 5).clamp(1, 20)).toDouble();
  late bool _dzokeri = widget.opcije['dzokeri'] != false;
  late bool _timovi = widget.opcije['timovi'] == true;
  late String _tezina = widget.opcije['tezina'] as String? ?? 'sve';
  late double _broj = (widget.opcije['brojPitanja'] as int).toDouble();
  late final Set<String> _oblasti = {...(widget.opcije['oblasti'] as List).cast<String>()};
  late final Future<List<Map<String, dynamic>>> _sve = Api.i.oblasti();

  bool _sveOblasti = false;

  /// "Napredno" (tačno vreme, broj, pauza, džokeri, timovi, težina, oblasti) je
  /// sklopljeno, osim kad je soba već podešena mimo tri gotova izbora.
  late bool _napredno =
      !_naPresetu || _pauza.round() != 5 || !_dzokeri || _timovi || _tezina != 'sve' || _oblasti.isNotEmpty;

  bool get _naPresetu => _brzi.any((b) => _vreme.round() == b.$3 && _broj.round() == b.$4);

  static const _brzi = [('⚡', 'Brzo', 10, 10), ('📺', 'Klasično', 20, 10), ('🏃', 'Maraton', 20, 30)];

  /// Korak ± sa zaokruživanjem na korak (npr. 17 s → 15/20 s).
  double _korak(double v, double korak, double od, double doo, int smer) {
    final novo = smer > 0 ? ((v / korak).floor() + 1) * korak : ((v / korak).ceil() - 1) * korak;
    return novo.clamp(od, doo).toDouble();
  }

  Widget _stepper(String naziv, String vrednost, VoidCallback manje, VoidCallback vise) {
    final t = temaOd(context);
    Widget dugme(IconData ikona, VoidCallback f) => Material(
      color: t.povrsina2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(min(t.zaobljenje, 10)),
        side: BorderSide(color: t.ivica ?? t.tekst.withValues(alpha: .25)),
      ),
      child: InkWell(
        onTap: f,
        borderRadius: BorderRadius.circular(min(t.zaobljenje, 10)),
        child: SizedBox(width: 40, height: 40, child: Icon(ikona, size: 20, color: t.tekst)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(naziv, style: t.tekstStil(velicina: 15))),
          dugme(Icons.remove, manje),
          SizedBox(
            width: 64,
            child: Text(
              vrednost,
              textAlign: TextAlign.center,
              style: t.naslov(velicina: 17, tezina: FontWeight.w800),
            ),
          ),
          dugme(Icons.add, vise),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom + MediaQuery.viewPaddingOf(context).bottom,
      ),
      // Naslov i "Primeni" stoje gore (uvek vidljivi), ispod se lista pomera.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Opcije partije', style: t.naslov(velicina: 20, tezina: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      'Izaberi koliko dugo igrate.',
                      style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .75)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('primeni'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: _primeni,
                icon: const Icon(Icons.check),
                label: const Text('Primeni'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                Row(
                  children: [
                    for (final (i, (ikona, naziv, vreme, broj)) in _brzi.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final izabran = _vreme.round() == vreme && _broj.round() == broj;
                            return Material(
                              color: izabran
                                  ? Color.alphaBlend(t.primarna.withValues(alpha: .18), t.povrsina2)
                                  : t.povrsina2,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(t.zaobljenje),
                                side: BorderSide(
                                  color: izabran ? t.primarna : (t.ivica ?? t.tekst.withValues(alpha: .2)),
                                  width: izabran ? 2 : 1,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(t.zaobljenje),
                                onTap: () => setState(() {
                                  _vreme = vreme.toDouble();
                                  _broj = broj.toDouble();
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                                  child: Column(
                                    children: [
                                      Text('$ikona $naziv', style: t.naslov(velicina: 14, tezina: FontWeight.w800)),
                                      Text(
                                        '$broj × $vreme s',
                                        style: t.tekstStil(
                                          velicina: 12,
                                          tezina: FontWeight.w600,
                                          boja: t.tekst.withValues(alpha: .75),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (!_napredno)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('napredno'),
                      onPressed: () => setState(() => _napredno = true),
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('Napredno: vreme, oblasti, težina, timovi'),
                    ),
                  )
                else ...[
                  _stepper(
                    'Vreme po pitanju',
                    '${_vreme.round()} s',
                    () => setState(() => _vreme = _korak(_vreme, 5, 5, 30, -1)),
                    () => setState(() => _vreme = _korak(_vreme, 5, 5, 30, 1)),
                  ),
                  _stepper(
                    'Broj pitanja',
                    '${_broj.round()}',
                    () => setState(() => _broj = _korak(_broj, 5, 5, 50, -1)),
                    () => setState(() => _broj = _korak(_broj, 5, 5, 50, 1)),
                  ),
                  _stepper(
                    'Pauza između pitanja',
                    '${_pauza.round()} s',
                    () => setState(() => _pauza = _korak(_pauza, 1, 1, 20, -1)),
                    () => setState(() => _pauza = _korak(_pauza, 1, 1, 20, 1)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Džokeri (50:50 i Dupli poeni)'),
                    value: _dzokeri,
                    onChanged: (v) => setState(() => _dzokeri = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Timski mod (Plavi protiv Crvenih)'),
                    subtitle: const Text('Rezultat tima je prosek poena njegovih igrača.'),
                    value: _timovi,
                    onChanged: (v) => setState(() => _timovi = v),
                  ),
                  const Text('Težina'),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'sve', label: Text('Sve')),
                      ButtonSegment(value: 'lako', label: Text('Lako')),
                      ButtonSegment(value: 'srednje', label: Text('Srednje')),
                      ButtonSegment(value: 'tesko', label: Text('Teško')),
                    ],
                    selected: {_tezina},
                    onSelectionChanged: (v) => setState(() => _tezina = v.first),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 4, bottom: 12),
                    child: Text(
                      'Težina se računa iz odgovora svih igrača, pa je sve tačnija što se više igra.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  Row(
                    children: [
                      const Expanded(child: Text('Oblasti')),
                      Text(
                        _oblasti.isEmpty ? 'sve oblasti' : '${_oblasti.length} izabrano',
                        style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .75)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  FutureBuilder(
                    future: _sve,
                    builder: (context, snap) {
                      final sve = snap.data ?? const <Map<String, dynamic>>[];
                      // Prvo izabrane, pa ostale; dok se ne otvori "+N", vidi se samo prvih 6.
                      final poredak = [
                        ...sve.where((o) => _oblasti.contains(o['oblast'])),
                        ...sve.where((o) => !_oblasti.contains(o['oblast'])),
                      ];
                      final vidljive = _sveOblasti ? poredak : poredak.take(max(6, _oblasti.length)).toList();
                      return Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final o in vidljive)
                            FilterChip(
                              showCheckmark: false,
                              label: Text('${ikonaOblasti(o['oblast'])} ${o['oblast']}'),
                              selected: _oblasti.contains(o['oblast']),
                              onSelected: (da) =>
                                  setState(() => da ? _oblasti.add(o['oblast']) : _oblasti.remove(o['oblast'])),
                            ),
                          if (poredak.length > vidljive.length)
                            ActionChip(
                              label: Text('+${poredak.length - vidljive.length}'),
                              onPressed: () => setState(() => _sveOblasti = true),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _primeni() {
    widget.soba.posalji({
      't': 'opcije',
      'vreme': _vreme.round(),
      'pauza': _pauza.round(),
      'dzokeri': _dzokeri,
      'timovi': _timovi,
      'tezina': _tezina,
      'brojPitanja': _broj.round(),
      'oblasti': _oblasti.toList(),
    });
    Navigator.pop(context);
  }
}

class PitanjeView extends StatefulWidget {
  const PitanjeView({
    super.key,
    required this.s,
    required this.soba,
    required this.sakriveno,
    this.solo = false,
    this.komentar,
  });
  final Map<String, dynamic> s;

  /// Kratak komentar posle otkrivanja ("Jedini si znao!"): prikazuje se gore, umesto tajmera
  /// i poena, koji za to vreme kratko nestanu pa se vrate.
  final Widget? komentar;
  final Soba soba;
  final Map<int, List<int>> sakriveno;
  final bool solo;
  @override
  State<PitanjeView> createState() => _PitanjeViewState();
}

class _PitanjeViewState extends State<PitanjeView> {
  Timer? _tik;
  Timer? _sat;
  int? _mojIzbor;
  int _n = -1;

  /// Da li sat treba da kuca (pitanje traje, a još nisi odgovorio).
  bool _satKuca = false;

  /// Preostalo vreme (ms) pri poslednjem otkucaju, da se ne kucne dvaput.
  int _poslednjiOtkucaj = 1 << 30;

  /// Savet o džokerima u prvoj partiji (jednom na telefonu): null dok se ne učita.
  static bool? _savetVidjen;

  Future<void> _ucitajSavet() async {
    if (_savetVidjen != null) return;
    final p = await SharedPreferences.getInstance();
    _savetVidjen = p.getBool('savet_dzokeri') ?? false;
    if (mounted) setState(() {});
  }

  Future<void> _skloniSavet() async {
    _savetVidjen = true;
    if (mounted) setState(() {});
    final p = await SharedPreferences.getInstance();
    await p.setBool('savet_dzokeri', true);
  }

  @override
  void initState() {
    super.initState();
    _tik = Timer.periodic(const Duration(milliseconds: 200), (_) => setState(() {}));
    _ucitajSavet();
  }

  @override
  void dispose() {
    _tik?.cancel();
    _sat?.cancel();
    super.dispose();
  }

  /// Zakazuje sledeći otkucaj sata. Do poslednjih 10 sekundi naizmenično
  /// tik-tak svake sekunde, od 10 do 5 sekundi tik koji se penje po tonu, a
  /// u poslednjih 5 sekundi dva otkucaja u sekundi, sve viša i glasnija.
  void _zakaziSat() {
    _sat?.cancel();
    if (!mounted || widget.s['faza'] == 'otkriveno') return;
    final p = widget.s['pitanje'] as Map<String, dynamic>?;
    if (p == null) return;
    final n = p['n'] as int;
    final sad = DateTime.now().millisecondsSinceEpoch + widget.soba.pomakSata;
    final ostalo = (p['krajU'] as int) - sad;
    if (ostalo <= 0) return;
    final korak = ostalo > 5000 ? 1000 : 500;
    var sledeci = (ostalo ~/ korak) * korak;
    if (sledeci >= _poslednjiOtkucaj) sledeci = _poslednjiOtkucaj - korak;
    if (sledeci <= 0) return;
    _sat = Timer(Duration(milliseconds: (ostalo - sledeci).clamp(0, 600000)), () {
      if (!mounted || _n != n) return;
      _poslednjiOtkucaj = sledeci;
      if (_satKuca && widget.s['faza'] != 'otkriveno') {
        final int nivo;
        if (sledeci > 10000) {
          nivo = (sledeci ~/ 1000).isEven ? 0 : -1;
        } else if (sledeci > 5000) {
          nivo = 11 - sledeci ~/ 1000;
        } else {
          nivo = 6 + (5000 - sledeci) ~/ 1000;
        }
        Zvuk.i.otkucaj(nivo);
      }
      _zakaziSat();
    });
  }

  void _odgovori(int k, int n) {
    setState(() => _mojIzbor = k);
    Zvuk.i.klik();
    widget.soba.posalji({'t': 'odgovor', 'pitanje': n, 'izbor': k});
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final p = widget.s['pitanje'] as Map<String, dynamic>;
    final n = p['n'] as int;
    if (n >= 3 && _savetVidjen == false) WidgetsBinding.instance.addPostFrameCallback((_) => _skloniSavet());
    if (n != _n) {
      _n = n;
      _mojIzbor = null;
      _poslednjiOtkucaj = 1 << 30;
      WidgetsBinding.instance.addPostFrameCallback((_) => _zakaziSat());
    }
    final otkriveno = widget.s['faza'] == 'otkriveno';
    final ja = Api.i.nalog!.id;
    final opcije = (p['opcije'] as List).cast<String>();
    final sad = DateTime.now().millisecondsSinceEpoch + widget.soba.pomakSata;
    final ostalo = ((p['krajU'] as int) - sad).clamp(0, 600000);
    final ukupno = ((widget.s['opcije'] as Map)['vreme'] as int) * 1000;
    final sekunde = (ostalo / 1000).ceil();
    final igraci = _igraci(widget.s);
    final mene = igraci.where((i) => i['id'] == ja).firstOrNull;
    final uIgri = mene?['uIgri'] == true;
    final poeni = (p['poeni'] as Map?)?.cast<String, int>() ?? {};
    final sakrij = widget.sakriveno[n] ?? const <int>[];
    final dupli = (widget.s['dupli'] as List?)?.contains(ja) == true;
    final dzokeri = (widget.s['opcije'] as Map)['dzokeri'] != false && widget.s['izazov'] == null;
    final iskorisceno = (mene?['dzokeri'] as Map?) ?? const {};
    final mogu = !otkriveno && uIgri && _mojIzbor == null;

    // Sat kuca dok teče vreme i dok nisi odgovorio (vidi _zakaziSat).
    _satKuca = mogu;

    // Ko je šta izabrao (stiže tek posle otkrivanja).
    final izbori = ((p['odgovori'] as Map?) ?? const {}).cast<String, dynamic>();
    final poId = {for (final i in igraci) i['id'] as String: i};

    Widget ko(int k, Color boja) {
      final ovi = [
        for (final e in izbori.entries)
          if (e.value == k && poId[e.key] != null) poId[e.key]!,
      ];
      if (ovi.isEmpty) return const SizedBox.shrink();
      final prikaz = ovi.take(4).toList();
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final i in prikaz) ...[
            Text(i['avatar'] as String, style: const TextStyle(fontSize: 18)),
            if (prikaz.length == 1 && i['id'] == ja)
              Padding(
                padding: const EdgeInsets.only(left: 3),
                child: Text(
                  'Ti',
                  style: t.tekstStil(velicina: 12, boja: boja, tezina: FontWeight.w800),
                ),
              ),
            if (k == p['tacan'] && (poeni[i['id']] == 5 || poeni[i['id']] == 10))
              Text('⚡', style: t.tekstStil(velicina: 12, boja: boja)),
          ],
          if (ovi.length > prikaz.length)
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: Text('+${ovi.length - prikaz.length}', style: t.tekstStil(velicina: 12, boja: boja)),
            ),
        ],
      );
    }

    Widget odgovor(int k) {
      final tacan = otkriveno && k == p['tacan'];
      final pogresan = otkriveno && k == (izbori[ja] ?? _mojIzbor) && !tacan;
      final izabran = !otkriveno && k == _mojIzbor;
      final skriven = sakrij.contains(k) && !otkriveno;
      Color? poz;
      Color? tekst;
      Color? okvir;
      if (t.mreza) {
        poz = tacan
            ? t.tacno
            : pogresan
            ? t.netacno
            : t.bojeOdgovora[k];
        tekst = Colors.white;
      } else if (tacan) {
        poz = t.tacno;
        tekst = Colors.white;
      } else if (pogresan) {
        // Tvoj pogrešan: uokviren, ne pun crven.
        poz = Color.alphaBlend(t.netacno.withValues(alpha: .22), t.pozadinaBoja);
        okvir = t.netacno;
        tekst = t.svetla ? t.tekst : Colors.white;
      } else if (izabran) {
        // Zaključan odgovor: ivica i katanac, da ne liči na dugme koje tek treba pritisnuti.
        poz = Color.alphaBlend(t.primarna.withValues(alpha: .16), t.povrsina);
        okvir = t.primarna;
      }
      final prigusen = skriven || (otkriveno && !tacan && !pogresan) || (!otkriveno && _mojIzbor != null && !izabran);
      final slovo = 'ABCD'[k];
      final bojaKo = tekst ?? t.naPovrsini;
      final dugme = TemaDugme(
        onTap: mogu && !skriven ? () => _odgovori(k, n) : null,
        pozadina: poz,
        tekst: tekst,
        okvir: t.mreza ? null : okvir,
        visina: t.mreza ? 96 : 56,
        senka: t.mreza
            ? [BoxShadow(offset: const Offset(0, 5), color: Colors.black.withValues(alpha: .18))]
            : tacan
            ? [BoxShadow(color: t.tacno.withValues(alpha: .55), blurRadius: 22, spreadRadius: 1)]
            : (pogresan ? const [] : null),
        obris: t.mreza && izabran ? t.tekst : null,
        poravnanje: t.mreza ? MainAxisAlignment.center : MainAxisAlignment.start,
        child: t.mreza
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SlovoTeme(slovo, boja: Colors.white.withValues(alpha: .3), tekst: Colors.white),
                  const SizedBox(height: 6),
                  Text(skriven ? '' : opcije[k], textAlign: TextAlign.center),
                  if (otkriveno) Padding(padding: const EdgeInsets.only(top: 4), child: ko(k, Colors.white)),
                ],
              )
            : Row(
                children: [
                  SlovoTeme(
                    slovo,
                    boja: tacan ? Colors.white.withValues(alpha: .25) : null,
                    tekst: tacan ? tekst : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(skriven ? '' : opcije[k])),
                  if (otkriveno) ko(k, bojaKo),
                  if (izabran) Icon(Icons.lock, size: 18, color: t.primarna),
                ],
              ),
      );
      final sadrzaj = AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: prigusen ? .4 : 1,
        child: dugme,
      );
      // Tačan odgovor kratko "iskoči" pri otkrivanju.
      if (!tacan) return sadrzaj;
      return TweenAnimationBuilder<double>(
        key: ValueKey('tacan-$n'),
        tween: Tween(begin: .94, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.elasticOut,
        builder: (_, v, c) => Transform.scale(scale: v, child: c),
        child: sadrzaj,
      );
    }

    final stil = t.tekstStil(velicina: 13, tezina: FontWeight.w700, boja: t.tekst.withValues(alpha: .85));
    final sledece = otkriveno
        // Server šalje stvarnu pauzu (duža kad pitanje ima opis); stariji server samo opciju.
        ? (((p['krajU'] as int) + (p['pauza'] as int? ?? (widget.s['opcije'] as Map)['pauza'] as int? ?? 5) * 1000 - sad) / 1000).ceil()
        : 0;
    final odgovorilo = igraci.where((i) => i['uIgri'] == true && i['odgovorio'] == true).length;
    final igraju = igraci.where((i) => i['uIgri'] == true).length;
    final zivih = igraci.where((i) => i['uIgri'] == true && i['senka'] != true).length;
    final komentar = widget.komentar;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            AnimatedOpacity(
              opacity: komentar == null ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Column(
                children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _Cip(tekst: '${ikonaOblasti(p['oblast'] as String)} ${p['oblast']}'),
              ),
            ),
            TajmerTeme(deo: otkriveno ? 0 : ostalo / ukupno, sekunde: otkriveno ? 0 : sekunde, velicina: 64),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (otkriveno && p['id'] is int)
                      IconButton(
                        tooltip: 'Prijavi loše pitanje',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.flag_outlined, size: 20, color: t.tekst.withValues(alpha: .6)),
                        onPressed: () => prijaviPitanje(context, p['id'] as int, p['tekst'] as String),
                      ),
                    Flexible(
                      child: MojiPoeni(s: widget.s, dupli: dupli),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TrakaTeme(deo: otkriveno ? 0 : ostalo / ukupno),
                ],
              ),
            ),
            if (komentar != null) Positioned.fill(child: IgnorePointer(child: Center(child: komentar))),
          ],
        ),
        if (!widget.solo) ...[const SizedBox(height: 10), TrakaPoena(s: widget.s, poeni: otkriveno ? poeni : null)],
        // Prva partija: kratko objašnjenje džokera tačno kad zatrebaju (posle 3. pitanja nestaje).
        if (dzokeri && uIgri && _savetVidjen == false)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Material(
              key: const Key('savet-dzokeri'),
              color: t.panel,
              borderRadius: BorderRadius.circular(t.zaobljenje),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    const Text('💡', style: TextStyle(fontSize: 18)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Džokeri su ispod odgovora: 50:50 sklanja dva netačna, ×2 duplira poene (i minus). '
                        'Svaki jednom po partiji.',
                        style: t.tekstStil(velicina: 13, tezina: FontWeight.w500),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Razumem',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _skloniSavet,
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text(
          p['tekst'],
          style: t.naslov(velicina: 22, tezina: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        if (t.mreza)
          Column(
            children: [
              for (final red in const [
                [0, 1],
                [2, 3],
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(child: odgovor(red[0])),
                      const SizedBox(width: 10),
                      Expanded(child: odgovor(red[1])),
                    ],
                  ),
                ),
            ],
          )
        else
          for (var k = 0; k < opcije.length; k++)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: odgovor(k)),
        // Posle otkrivanja: kratak opis tačnog odgovora (isti kao u pregledu posle partije).
        if (otkriveno && p['opis'] is String) OpisOtkrivanja(opis: p['opis'] as String),
        if (dzokeri && uIgri && !otkriveno)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: DzokerDugme(
                    key: const Key('dzoker-pola'),
                    dupli: false,
                    iskorisceno: iskorisceno['pola'] == true,
                    onTap: mogu && iskorisceno['pola'] != true
                        ? () => widget.soba.posalji({'t': 'dzoker', 'vrsta': 'pola', 'pitanje': n})
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DzokerDugme(
                    key: const Key('dzoker-dupli'),
                    dupli: true,
                    ukljuceno: dupli,
                    iskorisceno: iskorisceno['dupli'] == true && !dupli,
                    onTap: mogu && iskorisceno['dupli'] != true
                        ? () {
                            Zvuk.i.dupli();
                            widget.soba.posalji({'t': 'dzoker', 'vrsta': 'dupli', 'pitanje': n});
                          }
                        : null,
                  ),
                ),
              ],
            ),
          ),
        // "Ne znam": preskače pitanje bez minusa (0 poena); partija ne čeka na mene.
        if (mogu)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Center(
              child: OutlinedButton.icon(
                key: const Key('ne-znam'),
                onPressed: () => _odgovori(-1, n),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.tekst,
                  side: BorderSide(color: t.tekst.withValues(alpha: .35)),
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(Icons.skip_next_rounded, size: 18),
                label: Text('Ne znam', style: t.tekstStil(velicina: 13, tezina: FontWeight.w800)),
              ),
            ),
          ),
        if (!otkriveno && _mojIzbor == -1 && igraju <= 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Preskočeno, 0 poena', textAlign: TextAlign.center, style: stil),
          ),
        if (!otkriveno && _mojIzbor != null && igraju > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              odgovorilo >= igraju ? '🔒 Zaključano' : '🔒 Zaključano · čekamo još ${igraju - odgovorilo} od $igraju',
              textAlign: TextAlign.center,
              style: stil,
            ),
          ),
        if (!uIgri) Text('Gledaš ovu partiju. Igraš od revanša.', textAlign: TextAlign.center, style: stil),
        if (otkriveno && !widget.solo) ...[const SizedBox(height: 4), ReakcijeTraka(soba: widget.soba)],
        const SizedBox(height: 12),
        // Igraš sam (i protiv snimka): "Dalje" preskače pauzu posle otkrivanja.
        if (otkriveno && uIgri && zivih == 1 && sledece > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TemaDugme(
              key: const Key('dalje'),
              glavno: true,
              visina: 52,
              poravnanje: MainAxisAlignment.center,
              onTap: () => widget.soba.posalji({'t': 'dalje', 'pitanje': p['n']}),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (p['n'] as int) + 1 < (p['ukupno'] as int) ? 'Dalje ($sledece)' : 'Rezultati ($sledece)',
                    style: t.naslov(velicina: 17, boja: t.naPrimarnoj),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.arrow_forward, color: t.naPrimarnoj),
                ],
              ),
            ),
          )
        else if (otkriveno && sledece > 0 && (p['n'] as int) + 1 < (p['ukupno'] as int))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Sledeće pitanje za $sledece s', textAlign: TextAlign.center, style: stil),
          ),
      ],
    );
  }
}

/// Mali zaobljeni čip: oblast pitanja.
class _Cip extends StatelessWidget {
  const _Cip({required this.tekst});
  final String tekst;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.povrsina,
        borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999),
        border: Border.all(color: t.ivica ?? t.tekst.withValues(alpha: .2)),
      ),
      child: Text(
        tekst,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.tekstStil(velicina: 13, boja: t.naPovrsini, tezina: FontWeight.w800),
      ),
    );
  }
}

/// Rezultat timova: Plavi prosek : prosek Crveni.
class TimoviTraka extends StatelessWidget {
  const TimoviTraka({super.key, required this.timovi, this.velika = false});
  final List<Map<String, dynamic>> timovi;
  final bool velika;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    Widget strana(Map<String, dynamic> tim) => Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: velika ? 14 : 8),
        decoration: BoxDecoration(
          color: _bojaTima(tim['tim'] as int),
          borderRadius: BorderRadius.circular(min(t.zaobljenje, 14)),
        ),
        child: Column(
          children: [
            Text(
              '${tim['naziv']} (${tim['igraca']})',
              style: t.tekstStil(velicina: velika ? 15 : 13, boja: Colors.white, tezina: FontWeight.w700),
            ),
            Text(
              _broj(tim['prosek']),
              style: t.naslov(velicina: velika ? 30 : 20, boja: Colors.white, tezina: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [strana(timovi[0]), const SizedBox(width: 10), strana(timovi[1])]),
    );
  }

  static String _broj(dynamic x) {
    final v = (x as num).toDouble();
    return v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1).replaceAll('.', ',');
  }
}

class Kraj extends StatefulWidget {
  const Kraj({
    super.key,
    required this.s,
    required this.soba,
    required this.moderator,
    required this.solo,
    this.izazov = false,
  });
  final Map<String, dynamic> s;
  final Soba soba;
  final bool moderator;
  final bool solo;
  final bool izazov;

  @override
  State<Kraj> createState() => _KrajState();
}

class _KrajState extends State<Kraj> {
  Future<Map<String, dynamic>>? _izazov;

  /// Posle partije protiv senke: nova senka (druga partija nekog igrača), nova soba.
  Future<void> _novaSenka(BuildContext context) async {
    final nav = Navigator.of(context);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final s = await Api.i.senka();
      if (s == null) {
        poruke.showSnackBar(const SnackBar(content: Text('Trenutno nema drugih snimljenih partija.')));
        return;
      }
      await nav.pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: s.$1)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// Revanš u duelu: odmah nova partija sam; na njenom kraju "Izazovi prijatelje" šalje ista pitanja.
  Future<void> _revans(BuildContext context) async {
    final nav = Navigator.of(context);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final kod = await Api.i.novaSoba();
      poruke.showSnackBar(
        const SnackBar(content: Text('Odigraj ova pitanja, pa na kraju izaberi „Izazovi prijatelje“.')),
      );
      await nav.pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod, solo: true)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 4500), () {
      if (mounted) setState(() => _konfeteGotove = true);
    });
    // Pitanja koja nisam znao idu na spisak "Ponovi šta nisi znao" (samo na ovom telefonu).
    final pregled = widget.s['pregled'];
    final ja = Api.i.nalog?.id;
    if (pregled is List && ja != null) Greske.zapamti(pregled.cast<Map<String, dynamic>>(), ja).ignore();
    if (widget.izazov) {
      // Mesto na današnjoj listi; rezultat se upisuje na kraju partije.
      _izazov = Future.delayed(const Duration(milliseconds: 600), Api.i.izazovTop).then((r) {
        Obavestenja.i.zakazi(odigranDan: r['dan'] as String?);
        return r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final igraci = _igraci(widget.s).where((i) => i['uIgri'] == true).toList()
      ..sort((a, b) => (b['poeni'] as int).compareTo(a['poeni'] as int));
    final viseIgraca = igraci.length > 1;
    final timovi = (widget.s['timovi'] as List?)?.cast<Map<String, dynamic>>();
    final mene = igraci.where((i) => i['id'] == Api.i.nalog?.id).firstOrNull;
    final nove = ((mene?['noveZnacke'] as List?) ?? const []).cast<String>();
    String? pobednikTimova;
    if (timovi != null && timovi.every((x) => (x['igraca'] as int) > 0)) {
      final a = (timovi[0]['prosek'] as num), b = (timovi[1]['prosek'] as num);
      pobednikTimova = a == b ? 'Nerešeno!' : 'Pobedili su ${a > b ? 'Plavi' : 'Crveni'}!';
    }
    final duel = (widget.s['senka'] as Map?)?['duel'] == true;
    final pobeda =
        duel && mene != null && igraci.every((i) => i == mene || (i['poeni'] as int) < (mene['poeni'] as int));
    // "Pregled pitanja" i "Početna" stoje ispod liste, uvek vidljivi, i kad lista ne stane na ekran.
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              _listaKraja(context, t, igraci, viseIgraca, timovi, pobednikTimova, nove),
              if (viseIgraca && !_konfeteGotove && (!duel || pobeda))
                Positioned.fill(child: Konfete(boje: [t.istaknut, t.primarna, t.tacno, const Color(0xFFE5484D)])),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 10), child: _dugmiciKraja(context)),
      ],
    );
  }

  Widget _dugmiciKraja(BuildContext context) {
    return Row(
      children: [
        if (widget.s['pregled'] is List && (widget.s['pregled'] as List).isNotEmpty) ...[
          Expanded(
            child: TemaDugme(
              poravnanje: MainAxisAlignment.center,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PregledEkran(pregled: (widget.s['pregled'] as List).cast<Map<String, dynamic>>()),
                ),
              ),
              child: const Text('Pregled pitanja', textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: TemaDugme(
            poravnanje: MainAxisAlignment.center,
            onTap: () => Navigator.of(context).pop(),
            child: const Text('Početna'),
          ),
        ),
      ],
    );
  }

  bool _konfeteGotove = false;

  /// Moj snimak ove partije (id), za duel; samo igra sam i brza igra.
  int? get _mojSnimak => (widget.s['snimci'] as Map?)?[Api.i.nalog?.id] as int?;

  Future<void> _podeliIzazov(BuildContext context, Map<String, dynamic> mene) async {
    String? link;
    try {
      link = await Api.i.licniLink().timeout(const Duration(seconds: 4));
    } catch (_) {
      // Deli se i bez linka.
    }
    if (!context.mounted) return;
    await podeliTekst(
      context,
      tekstIzazova(
        (widget.s['pregled'] as List).cast<Map<String, dynamic>>(),
        Api.i.nalog!.id,
        mene['poeni'] as int,
        DateTime.now(),
        link: link,
      ),
    );
  }

  Widget _listaKraja(
    BuildContext context,
    KvizTema t,
    List<Map<String, dynamic>> igraci,
    bool viseIgraca,
    List<Map<String, dynamic>>? timovi,
    String? pobednikTimova,
    List<String> nove,
  ) {
    // Mesto sa izjednačenjem: isto poena, isto mesto.
    final mesta = <int>[];
    for (final (r, i) in igraci.indexed) {
      mesta.add(r > 0 && i['poeni'] == igraci[r - 1]['poeni'] ? mesta[r - 1] : r + 1);
    }
    final prvi = [
      for (final (r, i) in igraci.indexed)
        if (mesta[r] == 1) i,
    ];
    final nereseno = viseIgraca && timovi == null && prvi.length > 1;
    final mene = igraci.where((i) => i['id'] == Api.i.nalog?.id).firstOrNull;
    final ukupnoPitanja = (widget.s['pitanje'] as Map?)?['ukupno'];
    // Duel sa prijateljem: veliki rezultat jedan naspram drugog umesto postolja.
    final duel = (widget.s['senka'] as Map?)?['duel'] == true && mene != null && igraci.length == 2;
    final protivnik = duel ? igraci.firstWhere((i) => i != mene) : null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DokSiIgrao(onUdji: Push.i.uSobu),
        const SizedBox(height: 8),
        if (duel)
          DuelRezultat(ja: mene, on: protivnik!, ukupno: ukupnoPitanja as int?)
        else
          Text(
            nereseno ? 'Nerešeno!' : 'Partija završena!',
            style: t.naslov(velicina: 34, boja: t.logoBoja, senke: t.logoSenke),
            textAlign: TextAlign.center,
          ),
        if (pobednikTimova != null) ...[
          Text(
            pobednikTimova,
            style: t.naslov(velicina: 22, tezina: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          TimoviTraka(timovi: timovi!, velika: true),
        ],
        if (nove.isNotEmpty)
          Card(
            color: t.primarna,
            margin: const EdgeInsets.symmetric(vertical: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text(
                    nove.length == 1 ? 'Nova značka!' : 'Nove značke!',
                    style: t.naslov(velicina: 17, boja: t.naPrimarnoj, tezina: FontWeight.w800),
                  ),
                  for (final z in nove)
                    Text(
                      '${znacke[z]?.$1 ?? '🏅'}  ${znacke[z]?.$2 ?? z}',
                      style: t.tekstStil(velicina: 16, boja: t.naPrimarnoj),
                    ),
                ],
              ),
            ),
          ),
        if (igraci.isNotEmpty && viseIgraca && timovi == null && !duel)
          Text(
            nereseno
                ? (prvi.length == 2
                      ? '${prvi[0]['ime']} i ${prvi[1]['ime']} dele prvo mesto'
                      : '${prvi.length} igrača dele prvo mesto')
                : 'Pobednik: ${igraci.first['avatar']} ${igraci.first['ime']}',
            style: t.naslov(velicina: 18, tezina: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
        if (!viseIgraca && igraci.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            '${igraci.first['poeni']} poena',
            style: t.naslov(velicina: 32, boja: t.istaknut),
            textAlign: TextAlign.center,
          ),
          Text(
            '${igraci.first['tacnih']} tačnih od ${(widget.s['pitanje'] as Map?)?['ukupno'] ?? (widget.s['opcije'] as Map?)?['brojPitanja'] ?? ''}'
                .trim(),
            style: t.tekstStil(velicina: 15),
            textAlign: TextAlign.center,
          ),
        ],
        if (_izazov != null)
          FutureBuilder(
            future: _izazov,
            builder: (context, snap) {
              final mesto = (snap.data?['ja'] as Map?)?['mesto'];
              final niz = (snap.data?['niz'] as Map?)?['niz'] as int? ?? 0;
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: [
                    Text(
                      mesto == null ? ' ' : 'Danas si $mesto. na listi izazova',
                      style: t.naslov(velicina: 17, tezina: FontWeight.w700),
                      textAlign: TextAlign.center,
                    ),
                    if (niz > 0)
                      Text(
                        niz == 1 ? '🔥 Počeo si niz! Igraj i sutra.' : '🔥 Niz: $niz dana zaredom',
                        style: t.naslov(velicina: 16, boja: t.istaknut, tezina: FontWeight.w800),
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              );
            },
          ),
        if (viseIgraca && !duel)
          Postolje(igraci: igraci.take(3).toList(), mesta: mesta.take(3).toList(), poeni: 'poeni'),
        if (viseIgraca && mene != null && !duel) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _Plocica(
                  vrednost: '🎯 ${mene['tacnih']}${ukupnoPitanja != null ? '/$ukupnoPitanja' : ''}',
                  opis: 'tvojih tačnih',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Plocica(vrednost: '⚡ ${mene['najbrzih'] ?? 0}×', opis: 'bio si najbrži'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        for (final (r, i) in igraci.indexed)
          if (!viseIgraca || r >= 3)
            RedPoretka(
              mesto: mesta[r],
              avatar: i['avatar'] as String,
              ime: i['ime'] as String,
              poeni: i['poeni'] as int,
              ja: i['id'] == Api.i.nalog?.id,
              ispod: [
                '🎯 ${i['tacnih']}${ukupnoPitanja != null ? '/$ukupnoPitanja' : ''} tačnih',
                if ((i['najbrzih'] as int? ?? 0) > 0) '⚡ ${i['najbrzih']}× najbrži',
              ].join('  ·  '),
              bojaTima: timovi != null ? _bojaTima(i['tim'] as int? ?? 0) : null,
            ),
        // Brza igra sa nepoznatima: zahtev za prijateljstvo (dodir na igrača).
        if (widget.s['nasumicna'] == true && widget.s['senka'] == null && igraci.length > 1) ...[
          const SizedBox(height: 12),
          const Text(
            'Dopao ti se neko? Dodirni ga i pošalji zahtev za prijateljstvo. '
            'Naći ćeš ih i kasnije u Prijatelji → Nedavni igrači (7 dana).',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final i in igraci.where((i) => i['id'] != Api.i.nalog?.id && i['senka'] != true))
                ActionChip(
                  avatar: Text(i['avatar'] as String),
                  label: Text(i['ime'] as String),
                  onPressed: () => meniIgraca(context, i, zahtevIzSobe: widget.s['kod'] as String),
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        // Dnevni izazov: rezultat kao kvadratići (ne otkriva pitanja), uz moj lični link.
        if (widget.izazov && mene != null && widget.s['pregled'] is List) ...[
          TemaDugme(
            glavno: true,
            poravnanje: MainAxisAlignment.center,
            onTap: () => _podeliIzazov(context, mene),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(Icons.share), SizedBox(width: 8), Text('Podeli rezultat')],
            ),
          ),
          const SizedBox(height: 10),
        ],
        // "Izazovi prijatelje": prijatelji igraju ista pitanja protiv mog rezultata, kad im odgovara.
        if (_mojSnimak != null && mene != null) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.zaobljenje + 2),
              border: Border.all(color: t.primarna, width: 1.5),
              color: t.povrsina2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Može li neko bolje?', style: t.naslov(velicina: 17, tezina: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                  'Izazovi prijatelje na ista pitanja. Ne morate da igrate u isto vreme.',
                  style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .8)),
                ),
                const SizedBox(height: 10),
                TemaDugme(
                  key: const Key('izazovi-prijatelje'),
                  glavno: true,
                  poravnanje: MainAxisAlignment.center,
                  onTap: () => izazoviPrijatelje(context, _mojSnimak!, mene['poeni'] as int),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Text('⚔️'), SizedBox(width: 8), Text('Izazovi prijatelje')],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (widget.izazov)
          Text('Sledeći izazov stiže u ponoć.', textAlign: TextAlign.center, style: t.tekstStil(velicina: 14))
        else if (duel)
          TemaDugme(
            key: const Key('duel-revans'),
            glavno: true,
            poravnanje: MainAxisAlignment.center,
            onTap: () => _revans(context),
            child: const Text('Izazovi na revanš'),
          )
        else if (widget.s['senka'] != null)
          TemaDugme(
            glavno: true,
            poravnanje: MainAxisAlignment.center,
            onTap: () => _novaSenka(context),
            child: const Text('Igraj protiv novog snimka'),
          )
        else if (!widget.solo && imaGlasanje(widget.s))
          RevansGlasanje(s: widget.s, soba: widget.soba, moderator: widget.moderator)
        else if (widget.moderator || widget.s['nasumicna'] == true)
          TemaDugme(
            glavno: _mojSnimak == null,
            poravnanje: MainAxisAlignment.center,
            onTap: () => widget.soba.posalji(widget.solo ? {'t': 'pokreni'} : {'t': 'ponovo'}),
            child: Text(widget.solo ? 'Igraj ponovo' : 'Revanš'),
          )
        else
          Text(
            'Kad moderator pokrene revanš, prelaziš u novu sobu sam.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 14),
          ),
        if (!widget.solo && !widget.izazov && widget.s['senka'] == null) ...[
          const SizedBox(height: 12),
          ReakcijeTraka(soba: widget.soba),
        ],
      ],
    );
  }
}

/// Mala pločica sa jednim podatkom (kraj partije).
class _Plocica extends StatelessWidget {
  const _Plocica({required this.vrednost, required this.opis});
  final String vrednost, opis;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: t.povrsina2,
        borderRadius: BorderRadius.circular(max(0, t.zaobljenje - 2)),
        border: t.ivica != null && t.debljinaIvice > 0 ? Border.all(color: t.ivica!, width: 1) : null,
      ),
      child: Column(
        children: [
          Text(vrednost, style: t.naslov(velicina: 18, tezina: FontWeight.w800)),
          Text(
            opis,
            style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .75)),
          ),
        ],
      ),
    );
  }
}

/// Postolje za prva tri mesta (kraj partije i top lista). Isto poena, isto mesto i ista boja.
class Postolje extends StatelessWidget {
  const Postolje({super.key, required this.igraci, required this.mesta, required this.poeni});
  final List<Map<String, dynamic>> igraci;
  final List<int> mesta;

  /// Ključ za broj ispod imena ('poeni', 'ukupno', 'prosek').
  final String poeni;

  static const _medalje = {1: '🥇', 2: '🥈', 3: '🥉'};

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    Widget stub(int r) {
      final i = igraci[r];
      final mesto = mesta[r];
      final zlatno = mesto == 1;
      // Visina = sadržaj + stepenik, pa se broj ne preliva ni uz veća slova na telefonu.
      final stepenik = switch (mesto) {
        1 => 42.0,
        2 => 16.0,
        _ => 0.0,
      };
      return Flexible(
        child: Container(
          width: 104,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
          decoration: BoxDecoration(
            color: zlatno ? t.primarna : t.povrsina,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(min(t.zaobljenje, 14)),
              bottom: const Radius.circular(4),
            ),
            border: t.ivica != null && t.debljinaIvice > 0 ? Border.all(color: t.ivica!, width: t.debljinaIvice) : null,
            boxShadow: zlatno ? t.senkaPrimarna : t.senka,
          ),
          child: DefaultTextStyle.merge(
            style: t.tekstStil(velicina: 13, boja: zlatno ? t.naPrimarnoj : t.naPovrsini, tezina: FontWeight.w800),
            textAlign: TextAlign.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_medalje[mesto] ?? '$mesto.', style: const TextStyle(fontSize: 20)),
                Text(i['avatar'], style: const TextStyle(fontSize: 26)),
                Text(i['ime'], maxLines: 1, overflow: TextOverflow.ellipsis),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${i[poeni] ?? ''}',
                    maxLines: 1,
                    style: t.naslov(velicina: 17, boja: zlatno ? t.naPrimarnoj : t.naPovrsini, tezina: FontWeight.w800),
                  ),
                ),
                SizedBox(height: stepenik),
              ],
            ),
          ),
        ),
      );
    }

    // Prvi u sredini, drugi levo, treći desno; kad ih je dvoje, postolje ostaje centrirano.
    final red = switch (igraci.length) {
      1 => [0],
      2 => [1, 0],
      _ => [1, 0, 2],
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [for (final r in red) stub(r)],
      ),
    );
  }
}

/// Dugmići za reakcije koje vide svi u sobi.
class ReakcijeTraka extends StatelessWidget {
  const ReakcijeTraka({super.key, required this.soba});
  final Soba soba;
  static const emodziji = ['👏', '😂', '😮', '🔥', '😅', '👍'];

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final e in emodziji)
          InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              Zvuk.i.klik();
              soba.posalji({'t': 'reakcija', 'e': e});
            },
            child: Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: t.povrsina2, shape: BoxShape.circle),
              child: Text(e, style: const TextStyle(fontSize: 22)),
            ),
          ),
      ],
    );
  }
}

class _Reakcija {
  _Reakcija(this.id, this.e, this.ime);
  final int id;
  final String e;
  final String ime;
}

/// Reakcija koja se podigne i nestane.
class _LetecaReakcija extends StatelessWidget {
  const _LetecaReakcija({super.key, required this.r});
  final _Reakcija r;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 2500),
      builder: (context, v, child) => Opacity(
        opacity: v < .75 ? 1 : (1 - v) * 4,
        child: Transform.translate(offset: Offset(0, -60 * v), child: child),
      ),
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: t.panel.withValues(alpha: .92), borderRadius: BorderRadius.circular(20)),
        child: Text('${r.e}  ${r.ime}', style: t.tekstStil(velicina: 15)),
      ),
    );
  }
}

/// Kratka poruka posle otkrivanja odgovora ("Preuzimaš vođstvo!").
class Trenutak {
  const Trenutak(this.emodzi, this.tekst, {this.vodstvo = false});
  final String emodzi, tekst;

  /// Ja sam upravo preuzeo vođstvo (pušta se fanfara).
  final bool vodstvo;
}

/// Šta je posebno u ovom otkrivanju, iz moje perspektive. Samo kad igra bar dvoje.
Trenutak? trenutakOtkrivanja(Map<String, dynamic> s, String ja) {
  final p = s['pitanje'] as Map<String, dynamic>?;
  if (p == null) return null;
  final igraci = _igraci(s).where((i) => i['uIgri'] == true).toList();
  if (igraci.length < 2) return null;
  final delta = ((p['poeni'] as Map?) ?? const {}).cast<String, int>();
  final odgovori = ((p['odgovori'] as Map?) ?? const {}).cast<String, dynamic>();
  final tacni = [
    for (final i in igraci)
      if (odgovori[i['id']] != null && odgovori[i['id']] == p['tacan']) i['id'] as String,
  ];
  int posle(Map<String, dynamic> i) => i['poeni'] as int;
  int pre(Map<String, dynamic> i) => posle(i) - (delta[i['id']] ?? 0);
  final maxPosle = igraci.map(posle).reduce(max);
  final maxPre = igraci.map(pre).reduce(max);
  final vodePosle = igraci.where((i) => posle(i) == maxPosle).toList();
  final vodePre = igraci.where((i) => pre(i) == maxPre).toList();
  final samVodimPosle = vodePosle.length == 1 && vodePosle.first['id'] == ja;
  final samVodioPre = vodePre.length == 1 && vodePre.first['id'] == ja;
  final jedini = tacni.length == 1 && tacni.first == ja;
  final mene = igraci.where((i) => i['id'] == ja).firstOrNull;
  final poslednje = (p['n'] as int? ?? 0) + 1 >= (p['ukupno'] as int? ?? 0);

  if (mene != null && samVodimPosle && !samVodioPre && maxPosle > 0) {
    return Trenutak('👑', jedini ? 'Jedini si znao i preuzimaš vođstvo!' : 'Preuzimaš vođstvo!', vodstvo: true);
  }
  if (jedini) return const Trenutak('🧠', 'Jedini si znao!');
  if (tacni.isEmpty && odgovori.isNotEmpty) return const Trenutak('😅', 'Svi ste pogrešili');
  if (vodePosle.length == 1 &&
      vodePosle.first['id'] != ja &&
      !(vodePre.length == 1 && vodePre.first['id'] == vodePosle.first['id'])) {
    final v = vodePosle.first;
    return Trenutak(v['avatar'] as String, '${v['ime']} preuzima vođstvo');
  }
  if (mene != null && !poslednje && !vodePosle.contains(mene)) {
    final fali = maxPosle - posle(mene);
    final ranije = maxPre - pre(mene);
    if (fali > 0 && fali <= 10 && fali < ranije) {
      return Trenutak('🎯', fali == 1 ? 'Samo 1 poen do prvog mesta!' : 'Samo $fali poena do prvog mesta!');
    }
  }
  return null;
}

/// Poruka trenutka koja iskoči na vrhu ekrana i nestane.
class TrenutakTraka extends StatelessWidget {
  const TrenutakTraka({super.key, required this.tr});
  final Trenutak tr;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 2600),
      builder: (context, v, child) {
        final ulaz = Curves.elasticOut.transform((v * 4).clamp(0, 1));
        final izlaz = v < .85 ? 1.0 : (1 - v) / .15;
        return Opacity(
          opacity: izlaz.clamp(0, 1),
          child: Transform.scale(scale: .6 + .4 * ulaz, child: child),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: tr.vodstvo ? t.istaknut : t.primarna,
          borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: .25), blurRadius: 18, offset: const Offset(0, 6)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr.emodzi, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                tr.tekst,
                textAlign: TextAlign.center,
                style: t.naslov(
                  velicina: 17,
                  tezina: FontWeight.w800,
                  boja: tr.vodstvo ? Colors.black87 : t.naPrimarnoj,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kraj duela: ishod krupno, dva rezultata jedan naspram drugog (brojevi rastu od nule), razlika ispod.
class DuelRezultat extends StatefulWidget {
  const DuelRezultat({super.key, required this.ja, required this.on, this.ukupno});
  final Map<String, dynamic> ja;
  final Map<String, dynamic> on;
  final int? ukupno;

  @override
  State<DuelRezultat> createState() => _DuelRezultatState();
}

class _DuelRezultatState extends State<DuelRezultat> {
  @override
  void initState() {
    super.initState();
    final razlika = (widget.ja['poeni'] as int) - (widget.on['poeni'] as int);
    Future.delayed(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      razlika > 0 ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final moji = widget.ja['poeni'] as int, njegovi = widget.on['poeni'] as int;
    final razlika = moji - njegovi;
    final ishod = razlika > 0
        ? 'Pobeda!'
        : razlika < 0
        ? 'Poraz'
        : 'Nerešeno!';
    final ispod = razlika == 0
        ? 'Izjednačeni ste. Ko će u revanšu?'
        : razlika > 0
        ? 'Razlika: ${_poena(razlika)} u tvoju korist!'
        : 'Razlika: ${_poena(-razlika)} za ${widget.on['ime']}.';
    Widget strana(Map<String, dynamic> i, String ime, bool pobednik) => Expanded(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1000),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Column(
          children: [
            Transform.scale(
              scale: pobednik ? 1 + .18 * v : 1,
              child: Container(
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.povrsina2,
                  border: Border.all(color: pobednik ? t.istaknut : t.tekst.withValues(alpha: .3), width: 3),
                  boxShadow: pobednik
                      ? [BoxShadow(color: t.istaknut.withValues(alpha: .45 * v), blurRadius: 24)]
                      : null,
                ),
                child: Text('${i['avatar']}', style: const TextStyle(fontSize: 40)),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              ime,
              style: t.naslov(velicina: 17, tezina: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${((i['poeni'] as int) * v).round()}',
              style: t.naslov(velicina: 48, boja: pobednik ? t.istaknut : t.tekst),
            ),
            Text(
              '🎯 ${i['tacnih']}${widget.ukupno != null ? '/${widget.ukupno}' : ''} tačnih',
              style: t.tekstStil(velicina: 14, boja: t.tekst.withValues(alpha: .8)),
            ),
          ],
        ),
      ),
    );
    return Column(
      key: const Key('duel-rezultat'),
      children: [
        Text(
          'DUEL ZAVRŠEN',
          style: t.tekstStil(velicina: 13, boja: t.istaknut, tezina: FontWeight.w900).copyWith(letterSpacing: 2),
        ),
        Text(
          ishod,
          style: t.naslov(velicina: 46, boja: t.logoBoja, senke: t.logoSenke),
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            strana(widget.ja, 'Ti', razlika >= 0 && razlika != 0),
            Padding(
              padding: const EdgeInsets.only(top: 26),
              child: Text(':', style: t.naslov(velicina: 30, boja: t.tekst.withValues(alpha: .6))),
            ),
            strana(widget.on, '${widget.on['ime']}', razlika < 0),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          ispod,
          textAlign: TextAlign.center,
          style: t.naslov(velicina: 17, tezina: FontWeight.w700),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}

String _poena(int n) => n % 10 == 1 && n % 100 != 11 ? '$n poen' : '$n poena';

/// Gore desno: moji poeni i mesto.
class MojiPoeni extends StatelessWidget {
  const MojiPoeni({super.key, required this.s, this.dupli = false});
  final Map<String, dynamic> s;
  final bool dupli;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final svi = _igraci(s).where((i) => i['uIgri'] == true).toList()
      ..sort((a, b) => (b['poeni'] as int).compareTo(a['poeni'] as int));
    final ja = svi.where((i) => i['id'] == Api.i.nalog?.id).firstOrNull;
    if (ja == null) return const SizedBox.shrink();
    final mesto = 1 + svi.where((i) => (i['poeni'] as int) > (ja['poeni'] as int)).length;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
      decoration: BoxDecoration(
        color: t.povrsina,
        borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999),
        border: Border.all(color: t.primarna, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${ja['poeni']}${dupli ? ' ×2' : ''}',
            style: t.naslov(velicina: 18, boja: t.istaknut, tezina: FontWeight.w900),
          ),
          Text(
            svi.length > 1 ? '$mesto. od ${svi.length}' : 'poena',
            style: t.tekstStil(velicina: 11, tezina: FontWeight.w700, boja: t.naPovrsini.withValues(alpha: .8)),
          ),
        ],
      ),
    );
  }
}

/// Ispod tajmera: svi igrači u jednom redu (vodeći levo), ja istaknut; posle otkrivanja +/- poeni.
class TrakaPoena extends StatelessWidget {
  const TrakaPoena({super.key, required this.s, this.poeni});
  final Map<String, dynamic> s;
  final Map<String, int>? poeni;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final svi = _igraci(s).where((i) => i['uIgri'] == true).toList()
      ..sort((a, b) => (b['poeni'] as int).compareTo(a['poeni'] as int));
    final ja = Api.i.nalog?.id;
    final dupli = ((s['dupli'] as List?) ?? const []).toSet();
    // Red sa skrolovanjem bez stalne visine: krupna slova (podešavanje telefona) ne seku brojeve.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final (r, i) in svi.indexed) _clan(t, r, i, ja, dupli)],
      ),
    );
  }

  Widget _clan(KvizTema t, int r, Map<String, dynamic> i, String? ja, Set<dynamic> dupli) {
    final moj = i['id'] == ja;
    final d = poeni?[i['id']];
    // Bez veze (poziv, tunel): prigušen, sa znakom, da ostali znaju zašto ne odgovara.
    final bezVeze = !moj && i['povezan'] == false;
    return Opacity(
      key: Key('clan-${i['id']}'),
      opacity: bezVeze ? .45 : 1,
      child: _clanOkvir(t, i, moj, d, dupli, bezVeze),
    );
  }

  Widget _clanOkvir(KvizTema t, Map<String, dynamic> i, bool moj, int? d, Set<dynamic> dupli, bool bezVeze) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      decoration: BoxDecoration(
        color: moj ? Color.alphaBlend(t.primarna.withValues(alpha: .18), t.povrsina) : t.povrsina,
        borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 14),
        border: Border.all(color: moj ? t.primarna : (t.ivica ?? Colors.transparent), width: moj ? 2 : 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Text(i['avatar'] as String, style: const TextStyle(fontSize: 24)),
              if (poeni == null && i['odgovorio'] == true)
                Positioned(right: -4, bottom: -2, child: Icon(Icons.check_circle, size: 14, color: t.tacno)),
              if (bezVeze && !(poeni == null && i['odgovorio'] == true))
                Positioned(right: -4, bottom: -2, child: Icon(Icons.wifi_off, size: 13, color: t.naPovrsini)),
            ],
          ),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                moj ? 'Ti' : '${i['ime']}',
                style: t.tekstStil(velicina: 11, tezina: FontWeight.w700, boja: t.naPovrsini.withValues(alpha: .8)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${i['poeni']}',
                    style: t.naslov(velicina: 16, tezina: FontWeight.w900, boja: moj ? t.istaknut : t.naPovrsini),
                  ),
                  if (dupli.contains(i['id']) && poeni == null)
                    Text(
                      ' ×2',
                      style: t.tekstStil(velicina: 11, boja: t.istaknut, tezina: FontWeight.w900),
                    ),
                  if (d != null && d != 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '${d > 0 ? '+' : ''}$d',
                        style: t.tekstStil(velicina: 12, tezina: FontWeight.w900, boja: d > 0 ? t.tacno : t.netacno),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Znak džokera: 50:50 je krug pola pun, pola prazan; ×2 je krupan tekst.
class ZnakDzokera extends StatelessWidget {
  const ZnakDzokera({super.key, required this.dupli, required this.boja, this.velicina = 22});
  final bool dupli;
  final Color boja;
  final double velicina;

  @override
  Widget build(BuildContext context) {
    if (dupli) {
      return Text(
        '×2',
        style: temaOd(context).naslov(velicina: velicina, boja: boja, tezina: FontWeight.w900).copyWith(height: 1),
      );
    }
    return CustomPaint(size: Size.square(velicina), painter: _PolaPola(boja));
  }
}

class _PolaPola extends CustomPainter {
  _PolaPola(this.boja);
  final Color boja;

  @override
  void paint(Canvas c, Size s) {
    final o = s.center(Offset.zero);
    final r = s.shortestSide / 2 - 1.5;
    c.drawCircle(
      o,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = boja,
    );
    c.drawArc(Rect.fromCircle(center: o, radius: r), pi / 2, pi, true, Paint()..color = boja);
  }

  @override
  bool shouldRepaint(_PolaPola o) => o.boja != boja;
}

const _sivo = ColorFilter.matrix([
  .33, .33, .33, 0, 0, //
  .33, .33, .33, 0, 0, //
  .33, .33, .33, 0, 0, //
  0, 0, 0, 1, 0,
]);

/// Džoker ispod odgovora: pilula u boji džokera (tirkizna 50:50, ljubičasta ×2), da se ne meša
/// sa plavim odgovorima i žutim slovima. Iskorišćen je siv, uključen ×2 svetli.
class DzokerDugme extends StatelessWidget {
  const DzokerDugme({super.key, required this.dupli, this.onTap, this.ukljuceno = false, this.iskorisceno = false});
  final bool dupli;
  final VoidCallback? onTap;
  final bool ukljuceno;
  final bool iskorisceno;

  static const _tirkizna = [Color(0xFF2FD8C5), Color(0xFF0C8FA8)];
  static const _ljubicasta = [Color(0xFFD35BFF), Color(0xFF7B2FE0)];

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final boje = dupli ? _ljubicasta : _tirkizna;
    final opis = iskorisceno
        ? 'iskorišćen'
        : ukljuceno
        ? 'uključeno!'
        : (dupli ? 'dupli poeni' : 'skloni 2 netačna');
    // Senka je na spoljnoj kutiji, a dodir unutra, da sjaj uključenog ×2 ne bude odsečen.
    Widget w = Container(
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: LinearGradient(colors: boje),
        boxShadow: [
          BoxShadow(
            color: boje[1].withValues(alpha: ukljuceno ? .9 : .4),
            blurRadius: ukljuceno ? 20 : 8,
          ),
        ],
        border: ukljuceno ? Border.all(color: Colors.white, width: 2) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  child: ZnakDzokera(dupli: dupli, boja: boje[1], velicina: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dupli ? 'Dupli' : '50:50',
                        style: t.naslov(velicina: 15, boja: Colors.white, tezina: FontWeight.w900),
                      ),
                      Text(
                        opis,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.tekstStil(
                          velicina: 11,
                          boja: Colors.white.withValues(alpha: .9),
                          tezina: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (iskorisceno) {
      w = Opacity(
        opacity: .45,
        child: ColorFiltered(colorFilter: _sivo, child: w),
      );
    }
    return w;
  }
}


/// "Nema veze, povezujem…": pojavi se tek posle kratkog prekida (da ne trepće), dok se aplikacija
/// sama ponovo povezuje. Odgovor dat u međuvremenu se šalje čim veza proradi.
class VezaTraka extends StatefulWidget {
  const VezaTraka({super.key, required this.povezan, this.kasnjenje = const Duration(milliseconds: 1500)});
  final ValueListenable<bool> povezan;
  final Duration kasnjenje;
  @override
  State<VezaTraka> createState() => _VezaTrakaState();
}

class _VezaTrakaState extends State<VezaTraka> {
  Timer? _tajmer;
  bool _prikazi = false;

  @override
  void initState() {
    super.initState();
    widget.povezan.addListener(_promena);
    _promena();
  }

  void _promena() {
    _tajmer?.cancel();
    if (widget.povezan.value) {
      if (_prikazi) setState(() => _prikazi = false);
    } else {
      _tajmer = Timer(widget.kasnjenje, () {
        if (mounted) setState(() => _prikazi = true);
      });
    }
  }

  @override
  void dispose() {
    _tajmer?.cancel();
    widget.povezan.removeListener(_promena);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: !_prikazi
            ? const SizedBox.shrink()
            : Center(
                key: const Key('nema-veze'),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: t.netacno,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 3))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Nema veze, povezujem…',
                        style: t.tekstStil(velicina: 13, tezina: FontWeight.w800, boja: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}


/// "Igraj sam": ekran se otvara odmah (sa "Pripremam pitanja…"), a soba se pravi u pozadini.
/// Ranije se čekao odgovor servera na početnom ekranu, pa je dugme delovalo kao da ne radi.
class NovaSolo extends StatefulWidget {
  const NovaSolo({super.key, this.napravi});

  /// Za testove: umesto servera.
  final Future<String> Function()? napravi;

  static Route<void> ruta() => MaterialPageRoute(builder: (_) => const NovaSolo());

  @override
  State<NovaSolo> createState() => _NovaSoloState();
}

class _NovaSoloState extends State<NovaSolo> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _napravi());
  }

  Future<void> _napravi() async {
    final nav = Navigator.of(context);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final kod = await (widget.napravi ?? () => Api.i.novaSoba(sam: true))();
      if (!mounted) return;
      // Bez animacije prelaza: isti ekran, samo stižu pitanja.
      nav.pushReplacement(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => IgraEkran(kod: kod, solo: true),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      poruke.showSnackBar(SnackBar(content: Text('$e')));
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Igraj sam',
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Pripremam pitanja…', style: t.tekstStil(velicina: 15, tezina: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// Kratak opis tačnog odgovora tokom pauze posle otkrivanja: blago uklizne odozdo.
class OpisOtkrivanja extends StatelessWidget {
  const OpisOtkrivanja({super.key, required this.opis});
  final String opis;
  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return TweenAnimationBuilder<double>(
      key: ValueKey(opis),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (c, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 12 * (1 - v)), child: child),
      ),
      child: Container(
        key: const Key('opis-otkrivanja'),
        width: double.infinity,
        margin: const EdgeInsets.only(top: 2, bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: t.panel,
          borderRadius: BorderRadius.circular(t.zaobljenje),
          border: Border.all(color: t.tekst.withValues(alpha: .08)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline, size: 20, color: t.tekst.withValues(alpha: .65)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                opis,
                style: t.tekstStil(velicina: 14, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .9)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tekst kad server zatvori vezu sa sobom (kod zatvaranja WebSocket-a i razlog koji šalje server).
String porukaZatvaranja(int? kod, String? razlog) {
  if (razlog != null && razlog.trim().isNotEmpty && (kod == 4003 || kod == 4004)) return razlog;
  return switch (kod) {
    4001 => 'Soba je istekla.',
    4004 => 'Soba ne postoji ili je istekla.',
    4003 => 'Ne možeš u ovu sobu.',
    _ => 'Ušao si u ovu sobu sa drugog uređaja.',
  };
}
