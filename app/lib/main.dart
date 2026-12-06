import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'azuriranje.dart';
import 'ekrani/dueli.dart';
import 'ekrani/igra.dart';
import 'ekrani/istorija.dart';
import 'ekrani/javno_ime.dart';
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
import 'provera.dart';
import 'push.dart';
import 'obavestenja.dart';
import 'tema.dart';
import 'tokom_igre.dart';
import 'prisustvo.dart';
import 'u_kvizu.dart';
import 'zvuk.dart';
import 'reklame.dart';
import 'analitika.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Teme.i.ucitaj();
  await Zvuk.i.ucitaj();
  await Obavestenja.i.ucitaj();
  await Push.i.ucitaj();
  await Provera.i.ucitaj();
  await Analitika.i.ucitaj();
  await Nepoznati.i.ucitaj();
  await ucitajOznakuVerzije();
  // Ne čeka: baner se pojavi kad server odgovori.
  unawaited(Reklame.i.ucitaj());
  runApp(const KvizApp());
}

/// Početni ekran zna kad je na vrhu (prisustvo "u Kvizu" i poziv "traži partiju" samo tada).
final rutePosmatrac = RouteObserver<PageRoute<dynamic>>();

class KvizApp extends StatelessWidget {
  const KvizApp({super.key});

