// Baner reklama (AdMob) na dnu ekrana za čitanje: Top lista, Statistika, Istorija partija (lista i
// partija), Pregled pitanja i Dueli. Nikad tokom igre, u čekaonici ni pre rezultata.
// Uključuje se sa servera (/api/verzija -> "reklame"): "ne" (podrazumevano), "proba" (Googleove
// probne reklame, sa natpisom "Test Ad") ili "prave" (prave reklame, tek kad napravimo ad unit-e).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;

import 'api.dart';

/// Googleovi zvanični probni baneri: uvek pune, ne broje se i ne mogu da ugroze AdMob nalog.
const _probniAndroid = 'ca-app-pub-3940256099942544/6300978111';
const _probniIos = 'ca-app-pub-3940256099942544/2934735716';

/// Pravi ad unit-i iz AdMob-a; prazno dok ih ne napravimo (tada se "prave" ponaša kao "ne").
const _praviAndroid = '';
const _praviIos = '';

/// Koji baner ide za dati režim i platformu, ili null kad reklame ne idu.
String? jedinicaBanera(String? rezim, {required bool android}) {
  switch (rezim) {
    case 'proba':
      return android ? _probniAndroid : _probniIos;
    case 'prave':
      final id = android ? _praviAndroid : _praviIos;
      return id.isEmpty ? null : id;
    default:
      return null;
  }
}

class Reklame {
  Reklame._();
  static final i = Reklame._();

  /// Ad unit banera kad su reklame uključene, inače null.
  final jedinica = ValueNotifier<String?>(null);
  bool _pokrenuto = false;

  /// Pita server da li reklame idu. Bez interneta ili na grešku ostaju isključene.
  Future<void> ucitaj() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      final r = await http.get(Uri.parse('$server/api/verzija')).timeout(const Duration(seconds: 4));
      if (r.statusCode != 200) return;
      final telo = jsonDecode(r.body);
      if (telo is! Map) return;
      final rezim = telo['reklame'];
      final id = jedinicaBanera(rezim is String ? rezim : null, android: Platform.isAndroid);
      if (id != null && !_pokrenuto) {
        _pokrenuto = true;
        await MobileAds.instance.initialize();
      }
      jedinica.value = id;
    } catch (_) {}
  }
}

/// Traka sa banerom na dnu ekrana; prazna kad su reklame isključene ili baner nije stigao.
class BanerReklama extends StatelessWidget {
  const BanerReklama({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: Reklame.i.jedinica,
      builder: (context, id, _) => id == null ? const SizedBox.shrink() : _Baner(key: ValueKey(id), jedinica: id),
    );
  }
}

class _Baner extends StatefulWidget {
  const _Baner({super.key, required this.jedinica});
  final String jedinica;

  @override
  State<_Baner> createState() => _BanerState();
}

class _BanerState extends State<_Baner> {
  BannerAd? _baner;
  bool _stigao = false;

  @override
  void initState() {
    super.initState();
    _baner = BannerAd(
      adUnitId: widget.jedinica,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _stigao = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          _baner = null;
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _baner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = _baner;
    if (!_stigao || b == null) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: SizedBox(
        height: b.size.height.toDouble(),
        child: Center(
          child: SizedBox(width: b.size.width.toDouble(), child: AdWidget(ad: b)),
        ),
      ),
    );
  }
}
