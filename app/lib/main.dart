import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'azuriranje.dart';
import 'ekrani/dueli.dart';
import 'ekrani/igra.dart';
import 'ekrani/podesavanja.dart';
import 'ekrani/pozvan.dart';
import 'ekrani/poruke.dart';
import 'ekrani/prijave.dart';
import 'ekrani/prijatelji.dart';
import 'ekrani/sacuvaj.dart';
import 'prijava.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'ekrani/profil.dart';
import 'ekrani/uvod.dart';
import 'ekrani/statistika.dart';
import 'ekrani/top.dart';
import 'moje_sobe.dart';
import 'nepoznati.dart';
import 'pozivnica.dart';
import 'push.dart';
import 'obavestenja.dart';
import 'tema.dart';
import 'tokom_igre.dart';
import 'zvuk.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Teme.i.ucitaj();
  await Zvuk.i.ucitaj();
  await Obavestenja.i.ucitaj();
  await Push.i.ucitaj();
  await Nepoznati.i.ucitaj();
  runApp(const KvizApp());
}

class KvizApp extends StatelessWidget {
  const KvizApp({super.key});

  @override
  Widget build(BuildContext context) {
    return TemaScope(
      builder: (context, t) => MaterialApp(
        title: 'Kviz opšte kulture',
        debugShowCheckedModeBanner: false,
        theme: t.themeData(),
        home: const Pokretanje(),
      ),
    );
  }
}

/// Učitava nalog; bez naloga prvo traži ime i avatar.
class Pokretanje extends StatefulWidget {
  const Pokretanje({super.key});
  @override
  State<Pokretanje> createState() => _PokretanjeState();
}

class _PokretanjeState extends State<Pokretanje> {
  late final Future<Nalog?> _nalog = Api.i.ucitajNalog();

  /// Adresa prodavnice ako je ova verzija prestara za igru.
  late final Future<String?> _azuriranje = proveriVerziju();

  @override
  void initState() {
    super.initState();
    androidAzuriranje();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Future.wait([_nalog, _azuriranje]),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return KvizEkran(
            tema: temaOd(context),
            nazad: false,
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final adresa = snap.data?[1] as String?;
        if (adresa != null) return AzurirajEkran(adresa: adresa);
        final nalog = snap.data?[0] as Nalog?;
        return nalog == null ? const ProfilEkran(prvi: true) : const PocetnaEkran();
      },
    );
  }
}

class PocetnaEkran extends StatefulWidget {
  const PocetnaEkran({super.key});
  @override
  State<PocetnaEkran> createState() => _PocetnaEkranState();
}

class _PocetnaEkranState extends State<PocetnaEkran> with WidgetsBindingObserver {
  bool _radim = false;

  /// Pozivi prijatelja u sobe (osvežava se na 3 min dok je početni ekran vidljiv, odmah kad se
  /// aplikacija vrati u prvi plan ili igrač na početni ekran, i kad stigne push poziva).
  List<Map<String, dynamic>> _pozivi = [];
  Timer? _osvezi;
  bool _uPrvomPlanu = true;

  /// Bez provere tokom igre, na drugim ekranima i u pozadini (štedi pozive baze).
  void _osveziPoziveAkoTreba() {
    if (!mounted || !_uPrvomPlanu) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _ucitajPozive();
  }

  /// Kartica "Sačuvaj napredak": dok nalog nije sačuvan, a korisnik je nije sklonio u poslednjih 7 dana.
  bool _ponudiPrijavu = false;

