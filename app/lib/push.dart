import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'obavestenja.dart';
import 'push_opcije.dart';
import 'tokom_igre.dart';

/// Push koji vodi u sobu: prijatelj me zove (tip "poziv") ili je neko ušao u moju sobu (tip "soba").
class PushSoba {
  const PushSoba({required this.tip, required this.kod, required this.ime, required this.dodir});
  final String tip;
  final String kod;
  final String ime;

  /// true = korisnik je dodirnuo obaveštenje (ide pravo u sobu); false = stiglo dok je aplikacija otvorena.
  final bool dodir;

  static PushSoba? iz(RemoteMessage m, {required bool dodir}) {
    final d = m.data;
    final tip = d['tip'];
    final kod = d['kod'];
    if ((tip != 'poziv' && tip != 'soba') || kod is! String || kod.length != 6) return null;
    return PushSoba(tip: tip as String, kod: kod, ime: d['ime'] as String? ?? 'Prijatelj', dodir: dodir);
  }
}

/// Push sa servera (FCM): ujutru jučerašnji rezultat dnevnog izazova (prati prekidač "Podseti me"),
/// i pozivi u sobu / ulazak u moju sobu (prekidač "Obaveštenja o pozivima"). Ključ se šalje serveru
/// samo kad se promeni (i izbor vrsta) ili jednom nedeljno, da server ne upisuje bez potrebe.
class Push {
  Push._();
  static final Push i = Push._();

  bool _spreman = false;

  /// Push radi na ovom telefonu i ključ je prijavljen serveru.
  bool get aktivan => _spreman && Obavestenja.i.ukljuceno && _prijavljen;
  bool _prijavljen = false;

  /// Pozivi u sobu i ulazak u moju sobu (podrazumevano uključeno).
  bool pozivi = true;

  /// "Kviz veče" u 20 h: poziv u brzu igru (podrazumevano uključeno).
  bool vece = true;

  /// "Prijatelj je otvorio Kviz" (podrazumevano isključeno).
  bool ulazak = false;

  final _sobe = StreamController<PushSoba>.broadcast();
  final _zahtevi = StreamController<void>.broadcast();
  final _ekrani = StreamController<String>.broadcast();

  /// Dodir na push "odgovor na prijavu" (prijava), "nova prijava" za admina (admin) ili
  /// "novi prijatelj" (prijatelj): početni ekran otvara Moje prijave, Prijave igrača ili Prijatelje.
  Stream<String> get ekrani => _ekrani.stream;

  /// Dodirnut push: isto obaveštenje u listi u aplikaciji postaje pročitano.
  void _procitan(RemoteMessage m) {
    final tag = m.data['poruka'];
    if (tag is! String || Api.i.nalog == null) return;
    if (Api.i.neprocitano.value > 0) Api.i.neprocitano.value--;
    Api.i.procitano(tag).catchError((_) {});
  }

  bool _ekran(RemoteMessage m) {
    final tip = m.data['tip'];
    if (tip != 'prijava' &&
        tip != 'admin' &&
        tip != 'prijatelj' &&
        tip != 'vece' &&
        tip != 'duel' &&
        tip != 'dueli' &&
        tip != 'zahtev') {
      return false;
    }
    _ekrani.add(tip as String);
    return true;
  }

  /// Stigao je zahtev za prijateljstvo (početni ekran osvežava spisak).
  Stream<void> get zahtevi => _zahtevi.stream;

  /// Push-evi koji vode u sobu; početni ekran pokazuje dijalog ili otvara sobu.
  Stream<PushSoba> get sobe => _sobe.stream;

  /// "Uđi" iz spiska "Dok si igrao": isto kao dodir na obaveštenje o pozivu.
  void uSobu(String kod) => _sobe.add(PushSoba(tip: 'poziv', kod: kod, ime: '', dodir: true));

