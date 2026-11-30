import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';

/// Link za pozivnicu u sobu. [od] je id onoga ko deli link: ko uđe preko njega, postaje mu prijatelj.
/// [licni] je njegov lični kod: po njemu pozvani postaje prijatelj i kad je soba već završena.
String linkPozivnice(String kod, {String? od, String? licni}) {
  final upit = {'od': ?od, 'l': ?licni};
  return Uri.https('kviz.dartchat.trade', '/i/$kod', upit.isEmpty ? null : upit).toString();
}

Rect? _odakle(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  // iPad traži mesto odakle meni iskače.
  return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// Sistemski "Podeli" meni: Viber, WhatsApp, Signal i sve ostalo.
Future<void> podeliPozivnicu(BuildContext context, String kod, {String? od}) async {
  final mesto = _odakle(context);
  String? licni;
  try {
    licni = await Api.i.licniKod().timeout(const Duration(seconds: 4));
  } catch (_) {
    // Link radi i bez ličnog koda (samo dok soba traje).
  }
  await SharePlus.instance.share(
    ShareParams(
      text: 'Igraj Kviz opšte kulture sa mnom! Kod sobe: $kod\n${linkPozivnice(kod, od: od, licni: licni)}',
      subject: 'Poziv u kviz',
      sharePositionOrigin: mesto,
    ),
  );
}

/// Link duela "Pobedi moj rezultat" (snimak partije [snimak]).
String linkDuela(int snimak, {String? od, String? licni}) {
  final upit = {'od': ?od, 'l': ?licni};
  return Uri.https('kviz.dartchat.trade', '/d/$snimak', upit.isEmpty ? null : upit).toString();
}

/// Deli duel: prijatelj igra ista pitanja i vidi moje odgovore uživo, ja dobijam push sa ishodom.
Future<void> podeliDuel(BuildContext context, int snimak, int poeni) async {
  final mesto = _odakle(context);
  String? licni;
  try {
    licni = await Api.i.licniKod().timeout(const Duration(seconds: 4));
  } catch (_) {
    // Duel radi i bez ličnog koda.
  }
  await SharePlus.instance.share(
    ShareParams(
      text:
          'Pobedi moj rezultat u Kvizu opšte kulture: $poeni poena! ⚔️ Ista pitanja, isto vreme.\n'
          '${linkDuela(snimak, od: Api.i.nalog?.id, licni: licni)}',
      subject: 'Duel u Kvizu',
      sharePositionOrigin: mesto,
    ),
  );
}

/// Deli bilo koji tekst (npr. rezultat dnevnog izazova).
Future<void> podeliTekst(BuildContext context, String tekst) =>
    SharePlus.instance.share(ShareParams(text: tekst, sharePositionOrigin: _odakle(context)));

/// Deli lični link "Dodaj me u Kviz".
Future<void> podeliLicniLink(BuildContext context, String link) {
  return SharePlus.instance.share(
    ShareParams(
      text:
          'Dodaj me za prijatelja u Kvizu opšte kulture, pa da se takmičimo!\n$link\n'
          'Ako link ne otvori igru: u aplikaciji klikni „Uđi kodom” i upiši ${link.split('/').last}',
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
  const Pozivnica(this.kod, {this.od, this.licniOd}) : licni = null, duel = null;
  const Pozivnica.licni(String this.licni) : kod = '', od = null, licniOd = null, duel = null;
  const Pozivnica.duel(int this.duel, {this.licniOd}) : kod = '', od = null, licni = null;

  /// Duel "Pobedi moj rezultat": id snimka partije.
  final int? duel;
  final String kod;
  final String? od;
  final String? licni;

  /// Lični kod onoga ko je poslao poziv u sobu (za prijateljstvo kad je soba već završena).
  final String? licniOd;
}

Pozivnica? pozivnicaIzLinka(Uri uri) {
  final licni = licniIzLinka(uri);
  if (licni != null) return Pozivnica.licni(licni);
  final s = uri.pathSegments;
  if (uri.host == 'kviz.dartchat.trade' && s.length >= 2 && s[0] == 'd') {
    final id = int.tryParse(s[1]);
    if (id == null) return null;
    final l = uri.queryParameters['l']?.toUpperCase();
    return Pozivnica.duel(id, licniOd: l != null && RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(l) ? l : null);
  }
  final kod = kodIzLinka(uri);
  if (kod == null) return null;
  final od = uri.queryParameters['od'];
  final l = uri.queryParameters['l']?.toUpperCase();
  return Pozivnica(
    kod,
    od: od != null && od.isNotEmpty && od.length <= 64 ? od : null,
    licniOd: l != null && RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(l) ? l : null,
  );
}

/// Pozivnice iz linkova kojima je aplikacija otvorena (i prvi, i kasniji).
Stream<Pozivnica> pozivniceIzLinkova() =>
    AppLinks().uriLinkStream.map(pozivnicaIzLinka).where((p) => p != null).cast<Pozivnica>();