  Future<void> _proveriPrijavu() async {
    try {
      await Api.i.osveziNalog().timeout(const Duration(seconds: 6));
    } catch (_) {}
    if (!mounted) return;
    if (Api.i.zabrana != null) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Nalog je zabranjen'),
          content: Text(Api.i.zabrana!),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('U redu'))],
        ),
      );
      return;
    }
    if (Api.i.promeniIme) {
      final promeni = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Izaberi novo ime'),
          content: const Text(
            'Više igrača je prijavilo tvoje ime, pa je sakriveno. Izaberi novo ime da bi ga prijatelji opet videli.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Kasnije')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Promeni ime')),
          ],
        ),
      );
      if (promeni == true && mounted) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilEkran()));
        if (mounted) setState(() {});
      }
    }
    final p = await SharedPreferences.getInstance();
    final sklonjeno = DateTime.fromMillisecondsSinceEpoch(p.getInt('sacuvaj_sklonjeno') ?? 0);
    final ponudi =
        Api.i.nalog!.prijave.isEmpty &&
        DateTime.now().difference(sklonjeno) > const Duration(days: 7) &&
        await Prijava.dostupna();
    if (mounted) setState(() => _ponudiPrijavu = ponudi);
  }

  Future<void> _skloniPrijavu() async {
    setState(() => _ponudiPrijavu = false);
    final p = await SharedPreferences.getInstance();
    await p.setInt('sacuvaj_sklonjeno', DateTime.now().millisecondsSinceEpoch);
  }

  Future<void> _ucitajPozive() async {
    try {
      final r = await Future.wait([
        Api.i.pozivi().timeout(const Duration(seconds: 6)),
        Api.i.zahtevi().timeout(const Duration(seconds: 6)),
      ]);
      if (mounted) {
        setState(() {
          _pozivi = r[0];
          _zahtevi = r[1];
        });
      }
    } catch (_) {
      // Bez interneta: ostaje prethodni spisak.
    }
    await _ucitajDuele();
  }

  /// Zahtevi za prijateljstvo posle brze igre (samo avatar i nadimak).
  List<Map<String, dynamic>> _zahtevi = [];

  /// Izazovi prijatelja koji čekaju da ih odigram (kartica na vrhu početnog ekrana).
  List<Map<String, dynamic>> _dueliCekaju = [];

  Future<void> _ucitajDuele() async {
    try {
      final d = await Api.i.dueli().timeout(const Duration(seconds: 6));
      if (mounted) setState(() => _dueliCekaju = (d['cekaju'] as List).cast<Map<String, dynamic>>());
    } catch (_) {
      // Bez interneta: ostaje prethodni spisak.
    }
  }

  Future<void> _otvoriDuel({bool svi = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => svi || _dueliCekaju.isEmpty ? const DueliEkran() : DuelPozivEkran(duel: _dueliCekaju.first),
      ),
    );
    await _ucitajDuele();
  }

  Future<void> _odgovori(Map<String, dynamic> z, bool prihvati) async {
    final poruke = ScaffoldMessenger.of(context);
    setState(() => _zahtevi = _zahtevi.where((x) => x['id'] != z['id']).toList());
    try {
      final p = await Api.i.odgovoriNaZahtev(z['id'] as String, prihvati: prihvati);
      if (p != null) {
        poruke.showSnackBar(SnackBar(content: Text('${p['avatar']} ${p['ime']} je sada u tvom krugu prijatelja.')));
      }
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _brzaIgra() async {
    // Prvi put: objašnjenje, pristanak i nadimak (ne traži se pri prvom pokretanju aplikacije).
    if (!await pristaniNaBrzu(context) || !mounted) return;
    setState(() => _radim = true);
    try {
      final ishod = await nadjiProtivnike(context);
      if (!mounted || ishod == null) return;
      if (ishod.sam) {
        setState(() => _radim = false);
        await _novaIgra(solo: true);
      } else if (ishod.kod != null) {
        await _uSobu(ishod.kod!);
      }
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  /// "Pozovi prijatelja": lični link "Dodaj me u Kviz" preko Vibera, WhatsAppa...
  Future<void> _pozoviPrijatelja() async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      final link = await Api.i.licniLink();
      if (mounted) await podeliLicniLink(context, link);
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stanje) {
    _uPrvomPlanu = stanje == AppLifecycleState.resumed;
    if (stanje == AppLifecycleState.resumed) {
      _osveziPoziveAkoTreba();
      _ucitajSobe();
      // Telefon (naročito iPhone) drži aplikaciju u pozadini danima: posle ponoći dugme ne sme
      // da ostane "odigrano" od juče.
      _ucitajIzazovTiho(samoStanje: true);
    }
  }

  Future<void> _prihvatiPoziv(Map<String, dynamic> p) async {
    final kod = p['kod'] as String;
    setState(() => _pozivi = _pozivi.where((x) => x['kod'] != kod).toList());
    Api.i.skloniPoziv(kod).ignore();
    await _uSobu(kod);
  }

  void _odbijPoziv(Map<String, dynamic> p) {
    final kod = p['kod'] as String;
    setState(() => _pozivi = _pozivi.where((x) => x['kod'] != kod).toList());
    Api.i.skloniPoziv(kod).ignore();
  }

  StreamSubscription<Pozivnica>? _linkovi;

  /// Moj današnji izazov: null dok se ne učita ili ako nije igran.
  Map<String, dynamic>? _izazov;

  /// Niz dana dnevnog izazova: {niz, danas}.
  Map<String, dynamic>? _niz;

  /// Kod sobe prekinutog izazova u koju još može da se vrati (partija traje par minuta).
  String? _izazovNastavak;

  static const _kljucIzazova = 'izazov_soba';
  static const _rokNastavka = Duration(minutes: 5);

  /// Soba današnjeg izazova, ako je pokrenuta pre manje od [_rokNastavka].
  Future<String?> _sobaIzazova() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getString(_kljucIzazova)?.split('|');
    if (v == null || v.length != 2) return null;
    final kada = DateTime.fromMillisecondsSinceEpoch(int.tryParse(v[1]) ?? 0);
    return DateTime.now().difference(kada) < _rokNastavka ? v[0] : null;
  }

  /// Učitava moj današnji izazov sa servera; vraća ga (null ako danas nije igran).
  /// [samoStanje]: bez usklađivanja push ključa i podsetnika (povratak u aplikaciju, dodir dugmeta).
  Future<Map<String, dynamic>?> _ucitajIzazov({bool samoStanje = false}) async {
    final r = await Api.i.izazovTop();
    final ja = r['ja'] as Map<String, dynamic>?;
    final nastavak = ja != null && ja['zavrsen'] != true ? await _sobaIzazova() : null;
    if (mounted) {
      setState(() {
        _izazov = ja;
        _izazovNastavak = nastavak;
        _niz = r['niz'] as Map<String, dynamic>?;
      });
    }
    if (!samoStanje) {
      // Push ključ serveru (jutarnji rezultat izazova), pa podsetnici: preskače se dan kad je
      // izazov već odigran (i telefon traži dozvolu prvi put).
      await Push.i.uskladi();
      await Obavestenja.i.zakazi(odigranDan: ja != null ? r['dan'] as String? : null, traziDozvolu: true);
    }
    return ja;
  }

  /// Sobe u koje sam ulazio, sa stanjem sa servera (null dok se ne učita ili bez interneta).
  List<(MojaSoba, Map<String, dynamic>?)> _sobe = [];

  Future<void> _ucitajSobe() async {
    final lista = await MojeSobe.lista();
    final sobe = <(MojaSoba, Map<String, dynamic>?)>[];
    await Future.wait([
      for (final s in lista)
        () async {
          try {
            final p = await Api.i.pregledSobe(s.kod).timeout(const Duration(seconds: 6));
            // Istekla ili sam izašao iz nje: nema je više u spisku (završena ostaje dok je ne obrišem).
            if (p == null || p['ja'] == false) {
              await MojeSobe.zaboravi(s.kod);
              return;
            }
            sobe.add((s, p));
          } catch (_) {
            sobe.add((s, null));
          }
        }(),
    ]);
    sobe.sort((a, b) => b.$1.usao.compareTo(a.$1.usao));
    if (mounted) setState(() => _sobe = sobe);
  }

  String _opisSobe(MojaSoba s, Map<String, dynamic>? p) {
    if (p == null) return 'Soba ${s.kod}';
    final faza = switch (p['faza']) {
      'cekaonica' => 'čeka igrače',
      'igra' => 'igra u toku',
      _ => 'završena',
    };
    final n = p['igraca'] as int? ?? 0;
    return 'Soba ${s.kod} · $faza · $n ${n % 10 == 1 && n % 100 != 11 ? 'igrač' : 'igrača'}';
  }

  /// Kantica: soba nestaje samo sa ovog spiska (igrač ne izlazi iz nje na serveru).
  Future<void> _ukloniSobu(String kod) async {
    await MojeSobe.zaboravi(kod);
    if (mounted) setState(() => _sobe = _sobe.where((x) => x.$1.kod != kod).toList());
  }

  Future<void> _uSobu(String kod, {bool poLinku = false, String? od}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => IgraEkran(kod: kod, poLinku: poLinku, od: od),
      ),
    );
    _osveziPoziveAkoTreba();
    await _ucitajSobe();
  }

  Future<void> _dnevniIzazov() async {
    setState(() => _radim = true);
    // Pre odluke uvek sveže stanje sa servera: zapamćeno može biti od juče.
    Map<String, dynamic>? danas;
    try {
      danas = await _ucitajIzazov(samoStanje: true).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Bez odgovora: server svakako odbija drugi pokušaj istog dana.
      danas = null;
    }
    if (!mounted) return;
    // Prekinut pre par minuta (poziv, izlazak iz aplikacije): vraća se u istu partiju.
    final nastavak = danas != null && danas['zavrsen'] != true ? await _sobaIzazova() : null;
    if (!mounted) return;
    if (nastavak != null) {
      setState(() => _radim = false);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IgraEkran(kod: nastavak, izazov: true)));
      await _ucitajIzazovTiho();
      return;
    }
    if (danas != null) {
      setState(() => _radim = false);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TopEkran(period: 'izazov')));
      return;
    }
    try {
      final kod = await Api.i.izazov();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kljucIzazova, '$kod|${DateTime.now().millisecondsSinceEpoch}');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod, izazov: true)));
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
      await _ucitajIzazovTiho();
    }
  }

  /// Puno učitavanje izazova (i push/podsetnici); bez interneta dugme ostaje kakvo je.
  Future<void> _ucitajIzazovTiho({bool samoStanje = false}) async {
    try {
      await _ucitajIzazov(samoStanje: samoStanje);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _ucitajIzazovTiho();
    _ucitajSobe();
    _ucitajPozive();
    _proveriPrijavu();
    // Kratak uvod pri prvom pokretanju, osim ako je aplikacija otvorena linkom pozivnice:
    // tada igrač ide pravo u sobu, a uvod vidi sledeći put.
    // Pre uvoda: da li je ovaj telefon upravo instaliran preko nečije pozivnice.
    _odlozeniPoziv().then((p) async {
      if (!mounted) return;
      if (p != null && !_poLinku) {
        await _otvoriPozivnicu(p);
        return;
      }
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted && !_poLinku) UvodEkran.prviPut(context);
    });
    WidgetsBinding.instance.addObserver(this);
    _osvezi = Timer.periodic(const Duration(minutes: 3), (_) => _osveziPoziveAkoTreba());
    // Link pozivnice (Viber, WhatsApp...) vodi pravo u sobu.
    _linkovi = pozivniceIzLinkova().listen(_otvoriPozivnicu);
    // Push "zove te" / "ušao je u tvoju sobu".
    _pushSobe = Push.i.sobe.listen(_pushSoba);
    _pushZahtevi = Push.i.zahtevi.listen((_) => _ucitajPozive());
    _pushEkrani = Push.i.ekrani.listen((tip) {
      if (mounted) _otvoriEkran(tip);
    });
    Push.i.pocetno().then((p) {
      if (p != null && mounted) _pushSoba(p);
    });
  }

  /// Ekran za push ili obaveštenje: prijava, admin ili prijatelj.
  void _otvoriEkran(String tip) {
    if (tip == 'vece') {
      // "Kviz veče": dodir vodi pravo u brzu igru.
      Navigator.of(context).popUntil((r) => r.isFirst);
      _brzaIgra();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => switch (tip) {
          'admin' => const AdminPrijaveEkran(),
          'prijatelj' => const PrijateljiEkran(),
          'duel' => const DueliEkran(otvoriNovi: true),
          'dueli' => const DueliEkran(),
          _ => const MojePrijaveEkran(),
        },
      ),
    ).then((_) => _ucitajDuele());
  }

  /// Zvonce: lista obaveštenja; dodir na obaveštenje vodi u sobu ili na ekran o kom je reč.
  Future<void> _poruke() async {
    final p = await Navigator.of(context)
        .push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => const PorukeEkran()));
    if (!mounted) return;
    final podaci = (p?['podaci'] as Map?)?.cast<String, dynamic>() ?? const {};
    final tip = podaci['tip'] as String?;
    final kod = podaci['kod'];
    if ((tip == 'poziv' || tip == 'soba') && kod is String && kod.length == 6) {
      await _uSobu(kod);
    } else if (tip == 'prijava' || tip == 'admin' || tip == 'prijatelj' || tip == 'duel' || tip == 'dueli') {
      _otvoriEkran(tip!);
    } else {
      // Zahtev za prijateljstvo: odgovara se na početnom ekranu.
      _osveziPoziveAkoTreba();
    }
  }

  StreamSubscription<PushSoba>? _pushSobe;
  StreamSubscription<void>? _pushZahtevi;
  StreamSubscription<String>? _pushEkrani;

  /// Dodir na obaveštenje vodi pravo u sobu. Stiglo dok je aplikacija otvorena: na početnom ekranu
  /// dijalog "X je u sobi, otvori?", a na drugom ekranu (npr. u drugoj igri) traka sa dugmetom.
  Future<void> _pushSoba(PushSoba p) async {
    if (!mounted) return;
    if (p.tip == 'poziv') _ucitajPozive();
    if (p.dodir) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      await _uSobu(p.kod);
      return;
    }
    final pitanje = p.tip == 'soba' ? '${p.ime} je u tvojoj sobi ${p.kod}.' : '${p.ime} te zove u sobu ${p.kod}.';
    // Tokom partije bez trake preko odgovora: poziv čeka u zvoncetu i na kraju partije.
    if (TokomIgre.i.uPartiji) {
      TokomIgre.i.dodaj(Propusteno(tekst: pitanje.substring(0, pitanje.length - 1), kod: p.kod));
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(pitanje),
          action: SnackBarAction(
            label: 'Otvori',
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              _uSobu(p.kod);
            },
          ),
        ),
      );
      return;
    }
    final otvori = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(p.tip == 'soba' ? 'Neko te čeka' : 'Poziv u igru'),
        content: Text('$pitanje Hoćeš da je otvorim?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Kasnije')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Otvori')),
        ],
      ),
    );
    if (otvori == true && mounted) {
      if (p.tip == 'poziv') {
        setState(() => _pozivi = _pozivi.where((x) => x['kod'] != p.kod).toList());
        Api.i.skloniPoziv(p.kod).ignore();
      }
      await _uSobu(p.kod);
    }
  }

  /// Aplikacija je otvorena linkom pozivnice (uvod se tada ne prikazuje).
  bool _poLinku = false;

  Future<void> _otvoriPozivnicu(Pozivnica p) async {
    _poLinku = true;
    Navigator.of(context).popUntil((r) => r.isFirst);
    final poruke = ScaffoldMessenger.of(context);
    final duel = p.duel;
    if (duel != null) {
      // Duel "Pobedi moj rezultat": prvo prijateljstvo (ako link nosi lični kod), pa partija protiv snimka.
      if (p.licniOd != null) {
        try {
          await Api.i.prihvatiLink(licni: p.licniOd);
        } catch (_) {
          // Duel se igra i bez toga.
        }
      }
      try {
        final r = await Api.i.senka(duel: duel);
        if (r == null || !mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IgraEkran(kod: r.$1)));
      } on Exception catch (e) {
        poruke.showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    final licni = p.licni;
    if (licni != null) {
      // Lični link "Dodaj me u Kviz": otvaranje linka je prihvatanje.
      try {
        final n = await Api.i.prihvatiLink(licni: licni);
        if (n == null) {
          poruke.showSnackBar(const SnackBar(content: Text('Ovaj link je tvoj ili ga ta osoba više ne deli.')));
        } else {
          await _pozvan(n);
        }
      } on Exception catch (e) {
        poruke.showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    // Poziv u sobu: novi igrač često stigne tek posle instalacije, kad je partija gotova.
    Map<String, dynamic>? soba;
    var poznato = true;
    try {
      soba = await Api.i.pregledSobe(p.kod).timeout(const Duration(seconds: 6));
    } catch (_) {
      poznato = false;
    }
    final gotova = poznato && (soba == null || (soba['faza'] == 'kraj' && soba['ja'] != true));
    if (gotova) {
      if (p.licniOd != null) {
        try {
          final n = await Api.i.prihvatiLink(licni: p.licniOd);
          if (n != null) {
            await _pozvan(n, zavrsena: true);
            return;
          }
        } on Exception {
          // Pada na poruku ispod.
        }
      }
      poruke.showSnackBar(
        const SnackBar(content: Text('Ta partija je već završena. Pokreni novu igru ili pozovi prijatelje.')),
      );
      return;
    }
    await _uSobu(p.kod, poLinku: true, od: p.od);
  }

  /// "Marko te je pozvao": novi prijatelj, pa poziv u novu sobu ili igra odmah.
  Future<void> _pozvan(Map<String, dynamic> prijatelj, {bool zavrsena = false}) async {
    final izbor = await Navigator.of(context).push<IzborPozvanog>(
      MaterialPageRoute(builder: (_) => PozvanEkran(prijatelj: prijatelj, zavrsena: zavrsena)),
    );
    if (!mounted) return;
    switch (izbor) {
      case IzborPozvanog.brza:
        await _brzaIgra();
      case IzborPozvanog.sam:
        await _novaIgra(solo: true);
      case null:
        break;
    }
    await _ucitajSobe();
  }

  /// Prvo pokretanje posle instalacije: poziv otvoren u pregledaču pre instalacije (ista mreža, do 2 sata).
  Future<Pozivnica?> _odlozeniPoziv() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('odlozeni_proveren') == true) return null;
      await prefs.setBool('odlozeni_proveren', true);
      final link = await Api.i.odlozeniPoziv().timeout(const Duration(seconds: 5));
      return link == null ? null : pozivnicaIzLinka(Uri.parse(link));
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _linkovi?.cancel();
    _pushSobe?.cancel();
    _pushZahtevi?.cancel();
    _pushEkrani?.cancel();
    _osvezi?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _novaIgra({bool solo = false}) async {
    setState(() => _radim = true);
    try {
      final kod = await Api.i.novaSoba();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IgraEkran(kod: kod, solo: solo, nova: !solo),
        ),
      );
      await _ucitajSobe();
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  Future<void> _udjiKodom() async {
    final kontroler = TextEditingController();
    final kod = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Uđi u igru'),
        content: TextField(
          controller: kontroler,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          maxLength: 8,
          decoration: const InputDecoration(hintText: 'Kod sobe ili kod prijatelja'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Otkaži')),
          FilledButton(onPressed: () => Navigator.pop(c, kontroler.text), child: const Text('Uđi')),
        ],
      ),
    );
    final k = kod?.trim().toUpperCase().replaceAll(' ', '') ?? '';
    if (!mounted) return;
    // 8 znakova: lični kod prijatelja ("Dodaj me u Kviz"), 6: kod sobe.
    if (k.length == 8) return _otvoriPozivnicu(Pozivnica.licni(k));
    if (k.length != 6) return;
    await _uSobu(k);
  }

  /// Gornja traka sa ikonama; sadržaj se pomera ispod nje, a ne preko nje.
  Widget _zaglavlje(KvizTema t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Moja statistika',
          icon: Icon(Icons.bar_chart, color: t.tekst.withValues(alpha: .85)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatistikaEkran())),
        ),
        IconButton(
          tooltip: 'Kako se igra',
          icon: Icon(Icons.help_outline, color: t.tekst.withValues(alpha: .85)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UvodEkran())),
        ),
        const Spacer(),
        ValueListenableBuilder<int>(
          valueListenable: Api.i.neprocitano,
          builder: (context, n, _) => IconButton(
            tooltip: n > 0 ? 'Obaveštenja ($n nepročitano)' : 'Obaveštenja',
            icon: Badge(
              isLabelVisible: n > 0,
              label: Text(n > 9 ? '9+' : '$n'),
              child: Icon(
                n > 0 ? Icons.notifications : Icons.notifications_none,
                color: t.tekst.withValues(alpha: .85),
              ),
            ),
            onPressed: _poruke,
          ),
        ),
        IconButton(
          tooltip: 'Podešavanja',
          icon: Icon(Icons.settings, color: t.tekst.withValues(alpha: .85)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PodesavanjaEkran())),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ja = Api.i.nalog!;
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      nazad: false,
      body: Column(
        children: [
          _zaglavlje(t),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  children: [
                    const SizedBox(height: 4),
                  const LogoTeme(),
                  const SizedBox(height: 28),
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilEkran()));
                      setState(() {});
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: t.povrsina2,
                              shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
                              border: Border.all(color: t.istaknut, width: 2),
                            ),
                            child: Text(ja.avatar, style: const TextStyle(fontSize: 32)),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(ja.ime, style: t.naslov(velicina: 19, tezina: FontWeight.w700)),
                          ),
                          const SizedBox(width: 8),
                          Icon(Icons.edit, size: 18, color: t.tekst.withValues(alpha: .6)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_ponudiPrijavu)
                    SacuvajKartica(
                      skloni: _skloniPrijavu,
                      otvori: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SacuvajEkran()));
                        await _proveriPrijavu();
                      },
                    ),
                  if (_pozivi.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text('Pozivi', style: t.naslov(velicina: 15, tezina: FontWeight.w700)),
                    ),
                    for (final p in _pozivi)
                      Row(
                        children: [
                          Expanded(
                            child: VelikoDugme(
                              ikona: Icons.mail,
                              tekst: '${p['avatar']} ${p['ime']} te zove · ${p['kod']}',
                              glavno: true,
                              onTap: _radim ? null : () => _prihvatiPoziv(p),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Skloni poziv',
                            icon: const Icon(Icons.close),
                            onPressed: () => _odbijPoziv(p),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (_zahtevi.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text('Zahtevi za prijateljstvo', style: t.naslov(velicina: 15, tezina: FontWeight.w700)),
                    ),
                    for (final z in _zahtevi)
                      Row(
                        children: [
                          Expanded(
                            child: Text('${z['avatar']} ${z['ime']} iz brze igre', overflow: TextOverflow.ellipsis),
                          ),
                          TextButton(onPressed: () => _odgovori(z, false), child: const Text('Odbij')),
                          FilledButton(onPressed: () => _odgovori(z, true), child: const Text('Prihvati')),
                        ],
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (_sobe.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text('Tvoje sobe', style: t.naslov(velicina: 15, tezina: FontWeight.w700)),
                    ),
                    for (final (soba, p) in _sobe)
                      VelikoDugme(
                        ikona: p?['faza'] == 'kraj' ? Icons.emoji_events : Icons.meeting_room,
                        tekst: _opisSobe(soba, p),
                        glavno: p?['faza'] == 'igra',
                        zatamnjeno: p?['faza'] == 'kraj',
                        onTap: _radim ? null : () => _uSobu(soba.kod),
                        desno: IconButton(
                          tooltip: 'Ukloni sa spiska',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _ukloniSobu(soba.kod),
                        ),
                      ),
                    const SizedBox(height: 12),
                  ],
                  if (_dueliCekaju.isNotEmpty) ...[
                    DuelKartica(
                      duel: _dueliCekaju.first,
                      jos: _dueliCekaju.length - 1,
                      prihvati: _radim ? null : () => _otvoriDuel(),
                      svi: () => _otvoriDuel(svi: true),
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Redosled: dnevni izazov, brza igra, sa društvom, sam.
                  IzazovKartica(
                    izazov: _izazov,
                    niz: _niz?['niz'] as int? ?? 0,
                    nastavi: _izazovNastavak != null,
                    sporedno: _dueliCekaju.isNotEmpty,
                    onTap: _radim ? null : _dnevniIzazov,
                  ),
                  const SizedBox(height: 16),
                  _DugmeIgre(
                    key: const Key('brza-igra'),
                    ikona: Icons.bolt,
                    naslov: 'Brza igra',
                    opis: 'Pronađi protivnika',
                    // Jedno žuto dugme: dok dnevni izazov nije odigran, glavni je on.
                    glavno: _izazov != null && _izazovNastavak == null,
                    onTap: _radim ? null : _brzaIgra,
                  ),
                  const SizedBox(height: 10),
                  _DugmeIgre(
                    key: const Key('igraj-drustvo'),
                    ikona: Icons.groups,
                    naslov: 'Igraj sa društvom',
                    opis: 'Napravi sobu i pozovi ekipu',
                    onTap: _radim ? null : () => _novaIgra(),
                  ),
                  const SizedBox(height: 10),
                  _DugmeIgre(
                    key: const Key('igraj-sam'),
                    ikona: Icons.person,
                    naslov: 'Igraj sam',
                    opis: '10 pitanja odmah, bez čekanja',
                    onTap: _radim ? null : () => _novaIgra(solo: true),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.6,
                    children: [
                      Plocica(
                        ikona: Icons.login,
                        tekst: 'Uđi kodom',
                        ispod: 'kod sobe ili prijatelja',
                        onTap: _radim ? null : _udjiKodom,
                      ),
                      Plocica(
                        ikona: Icons.group,
                        tekst: 'Prijatelji',
                        ispod: _pozivi.isEmpty
                            ? 'pozovi ih u igru'
                            : _pozivi.length == 1
                            ? '1 poziv čeka'
                            : '${_pozivi.length} poziva čeka',
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrijateljiEkran())),
                      ),
                      Plocica(
                        key: const Key('pozovi-prijatelja'),
                        ikona: Icons.person_add_alt_1,
                        tekst: 'Pozovi u Kviz',
                        ispod: 'link za instalaciju',
                        onTap: _radim ? null : _pozoviPrijatelja,
                      ),
                      Plocica(
                        ikona: Icons.emoji_events,
                        tekst: 'Top lista',
                        ispod: _izazov?['mesto'] != null ? 'izazov: ${_izazov!['mesto']}. mesto' : null,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TopEkran())),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ),
        ],
      ),
    );
  }
}

