import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

/// Link za pozivnicu u sobu. [od] je id onoga ko deli link: ko uđe preko njega, postaje mu prijatelj.
String linkPozivnice(String kod, {String? od}) =>
    'https://kviz.dartchat.trade/i/$kod${od == null ? '' : '?od=${Uri.encodeQueryComponent(od)}'}';

Rect? _odakle(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  // iPad traži mesto odakle meni iskače.
  return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// Sistemski "Podeli" meni: Viber, WhatsApp, Signal i sve ostalo.
Future<void> podeliPozivnicu(BuildContext context, String kod, {String? od}) {
  return SharePlus.instance.share(
    ShareParams(
      text: 'Igraj Kviz opšte kulture sa mnom! Kod sobe: $kod\n${linkPozivnice(kod, od: od)}',
      subject: 'Poziv u kviz',
      sharePositionOrigin: _odakle(context),
    ),
  );
}

/// Deli lični link "Dodaj me u Kviz".
Future<void> podeliLicniLink(BuildContext context, String link) {
  return SharePlus.instance.share(
    ShareParams(
      text: 'Dodaj me za prijatelja u Kvizu opšte kulture, pa da se takmičimo!\n$link',
      subject: 'Dodaj me u Kviz',
      sharePositionOrigin: _odakle(context),
    ),
  );
}

/// Kod sobe iz linka https://kviz.dartchat.trade/i/KOD, ili null.
String? kodIzLinka(Uri uri) {
  if (uri.host != 'kviz.dartchat.trade') return null;
  final s = uri.pathSegments;
  if (s.length < 2 || s[0] != 'i') return null;
  final kod = s[1].toUpperCase();
  return RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(kod) ? kod : null;
}

/// Kod ličnog linka https://kviz.dartchat.trade/p/KOD, ili null.
String? licniIzLinka(Uri uri) {
  if (uri.host != 'kviz.dartchat.trade') return null;
  final s = uri.pathSegments;
  if (s.length < 2 || s[0] != 'p') return null;
  final kod = s[1].toUpperCase();
  return RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(kod) ? kod : null;
}

/// Link kojim je aplikacija otvorena: poziv u sobu ([kod], [od] = ko je podelio)
/// ili lični link za prijateljstvo ([licni]).
class Pozivnica {
  const Pozivnica(this.kod, {this.od}) : licni = null;
  const Pozivnica.licni(String this.licni) : kod = '', od = null;
  final String kod;
  final String? od;
  final String? licni;
}

Pozivnica? pozivnicaIzLinka(Uri uri) {
  final licni = licniIzLinka(uri);
  if (licni != null) return Pozivnica.licni(licni);
  final kod = kodIzLinka(uri);
  if (kod == null) return null;
  final od = uri.queryParameters['od'];
  return Pozivnica(kod, od: od != null && od.isNotEmpty && od.length <= 64 ? od : null);
}

/// Pozivnice iz linkova kojima je aplikacija otvorena (i prvi, i kasniji).
Stream<Pozivnica> pozivniceIzLinkova() =>
    AppLinks().uriLinkStream.map(pozivnicaIzLinka).where((p) => p != null).cast<Pozivnica>();
