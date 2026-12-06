import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'uredjaj.dart';

/// Analitika za praćenje rasta: isti događaj ide u Firebase Analytics (ekrani, sesije, zadržavanje
/// u Firebase konzoli) i na naš server (dnevni zbirovi za jutarnji mejl, vidi server/src/analitika.ts).
/// Ne šalje ime, mejl ni ID za oglašavanje. Google-ovi test uređaji (pre-launch) se ne broje.
class Analitika {
  Analitika._();
  static final Analitika i = Analitika._();

  FirebaseAnalytics? _fa;
  bool _ukljuceno = false;

  /// Dan kad je poslato prvo otvaranje u danu (da se ne šalje dva puta).
  static const _kljucDana = 'analitika_dan';

  String get _platforma {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  /// Posle Firebase.initializeApp (Push.ucitaj). Prvo pokretanje se broji samo na novom telefonu.
  Future<void> ucitaj() async {
    if (kIsWeb) return;
    try {
      if (await testUredjaj()) {
        if (Firebase.apps.isNotEmpty) await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(false);
        return;
      }
      _ukljuceno = true;
      if (Firebase.apps.isNotEmpty) {
        final fa = FirebaseAnalytics.instance;
        // Analitika bez oglasnih podataka: služi samo za praćenje igre, ne za reklame.
        await fa.setConsent(
          analyticsStorageConsentGranted: true,
          adStorageConsentGranted: false,
          adUserDataConsentGranted: false,
          adPersonalizationSignalsConsentGranted: false,
        );
        _fa = fa;
      }
      final p = await SharedPreferences.getInstance();
      if (p.getBool('analitika_prvo') != true) {
        await p.setBool('analitika_prvo', true);
        // Telefon koji već ima nalog samo je dobio novu verziju aplikacije.
        if (!p.containsKey('id')) dogadjaj('prvo_pokretanje');
      }
    } catch (_) {
      // Analitika nikad ne sme da smeta igri.
    }
  }

  /// Događaj u Firebase i na naš server ([samoFirebase]: server ga ne broji).
  void dogadjaj(String ime, {Map<String, Object>? podaci, bool samoFirebase = false}) {
    if (!_ukljuceno) return;
    final fa = _fa;
    if (fa != null) unawaited(fa.logEvent(name: ime, parameters: podaci).catchError((_) {}));
    if (!samoFirebase) unawaited(Api.i.analitika(_platforma, [ime]).catchError((_) {}));
  }

  /// Događaj samo prvi put na ovom telefonu (npr. prva partija).
  Future<void> jednom(String ime) async {
    if (!_ukljuceno) return;
    final p = await SharedPreferences.getInstance();
    if (p.getBool('analitika_$ime') == true) return;
    await p.setBool('analitika_$ime', true);
    dogadjaj(ime);
  }

  /// Prvo otvaranje u danu sa nalogom: server upisuje dan aktivnosti (zadržavanje D1/D7/D30).
  Future<void> otvoreno() async {
    if (!_ukljuceno || Api.i.nalog == null) return;
    final p = await SharedPreferences.getInstance();
    final dan = DateTime.now().toIso8601String().substring(0, 10);
    if (p.getString(_kljucDana) == dan) return;
    try {
      await Api.i.analitika(_platforma, const [], dnevno: true);
      await p.setString(_kljucDana, dan);
    } catch (_) {
      // Pokušaće ponovo pri sledećem otvaranju.
    }
  }

  /// Ekran u Firebase-u (ekrani se ne broje na našem serveru).
  void ekran(String ime) {
    final fa = _fa;
    if (!_ukljuceno || fa == null) return;
    unawaited(fa.logScreenView(screenName: ime).catchError((_) {}));
  }
}