/// "1 dan", "2 dana", "5 dana", "21 dan".
String dana(int n) => n % 10 == 1 && n % 100 != 11 ? '$n dan' : '$n dana';

/// Velika kartica dnevnog izazova na početnom ekranu: niz dana, današnji rezultat, vreme do novog.
/// Izazov prijatelja koji čeka: "Ana te izaziva!" sa dugmetom za igru, iznad dnevnog izazova.
class DuelKartica extends StatelessWidget {
  const DuelKartica({super.key, required this.duel, required this.jos, required this.prihvati, required this.svi});
  final Map<String, dynamic> duel;

  /// Koliko još izazova čeka posle ovog.
  final int jos;
  final VoidCallback? prihvati;
  final VoidCallback svi;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final slabo = t.tekst.withValues(alpha: .78);
    final pitanja = duel['pitanja'] ?? 10;
    return Container(
      key: const Key('duel-kartica'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.zaobljenje + 2),
        border: Border.all(color: t.primarna, width: 2),
        color: Color.alphaBlend(t.primarna.withValues(alpha: .14), t.povrsina2),
        boxShadow: t.senka,
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('${duel['avatar']}', style: const TextStyle(fontSize: 34)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${duel['ime']} te izaziva!',
                      style: t.naslov(velicina: 19, tezina: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '$pitanja pitanja${jos > 0 ? ' · još ${jos == 1 ? 'jedan izazov čeka' : '$jos izazova čeka'}' : ' · igraš kad ti odgovara'}',
                      style: t.tekstStil(velicina: 13, boja: slabo, tezina: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TemaDugme(
            key: const Key('duel-pocetna'),
            glavno: true,
            visina: 46,
            poravnanje: MainAxisAlignment.center,
            onTap: prihvati,
            child: const Text('Prihvati izazov'),
          ),
          TextButton(onPressed: svi, child: const Text('Svi izazovi')),
        ],
      ),
    );
  }
}