  @override
  Widget build(BuildContext context) {
    return TemaScope(
      builder: (context, t) => MaterialApp(
        title: 'Kviz opšte kulture',
        debugShowCheckedModeBanner: false,
        theme: t.themeData(),
        navigatorObservers: [rutePosmatrac],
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

class _PocetnaEkranState extends State<PocetnaEkran> with WidgetsBindingObserver, RouteAware {
  bool _radim = false;

  /// Početni ekran je na vrhu (nije otvorena igra, Podešavanja ni drugi ekran).
  bool _naVrhu = true;
  PageRoute<dynamic>? _ruta;

  /// Prisustvo dok je aplikacija u prvom planu (server zna i da li je početni ekran na vrhu).
  void _azurirajPrisustvo() {
    if (_uPrvomPlanu && Api.i.nalog != null) {
      Prisustvo.i.ukljuci(dostupan: Nepoznati.i.ukljuceno, pocetna: _naVrhu);
    } else {
      Prisustvo.i.iskljuci();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = ModalRoute.of(context);
    if (r is PageRoute<dynamic> && r != _ruta) {
      if (_ruta != null) rutePosmatrac.unsubscribe(this);
      _ruta = r;
      rutePosmatrac.subscribe(this, r);
    }
  }

  @override
  void didPush() {
    _naVrhu = true;
    _azurirajPrisustvo();
  }

  @override
  void didPopNext() {
    _naVrhu = true;
    // "Dostupan" je možda promenjen u Podešavanjima.
    setState(() {});
    _azurirajPrisustvo();
    _pitajAkoNekoTrazi();
    _pitajZaPoziv();
  }

  @override
  void didPushNext() {
    _naVrhu = false;
    _azurirajPrisustvo();
  }

  /// Poziv "X traži partiju" već prikazan ili odbijen (po zahtevu).
  final _vidjeno = <String>{};
  Timer? _cekajVrh;

  /// Neko traži partiju: pitaj samo kad je početni ekran slobodan (bez otvorenog dijaloga ili menija)
  /// i ništa se ne pokreće; inače sačekaj (proverava svake sekunde dok zahtev važi).
  void _pitajAkoNekoTrazi() {
    _cekajVrh?.cancel();
    if (!mounted || !Nepoznati.i.ukljuceno) return;
    final z = Prisustvo.i.traze.value
        .where((x) => !_vidjeno.contains(x.k) && x.preostalo > const Duration(seconds: 2))
        .lastOrNull;
    if (z == null) return;
    final slobodan = _naVrhu && _uPrvomPlanu && !_radim && (ModalRoute.of(context)?.isCurrent ?? false);
    if (!slobodan) {
      _cekajVrh = Timer(const Duration(seconds: 1), _pitajAkoNekoTrazi);
      return;
    }
    _vidjeno.add(z.k);
    nekoTrazi(context, z).then((igraj) {
      if (!mounted) return;
      if (igraj) {
        _brzaIgra();
      } else {
        _pitajAkoNekoTrazi();
      }
    });
  }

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
    var osvezeno = false;
    try {
      await Api.i.osveziNalog().timeout(const Duration(seconds: 6));
      osvezeno = true;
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
            'Više igrača je prijavilo tvoje ime, pa je zamenjeno nasumičnim. Izaberi novo ime.',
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
    } else if (osvezeno && Api.i.nalog?.javno == false && mounted) {
      // Jedno ime za sve: postojeći igrač jednom bira koje ime odsad vide svi (samo kad je server dostupan).
      await potvrdiJavnoIme(context);
      if (mounted) setState(() {});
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

  Future<void> _brzaIgra() async {
    // Prvi put: objašnjenje i pristanak (ne traži se pri prvom pokretanju aplikacije).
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState stanje) {
    _uPrvomPlanu = stanje == AppLifecycleState.resumed;
    // "inactive" (npr. povučen panel obaveštenja) ne prekida vezu; pozadina da.
    if (stanje == AppLifecycleState.resumed ||
        stanje == AppLifecycleState.paused ||
        stanje == AppLifecycleState.hidden) {
      _azurirajPrisustvo();
    }
    if (stanje == AppLifecycleState.resumed) {
      Analitika.i.otvoreno();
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
    if (!await _sobaPostoji(kod)) return;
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
    // Početni ekran znači da nalog postoji: prvo otvaranje u danu (zadržavanje igrača).
    Analitika.i.otvoreno();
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
        Analitika.i.dogadjaj('otvoreno_linkom', podaci: {'odlozeno': 1});
        await _otvoriPozivnicu(p);
        return;
      }
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted && !_poLinku) UvodEkran.prviPut(context);
    });
    WidgetsBinding.instance.addObserver(this);
    _osvezi = Timer.periodic(const Duration(minutes: 3), (_) => _osveziPoziveAkoTreba());
    // Link pozivnice (Viber, WhatsApp...) vodi pravo u sobu.
    _linkovi = pozivniceIzLinkova().listen((p) {
      Analitika.i.dogadjaj('otvoreno_linkom');
      _otvoriPozivnicu(p);
    });
    // Push "zove te" / "ušao je u tvoju sobu".
    _pushSobe = Push.i.sobe.listen(_pushSoba);
    _pushZahtevi = Push.i.zahtevi.listen((_) => _ucitajPozive());
    _pushEkrani = Push.i.ekrani.listen((tip) {
      if (mounted) _otvoriEkran(tip);
    });
    Push.i.pocetno().then((p) {
      if (p != null && mounted) _pushSoba(p);
    });
    Prisustvo.i.traze.addListener(_pitajAkoNekoTrazi);
    Prisustvo.i.broj.addListener(_promenaPrisutnih);
    _poziviUzivo = Prisustvo.i.pozivi.listen(_pozivUzivo);
    _azurirajPrisustvo();
  }

  StreamSubscription<PozivUzivo>? _poziviUzivo;

  /// Pozivi koji su stigli dok početni ekran nije bio na vrhu: pitanje kad se igrač vrati.
  final _pozivNaCekanju = <PozivUzivo>[];

  /// Prijatelj zove (stiglo preko veze dok je aplikacija otvorena). Usred partije ili na drugom
  /// ekranu poziv ostaje u "Dok si igrao" i pita se tek na početnom ekranu.
  void _pozivUzivo(PozivUzivo p) {
    if (!mounted) return;
    _ucitajPozive();
    TokomIgre.i.dodaj(Propusteno(tekst: '${p.ime} te zove u sobu ${p.kod}', avatar: p.avatar, kod: p.kod));
    _pozivNaCekanju
      ..removeWhere((x) => x.kod == p.kod)
      ..add(p);
    _pitajZaPoziv();
  }

  void _pitajZaPoziv() {
    if (!mounted || _pozivNaCekanju.isEmpty) return;
    final slobodan = _naVrhu && _uPrvomPlanu && !_radim && (ModalRoute.of(context)?.isCurrent ?? false);
    if (!slobodan || TokomIgre.i.uPartiji) return;
    final p = _pozivNaCekanju.removeLast();
    // Već prihvaćen iz "Dok si igrao" (tamo je sklonjen).
    if (!TokomIgre.i.lista.value.any((x) => x.kod == p.kod)) return _pitajZaPoziv();
    pozivDijalog(context, p).then((udji) async {
      if (!mounted) return;
      if (udji == null) return _pitajZaPoziv();
      TokomIgre.i.lista.value = TokomIgre.i.lista.value.where((x) => x.kod != p.kod).toList();
      if (udji) {
        setState(() => _pozivi = _pozivi.where((x) => x['kod'] != p.kod).toList());
        Api.i.skloniPoziv(p.kod).ignore();
        await _uSobu(p.kod);
      } else {
        Api.i.odbijPoziv(p.kod).ignore();
        _pitajZaPoziv();
      }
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
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => switch (tip) {
              'admin' => const AdminPrijaveEkran(),
              'prijatelj' || 'zahtev' => const PrijateljiEkran(),
              'duel' => const DueliEkran(otvoriNovi: true),
              'dueli' => const DueliEkran(),
              _ => const MojePrijaveEkran(),
            },
          ),
        )
        .then((r) {
          _ucitajPozive();
          if (r == 'brza') _brzaIgra();
        });
  }

  /// Ekran Prijatelji; sa njega se može krenuti i u brzu igru ("Još N igrača za brzu igru").
  void _otvoriPrijatelje() => _otvoriEkran('prijatelj');

  /// Koliko je prijatelja sada u Kvizu (na dugmetu Prijatelji). Pita server tek kad se broj
  /// prisutnih promeni, i najčešće jednom u 20 s.
  int _prijateljiTu = 0;
  DateTime _prisutniPitano = DateTime(2000);
  Timer? _prisutniTajmer;

  void _promenaPrisutnih() {
    final n = Prisustvo.i.broj.value;
    if (n == null) return;
    if (n == 0) {
      _prisutniTajmer?.cancel();
      if (_prijateljiTu != 0 && mounted) setState(() => _prijateljiTu = 0);
      return;
    }
    if (_prisutniTajmer?.isActive ?? false) return;
    final cekaj = const Duration(seconds: 20) - DateTime.now().difference(_prisutniPitano);
    _prisutniTajmer = Timer(cekaj.isNegative ? const Duration(milliseconds: 300) : cekaj, () async {
      _prisutniPitano = DateTime.now();
      try {
        final d = await Api.i.prisutni();
        final n = ((d['prijatelji'] as List?) ?? const []).length;
        if (mounted && Prisustvo.i.broj.value != null) setState(() => _prijateljiTu = n);
      } catch (_) {
        // Bez interneta: ostaje poslednji broj.
      }
    });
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
    } else if (tip == 'prijava' ||
        tip == 'admin' ||
        tip == 'prijatelj' ||
        tip == 'zahtev' ||
        tip == 'duel' ||
        tip == 'dueli') {
      // Zahtev za prijateljstvo: odgovara se na ekranu Prijatelji.
      _otvoriEkran(tip!);
    } else {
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
    // Na ekranu igre (i u čekaonici, jer partija može da krene svakog trena) bez trake na dnu:
    // ona je prekrivala odgovore. Poziv čeka u zvoncetu i na kraju partije.
    if (TokomIgre.i.uPartiji || TokomIgre.i.uIgri) {
      TokomIgre.i.dodaj(Propusteno(tekst: pitanje.substring(0, pitanje.length - 1), kod: p.kod));
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          // Traka sa dugmetom bi inače ostala dok je igrač ne skloni (novije ponašanje Fluttera).
          persist: false,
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
      MaterialPageRoute(
        builder: (_) => PozvanEkran(prijatelj: prijatelj, zavrsena: zavrsena),
      ),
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
    _cekajVrh?.cancel();
    Prisustvo.i.traze.removeListener(_pitajAkoNekoTrazi);
    Prisustvo.i.broj.removeListener(_promenaPrisutnih);
    _poziviUzivo?.cancel();
    _prisutniTajmer?.cancel();
    Prisustvo.i.iskljuci();
    rutePosmatrac.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _novaIgra({bool solo = false}) async {
    if (solo) {
      // Ekran se otvara odmah; soba i pitanja se spremaju dok se on prikazuje.
      await Navigator.of(context).push(NovaSolo.ruta());
      return;
    }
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
    // Pogrešan ili istekao kod: poruka odmah, umesto praznog ekrana sobe.
    if (!await _sobaPostoji(k)) return;
    await _uSobu(k);
  }

  /// Pre ulaska po kodu ili pozivu: da li soba još postoji (bez interneta se pokušava svejedno).
  Future<bool> _sobaPostoji(String kod) async {
    try {
      final p = await Api.i.pregledSobe(kod).timeout(const Duration(seconds: 6));
      if (p != null) return true;
    } catch (_) {
      return true;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Soba $kod ne postoji ili je istekla.')));
    }
    return false;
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
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: const Key('profil'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: () async {
                              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilEkran()));
                              setState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                              child: Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: t.povrsina2,
                                      shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
                                      border: Border.all(color: t.istaknut, width: 2),
                                    ),
                                    child: Text(ja.avatar, style: const TextStyle(fontSize: 26)),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      ja.ime,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.naslov(velicina: 17, tezina: FontWeight.w700),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, size: 22, color: t.tekst.withValues(alpha: .6)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        PrijateljiDugme(
                          uKvizu: _prijateljiTu,
                          broj: _zahtevi.length + _dueliCekaju.length,
                          onTap: _otvoriPrijatelje,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_ponudiPrijavu)
                      SacuvajKartica(
                        skloni: _skloniPrijavu,
                        otvori: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SacuvajEkran()));
                          await _proveriPrijavu();
                        },
                      ),
                    for (final p in _pozivi)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: PozivBaner(
                          poziv: p,
                          udji: _radim ? null : () => _prihvatiPoziv(p),
                          skloni: () => _odbijPoziv(p),
                        ),
                      ),
                    // Sobe u kojima se čeka ili igra; završene su skupljene u jedan red ispod dugmadi.
                    for (final (soba, p) in _sobe.where((x) => x.$2?['faza'] != 'kraj'))
                      VelikoDugme(
                        ikona: Icons.meeting_room,
                        tekst: _opisSobe(soba, p),
                        glavno: p?['faza'] == 'igra',
                        onTap: _radim ? null : () => _uSobu(soba.kod),
                        desno: IconButton(
                          tooltip: 'Ukloni sa spiska',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _ukloniSobu(soba.kod),
                        ),
                      ),
                    if (_pozivi.isNotEmpty || _sobe.any((x) => x.$2?['faza'] != 'kraj')) const SizedBox(height: 6),
                    IzazovKartica(
                      izazov: _izazov,
                      niz: _niz?['niz'] as int? ?? 0,
                      nastavi: _izazovNastavak != null,
                      onTap: _radim ? null : _dnevniIzazov,
                    ),
                    const SizedBox(height: 14),
                    _DugmeIgre(
                      key: const Key('brza-igra'),
                      ikona: Icons.bolt,
                      naslov: 'Brza igra',
                      // Jedno žuto dugme: dok dnevni izazov nije odigran, glavni je on.
                      glavno: _izazov != null && _izazovNastavak == null,
                      onTap: _radim ? null : _brzaIgra,
                    ),
                    TrakaDostupnosti(onPromena: (_) => _azurirajPrisustvo()),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _DugmeIgre(
                            key: const Key('igraj-drustvo'),
                            ikona: Icons.groups,
                            naslov: 'Sa društvom',
                            malo: true,
                            onTap: _radim ? null : () => _novaIgra(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _DugmeIgre(
                            key: const Key('igraj-sam'),
                            ikona: Icons.person,
                            naslov: 'Sam',
                            malo: true,
                            onTap: _radim ? null : () => _novaIgra(solo: true),
                          ),
                        ),
                      ],
                    ),
                    if (_sobe.any((x) => x.$2?['faza'] == 'kraj')) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: TextButton.icon(
                          key: const Key('zavrsene-sobe'),
                          onPressed: _zavrseneSobe,
                          icon: const Icon(Icons.emoji_events, size: 18),
                          label: Text('Završene sobe (${_sobe.where((x) => x.$2?['faza'] == 'kraj').length})'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // Donji red: tri okrugla dugmeta, uvek vidljiva.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  KrugDugme(
                    key: const Key('udji-kodom'),
                    ikona: const Icon(Icons.login),
                    tekst: 'Uđi kodom',
                    onTap: _radim ? null : _udjiKodom,
                  ),
                  KrugDugme(
                    key: const Key('istorija'),
                    ikona: const Icon(Icons.history),
                    tekst: 'Istorija',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IstorijaEkran())),
                  ),
                  KrugDugme(
                    key: const Key('top-lista'),
                    ikona: const Icon(Icons.emoji_events),
                    tekst: 'Top lista',
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TopEkran())),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Završene sobe (24 h): donji panel sa spiskom; dodir otvara rezultate, kantica briše sa spiska.
  Future<void> _zavrseneSobe() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, osvezi) {
          final zavrsene = _sobe.where((x) => x.$2?['faza'] == 'kraj').toList();
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('Završene sobe', textAlign: TextAlign.center, style: temaOd(c).naslov(velicina: 17)),
                ),
                for (final (soba, p) in zavrsene)
                  VelikoDugme(
                    ikona: Icons.emoji_events,
                    tekst: _opisSobe(soba, p),
                    zatamnjeno: true,
                    onTap: () {
                      Navigator.pop(c);
                      _uSobu(soba.kod);
                    },
                    desno: IconButton(
                      tooltip: 'Ukloni sa spiska',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await _ukloniSobu(soba.kod);
                        if (_sobe.every((x) => x.$2?['faza'] != 'kraj') && c.mounted) {
                          Navigator.pop(c);
                        } else {
                          osvezi(() {});
                        }
                      },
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

/// Poziv u sobu na vrhu početnog ekrana: avatar, "Ana te zove u igru", Uđi i X.
/// Dugme Prijatelji u redu profila: zelena tačka i "N u Kvizu" kad su prijatelji tu,
/// crvena značka za zahteve za prijateljstvo i duele koji čekaju.
class PrijateljiDugme extends StatelessWidget {
  const PrijateljiDugme({super.key, required this.uKvizu, required this.broj, required this.onTap});
  final int uKvizu;
  final int broj;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Badge(
      isLabelVisible: broj > 0,
      backgroundColor: const Color(0xFFE2463F),
      textColor: Colors.white,
      label: Text(broj > 9 ? '9+' : '$broj'),
      offset: const Offset(-4, -2),
      child: Material(
        color: t.povrsina,
        shape: StadiumBorder(side: BorderSide(color: t.istaknut.withValues(alpha: .7), width: 1.5)),
        child: InkWell(
          key: const Key('prijatelji'),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.group, color: t.istaknut, size: 24),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Prijatelji',
                        style: t.tekstStil(velicina: 14.5, boja: t.naPovrsini, tezina: FontWeight.w800),
                      ),
                      if (uKvizu > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: t.tacno,
                                shape: BoxShape.circle,
                                boxShadow: [BoxShadow(color: t.tacno, blurRadius: 5)],
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '$uKvizu u Kvizu',
                              style: t.tekstStil(
                                velicina: 12,
                                tezina: FontWeight.w700,
                                boja: t.naPovrsini.withValues(alpha: .8),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PozivBaner extends StatelessWidget {
  const PozivBaner({super.key, required this.poziv, required this.udji, required this.skloni});
  final Map<String, dynamic> poziv;
  final VoidCallback? udji;
  final VoidCallback skloni;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.zaobljenje + 2),
        border: Border.all(color: t.primarna, width: 1.5),
        gradient: LinearGradient(
          colors: [Color.alphaBlend(t.primarna.withValues(alpha: .2), t.povrsina2), t.povrsina2],
        ),
      ),
      child: Row(
        children: [
          Text(poziv['avatar'] as String? ?? '', style: const TextStyle(fontSize: 30)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${poziv['ime']} te zove u igru',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.naslov(velicina: 15, tezina: FontWeight.w800),
                ),
                Text(
                  'Soba ${poziv['kod']}',
                  style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: udji,
            style: FilledButton.styleFrom(
              backgroundColor: t.primarna,
              foregroundColor: t.naPrimarnoj,
              minimumSize: const Size(64, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
            child: const Text('Uđi'),
          ),
          IconButton(tooltip: 'Skloni poziv', icon: const Icon(Icons.close, size: 20), onPressed: skloni),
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
      opis = 'Jednom dnevno. Rezultat stiže ujutru.';
    } else if (z['zavrsen'] != true && widget.nastavi) {
      naslov = 'Izazov je prekinut';
      opis = 'Vrati se odmah, partija još traje';
    } else if (z['zavrsen'] != true) {
      naslov = 'Današnji izazov je prekinut';
      opis = 'Novi stiže za ${_doNovog()}';
    } else {
      naslov = '${z['poeni']} poena${z['mesto'] != null ? ' · ${z['mesto']}. mesto' : ''}';
      opis = 'Novi za ${_doNovog()}';
    }
    final r = BorderRadius.circular(t.zaobljenje + 2);
    // Odigran izazov: cela kartica vodi na listu izazova (strelica desno), bez posebnog dugmeta.
    final samoKartica = odigran && !widget.nastavi;
    final kartica = Container(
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
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'DNEVNI IZAZOV',
                      style: t
                          .tekstStil(velicina: 12, boja: t.istaknut, tezina: FontWeight.w900)
                          .copyWith(letterSpacing: 2),
                    ),
                    if (widget.niz > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: t.povrsina,
                          borderRadius: BorderRadius.circular(t.zaobljenje == 0 ? 0 : 999),
                        ),
                        child: Text(
                          '🔥 ${widget.niz}',
                          semanticsLabel: '${dana(widget.niz)} zaredom',
                          style: t.tekstStil(velicina: 12, tezina: FontWeight.w800),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(naslov, style: t.naslov(velicina: 19, tezina: FontWeight.w800)),
                Text(
                  opis,
                  style: t.tekstStil(velicina: 13, boja: slabo, tezina: FontWeight.w600),
                ),
                if (!samoKartica) ...[
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: widget.onTap == null ? .55 : 1,
                    child: TemaDugme(
                      glavno: !widget.sporedno,
                      visina: 46,
                      poravnanje: MainAxisAlignment.center,
                      onTap: widget.onTap,
                      child: Text(widget.nastavi ? 'Nastavi izazov' : 'Igraj izazov'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (samoKartica) Icon(Icons.chevron_right, size: 30, color: t.istaknut),
        ],
      ),
    );
    if (!samoKartica) return kartica;
    return Semantics(
      button: true,
      label: 'Lista izazova',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(key: const Key('izazov-kartica'), borderRadius: r, onTap: widget.onTap, child: kartica),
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

/// Veliko dugme za način igre na početnom ekranu: ikona i naslov ([malo]: pola širine, centrirano).
class _DugmeIgre extends StatelessWidget {
  const _DugmeIgre({
    super.key,
    required this.ikona,
    required this.naslov,
    this.onTap,
    this.glavno = false,
    this.malo = false,
  });
  final IconData ikona;
  final String naslov;
  final VoidCallback? onTap;
  final bool glavno;
  final bool malo;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: TemaDugme(
        glavno: glavno,
        visina: 62,
        onTap: onTap,
        poravnanje: malo ? MainAxisAlignment.center : MainAxisAlignment.start,
        // Pola širine: ceo red se po potrebi smanji (uski ekran, krupna slova), da se natpis ne seče.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(ikona, size: malo ? 24 : 28, color: glavno ? null : t.istaknut),
              SizedBox(width: malo ? 8 : 14),
              Text(
                naslov,
                maxLines: 1,
                style: t.naslov(velicina: malo ? 16 : 19, boja: glavno ? t.naPrimarnoj : null),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