  Future<void> ucitaj() async {
    final p = await SharedPreferences.getInstance();
    pozivi = p.getBool('push_pozivi') ?? true;
    vece = p.getBool('push_vece') ?? true;
    ulazak = p.getBool('push_ulazak') ?? false;
    final opcije = PushOpcije.trenutne;
    if (opcije == null || kIsWeb) return;
    try {
      await Firebase.initializeApp(options: opcije);
      _prijavljen = p.getString('push_token') != null;
      _spreman = true;
      // Poruka koja stigne dok je aplikacija otvorena: poziv u sobu ide u dijalog,
      // a rezultat izazova se prikaže kao i lokalni podsetnik.
      FirebaseMessaging.onMessage.listen((m) {
        // Novo obaveštenje i u listi u aplikaciji (zvonce).
        if (m.data['poruka'] is String) Api.i.neprocitano.value++;
        if (m.data['tip'] == 'zahtev') {
          _zahtevi.add(null);
          final n = m.notification;
          if (TokomIgre.i.uPartiji && n != null) TokomIgre.i.dodaj(Propusteno(tekst: n.body ?? n.title ?? ''));
          return;
        }
        final s = PushSoba.iz(m, dodir: false);
        if (s != null) {
          _sobe.add(s);
          return;
        }
        final n = m.notification;
        if (n == null) return;
        // Tokom partije bez banera preko pitanja: čeka u zvoncetu i na kraju partije.
        if (TokomIgre.i.uPartiji) {
          TokomIgre.i.dodaj(Propusteno(tekst: [n.title, n.body].whereType<String>().join(': ')));
          return;
        }
        Obavestenja.i.prikazi(n.title ?? 'Dnevni izazov', n.body ?? '');
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) {
        _procitan(m);
        if (_ekran(m)) return;
        if (m.data['tip'] == 'zahtev') _zahtevi.add(null);
        final s = PushSoba.iz(m, dodir: true);
        if (s != null) _sobe.add(s);
      });
      FirebaseMessaging.instance.onTokenRefresh.listen((t) => _posalji(t, uvek: true));
    } catch (e) {
      debugPrint('Push: $e');
    }
  }

  /// Obaveštenje koje je pokrenulo aplikaciju (dodir dok je bila zatvorena).
  Future<PushSoba?> pocetno() async {
    if (!_spreman) return null;
    try {
      final m = await FirebaseMessaging.instance.getInitialMessage();
      if (m == null) return null;
      _procitan(m);
      if (_ekran(m)) return null;
      return PushSoba.iz(m, dodir: true);
    } catch (_) {
      return null;
    }
  }

  /// Uključuje ili isključuje "Kviz veče" (poziv u brzu igru u 20 h).
  Future<void> postaviVece(bool da) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('push_vece', vece = da);
    await uskladi();
  }

  /// Uključuje ili isključuje "Kad prijatelj otvori Kviz".
  Future<void> postaviUlazak(bool da) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('push_ulazak', ulazak = da);
    await uskladi();
  }

  /// Uključuje ili isključuje obaveštenja o pozivima.
  Future<void> postaviPozive(bool da) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('push_pozivi', pozivi = da);
    await uskladi();
  }

  /// Usklađuje ključ sa serverom: prijavljuje ga ako je uključen bar jedan push, inače odjavljuje.
  Future<void> uskladi() async {
    if (!_spreman || Api.i.nalog == null) return;
    try {
      if (!Obavestenja.i.ukljuceno && !pozivi) {
        await _odjavi();
        return;
      }
      final m = FirebaseMessaging.instance;
      await m.requestPermission(alert: true, sound: true, badge: false);
      final t = await m.getToken();
      if (t != null) await _posalji(t);
    } catch (e) {
      debugPrint('Push: $e');
    }
  }

  Future<void> _posalji(String token, {bool uvek = false}) async {
    if (Api.i.nalog == null || (!Obavestenja.i.ukljuceno && !pozivi)) return;
    final p = await SharedPreferences.getInstance();
    final sad = DateTime.now().millisecondsSinceEpoch;
    final izbor = '${Obavestenja.i.ukljuceno ? 1 : 0}${pozivi ? 1 : 0}${vece ? 1 : 0}${ulazak ? 1 : 0}';
    final kljuc = '${Api.i.nalog!.id}|$token';
    final staro = p.getInt('push_poslat') ?? 0;
    if (!uvek &&
        p.getString('push_token') == kljuc &&
        p.getString('push_izbor') == izbor &&
        sad - staro < const Duration(days: 6).inMilliseconds) {
      return;
    }
    final platforma = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    await Api.i.pushKljuc(
      token,
      platforma,
      izazov: Obavestenja.i.ukljuceno,
      pozivi: pozivi,
      vece: vece,
      ulazak: ulazak,
    );
    await p.setString('push_token', kljuc);
    await p.setString('push_izbor', izbor);
    await p.setInt('push_poslat', sad);
    _prijavljen = true;
  }

  Future<void> _odjavi() async {
    final p = await SharedPreferences.getInstance();
    final kljuc = p.getString('push_token');
    if (kljuc == null) return;
    await Api.i.pushKljuc(kljuc.substring(kljuc.indexOf('|') + 1), '', odjavi: true);
    await p.remove('push_token');
    _prijavljen = false;
  }
}
