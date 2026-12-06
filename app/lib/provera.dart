import 'dart:async';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase App Check: Google Play (Play Integrity) na Androidu i Apple (App Attest) na iPhone-u potvrđuju
/// da zahtev stiže iz prave, neizmenjene aplikacije. Potvrda ide uz svaki zahtev serveru (zaglavlje
/// X-Firebase-AppCheck, vidi server/src/provera.ts). Ako potvrde nema (stari telefon, Google ne radi,
/// potrošen dnevni broj potvrda), aplikacija radi normalno, samo bez nje. iPhone daje potvrdu tek kad
/// App ID ima uključen App Attest (developer.apple.com, ručno) i Runner.entitlements ima
/// com.apple.developer.devicecheck.appattest-environment; do tada iPhone radi bez potvrde.
class Provera {
  Provera._();
  static final i = Provera._();

  /// Poslednja potvrda (SDK je sam osvežava pre isteka).
  String? potvrda;

  /// Posle Firebase.initializeApp (Push.ucitaj). Ne čeka potvrdu, da ne uspori pokretanje.
  Future<void> ucitaj() async {
    if (kIsWeb || kDebugMode || Firebase.apps.isEmpty) return;
    try {
      final ac = FirebaseAppCheck.instance;
      await ac.activate(
        providerAndroid: const AndroidPlayIntegrityProvider(),
        providerApple: const AppleAppAttestProvider(),
      );
      await ac.setTokenAutoRefreshEnabled(true);
      ac.onTokenChange.listen((t) => potvrda = t ?? potvrda, onError: (_) {});
      unawaited(ac.getToken().then((t) => potvrda = t ?? potvrda).catchError((_) => potvrda));
    } catch (_) {}
  }
}
