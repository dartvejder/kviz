import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import 'analitika.dart';
import 'api.dart';
import 'avatari.dart';

/// Domen linkova koje aplikacija deli (studio Dartbyte).
const domenLinkova = 'kviz.dartbyte.app';

/// Linkovi sa oba domena otvaraju aplikaciju; stari kviz.dartchat.trade dele starije verzije.
bool _nasDomen(Uri uri) => uri.host == domenLinkova || uri.host == 'kviz.dartchat.trade';

/// Kratak link za pozivnicu u sobu: https://kviz.dartbyte.app/i/KOD/S. [slot] je slovo onoga ko
/// deli link u toj sobi: ko uđe preko njega, postaje mu prijatelj (bez slova: moderatoru).
String linkPozivnice(String kod, {String? slot}) =>
    'https://$domenLinkova/i/$kod${slot != null && _slot.hasMatch(slot) ? '/$slot' : ''}';

final _slot = RegExp(r'^[A-HJ-NP-Z2-9]$');

/// Moje slovo u sobi (iz stanja sobe), za kratak link.
String? mojSlot(Map<String, dynamic>? s) {
  final ja = Api.i.nalog?.id;
  for (final i in (s?['igraci'] as List?) ?? const []) {
    if (i is Map && i['id'] == ja) return i['s'] as String?;
  }
  return null;
}

Rect? _odakle(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  // iPad traži mesto odakle meni iskače.
  return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
}

/// Tekst poruke uz link: ko zove i link (kod sobe je na stranici linka).
String tekstPozivnice(String kod, {String? slot}) {
  final ja = Api.i.nalog;
  final ko = ja == null ? 'Zovem te' : '${emojiAvatara(ja.avatar)} ${ja.ime} te zove';
  return '$ko na kviz! Hajde da igramo.\n${linkPozivnice(kod, slot: slot)}';
}

/// Sistemski "Podeli" meni: Viber, WhatsApp, Signal i sve ostalo.
Future<void> podeliPozivnicu(BuildContext context, String kod, {String? slot}) {
  Analitika.i.dogadjaj('deljenje_soba');
  return SharePlus.instance.share(
    ShareParams(
      text: tekstPozivnice(kod, slot: slot),
      subject: 'Poziv u Kviz',
      sharePositionOrigin: _odakle(context),
    ),
  );
}

/// Link duela "Pobedi moj rezultat" (snimak partije [snimak]).
String linkDuela(int snimak, {String? od, String? licni}) {
  final upit = {'od': ?od, 'l': ?licni};
  return Uri.https(domenLinkova, '/d/$snimak', upit.isEmpty ? null : upit).toString();
}

/// Deli duel: prijatelj igra ista pitanja i vidi moje odgovore uživo, ja dobijam push sa ishodom.
Future<void> podeliDuel(BuildContext context, int snimak, int poeni) async {
  final mesto = _odakle(context);
  Analitika.i.dogadjaj('deljenje_duel');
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
Future<void> podeliTekst(BuildContext context, String tekst) {
  Analitika.i.dogadjaj('deljenje_izazov');
  return SharePlus.instance.share(ShareParams(text: tekst, sharePositionOrigin: _odakle(context)));
}

/// Deli lični link "Dodaj me u Kviz".
Future<void> podeliLicniLink(BuildContext context, String link) {
  Analitika.i.dogadjaj('deljenje_licni');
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

/// Kod sobe iz linka https://kviz.dartbyte.app/i/KOD, ili null.
String? kodIzLinka(Uri uri) {
  if (!_nasDomen(uri)) return null;
  final s = uri.pathSegments;
  if (s.length < 2 || s[0] != 'i') return null;
  final kod = s[1].toUpperCase();
  return RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(kod) ? kod : null;
}

/// Kod ličnog linka https://kviz.dartbyte.app/p/KOD, ili null.
String? licniIzLinka(Uri uri) {
  if (!_nasDomen(uri)) return null;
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
  if (_nasDomen(uri) && s.length >= 2 && s[0] == 'd') {
    final id = int.tryParse(s[1]);
    if (id == null) return null;
    final l = uri.queryParameters['l']?.toUpperCase();
    return Pozivnica.duel(id, licniOd: l != null && RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(l) ? l : null);
  }
  final kod = kodIzLinka(uri);
  if (kod == null) return null;
  // Kratak link /i/KOD/S: slovo onoga ko je podelio; stari linkovi nose ?od=ID&l=KOD.
  final slovo = s.length >= 3 ? s[2].toUpperCase() : '';
  final od = _slot.hasMatch(slovo) ? slovo : uri.queryParameters['od'];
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