class IzazovKartica extends StatefulWidget {
  const IzazovKartica({
    super.key,
    required this.izazov,
    required this.niz,
    this.onTap,
    this.nastavi = false,
    this.sporedno = false,
  });

  /// Iznad je kartica izazova prijatelja sa svojim žutim dugmetom: ovo dugme tada nije glavno.
  final bool sporedno;

  /// Prekinut izazov u koji još može da se vrati.
  final bool nastavi;

  /// Moj današnji izazov (null ako danas nije igran).
  final Map<String, dynamic>? izazov;
  final int niz;
  final VoidCallback? onTap;

  @override
  State<IzazovKartica> createState() => _IzazovKarticaState();
}

class _IzazovKarticaState extends State<IzazovKartica> {
  Timer? _sat;

  @override
  void initState() {
    super.initState();
    // Odbrojavanje do novog izazova se osvežava svakog minuta.
    _sat = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sat?.cancel();
    super.dispose();
  }

  /// Do ponoći po beogradskom vremenu (tada server menja izazov).
  String _doNovog() {
    final sad = DateTime.now().toUtc();
    // Beograd: UTC+1 zimi, UTC+2 leti (od poslednje nedelje marta do poslednje nedelje oktobra).
    DateTime poslednjaNedelja(int godina, int mesec) {
      var d = DateTime.utc(godina, mesec + 1, 0);
      while (d.weekday != DateTime.sunday) {
        d = d.subtract(const Duration(days: 1));
      }
      return d.add(const Duration(hours: 1));
    }

    final leto = sad.isAfter(poslednjaNedelja(sad.year, 3)) && sad.isBefore(poslednjaNedelja(sad.year, 10));
    final bg = sad.add(Duration(hours: leto ? 2 : 1));
    final ponoc = DateTime.utc(bg.year, bg.month, bg.day + 1);
    final ostalo = ponoc.difference(bg);
    final h = ostalo.inHours, m = ostalo.inMinutes % 60;
    return h > 0 ? '$h h $m min' : '$m min';
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final z = widget.izazov;
    final odigran = z != null;
    final slabo = t.tekst.withValues(alpha: .78);
    final String naslov;
    final String opis;
    if (!odigran) {
      naslov = '10 pitanja, ista za sve';
      opis = 'Igra se jednom dnevno. Rezultat stiže ujutru.';
    } else if (z['zavrsen'] != true && widget.nastavi) {
      naslov = 'Izazov je prekinut';
      opis = 'Vrati se odmah, partija još traje';
    } else if (z['zavrsen'] != true) {
      naslov = 'Današnji izazov je prekinut';
      opis = 'Novi stiže za ${_doNovog()}';
    } else {
      naslov = '${z['poeni']} poena${z['mesto'] != null ? ' · ${z['mesto']}. mesto' : ''}';
      opis = 'Novi izazov stiže za ${_doNovog()}';
    }
    final r = BorderRadius.circular(t.zaobljenje + 2);
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        border: Border.all(color: t.primarna, width: 2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.alphaBlend(t.primarna.withValues(alpha: .22), t.povrsina2), t.povrsina2],
        ),
        boxShadow: t.senka,
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'DNEVNI IZAZOV',
                  style: t
                      .tekstStil(velicina: 12, boja: t.istaknut, tezina: FontWeight.w900)
                      .copyWith(letterSpacing: 2),
                ),
              ),
              if (widget.niz > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: t.povrsina,
                    borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999),
                  ),
                  child: Text(
                    '🔥 ${dana(widget.niz)} zaredom',
                    style: t.tekstStil(velicina: 12, tezina: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(naslov, style: t.naslov(velicina: 19, tezina: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(
            opis,
            style: t.tekstStil(velicina: 13, boja: slabo, tezina: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Opacity(
            opacity: widget.onTap == null ? .55 : 1,
            child: TemaDugme(
              glavno: (!odigran || widget.nastavi) && !widget.sporedno,
              visina: 46,
              poravnanje: MainAxisAlignment.center,
              onTap: widget.onTap,
              child: Text(
                widget.nastavi
                    ? 'Nastavi izazov'
                    : odigran
                    ? 'Pogledaj listu izazova'
                    : 'Igraj izazov',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kvadratna pločica početnog ekrana (Uđi kodom, Vežbaj sam, Prijatelji, Top lista).
class Plocica extends StatelessWidget {
  const Plocica({super.key, required this.ikona, required this.tekst, this.ispod, this.onTap});
  final IconData ikona;
  final String tekst;
  final String? ispod;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: TemaDugme(
        onTap: onTap,
        visina: 0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ikona, size: 24, color: t.istaknut),
            const SizedBox(height: 6),
            Text(tekst, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (ispod != null)
              Text(
                ispod!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: t.naPovrsini.withValues(alpha: .85)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Veliko dugme za način igre na početnom ekranu: ikona, naslov i jedan red objašnjenja.
class _DugmeIgre extends StatelessWidget {
  const _DugmeIgre({
    super.key,
    required this.ikona,
    required this.naslov,
    required this.opis,
    this.onTap,
    this.glavno = false,
  });
  final IconData ikona;
  final String naslov;
  final String opis;
  final VoidCallback? onTap;
  final bool glavno;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: TemaDugme(
        glavno: glavno,
        // Zlatni okvir samo za glavnu akciju; sporedni izbori su mirni (bez okvira).
        visina: 68,
        onTap: onTap,
        child: Row(
          children: [
            Icon(ikona, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(naslov, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(
                    opis,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
