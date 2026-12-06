import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../reklame.dart';
import '../tema.dart';
import '../avatari.dart';

/// Pregled posle partije: sva pitanja, tačan odgovor i tvoj odgovor, uz prijavu lošeg pitanja.
class PregledEkran extends StatelessWidget {
  const PregledEkran({super.key, required this.pregled});
  final List<Map<String, dynamic>> pregled;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ja = Api.i.nalog?.id;
    final mojih = pregled.where((p) => (p['odgovori'] as Map).containsKey(ja)).toList();
    final tacnih = mojih.where((p) => (p['odgovori'] as Map)[ja] == p['tacan']).length;
    return KvizEkran(
      tema: t,
      naslov: 'Pregled pitanja',
      dno: const BanerReklama(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: pregled.length + 1,
            itemBuilder: (context, k) {
              if (k == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    mojih.isEmpty ? 'Gledao si ovu partiju.' : 'Tačno: $tacnih od ${mojih.length}',
                    textAlign: TextAlign.center,
                    style: t.naslov(velicina: 18, tezina: FontWeight.w800),
                  ),
                );
              }
              return PitanjeKartica(n: k, p: pregled[k - 1], ja: ja);
            },
          ),
        ),
      ),
    );
  }
}

/// Kartica pitanja u pregledu: tačan odgovor, tvoj izbor, opis ili Vikipedija i prijava.
/// [avatari] (id igrača → avatar): uz svaki odgovor se vide avatari onih koji su ga izabrali.
class PitanjeKartica extends StatelessWidget {
  const PitanjeKartica({super.key, required this.n, required this.p, required this.ja, this.avatari});
  final int n;
  final Map<String, dynamic> p;
  final String? ja;
  final Map<String, String>? avatari;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final opcije = (p['opcije'] as List).cast<String>();
    final odgovori = (p['odgovori'] as Map).cast<String, dynamic>();
    final tacan = p['tacan'] as int;
    final moj = odgovori[ja] as int?;
    final igrao = odgovori.containsKey(ja);
    final tacnoIh = odgovori.values.where((v) => v == tacan).length;
    final slabo = t.tekst.withValues(alpha: .7);
    // Kratak opis ima prednost; bez njega idu stranice sa Vikipedije, a bez njih pretraga.
    final opis = p['opis'] as String?;
    final stranice = opis != null ? const <String>[] : ((p['vikipedija'] as List?) ?? const []).cast<String>();
    final status = !igrao
        ? null
        : moj == null
        ? ('Nisi odgovorio', slabo)
        : moj == tacan
        ? ('Tačno', t.tacno)
        : ('Netačno', t.netacno);
    return Card(
      color: t.povrsina2,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.zaobljenje + 2)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$n. ${p['oblast']}${status != null ? ' · ${status.$1}' : ''}',
                    style: t.tekstStil(velicina: 13, tezina: FontWeight.w700, boja: status?.$2 ?? slabo),
                  ),
                ),
                if (opis == null && stranice.isEmpty)
                  IconButton(
                    tooltip: 'Pročitaj više',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.menu_book_outlined, size: 20, color: slabo),
                    onPressed: () => launchUrl(
                      vikipedija(p['tekst'] as String, opcije[tacan]),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                IconButton(
                  tooltip: 'Prijavi loše pitanje',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.flag_outlined, size: 20, color: slabo),
                  onPressed: () => prijaviPitanje(context, p['id'] as int, p['tekst'] as String),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(p['tekst'], style: t.naslov(velicina: 16, tezina: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            for (var k = 0; k < opcije.length; k++)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 8),
                child: Row(
                  children: [
                    Icon(
                      k == tacan
                          ? Icons.check_circle
                          : k == moj
                          ? Icons.cancel
                          : Icons.circle_outlined,
                      size: 18,
                      color: k == tacan
                          ? t.tacno
                          : k == moj
                          ? t.netacno
                          : slabo,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        opcije[k] + (k == moj ? '  (tvoj odgovor)' : ''),
                        style: t.tekstStil(velicina: 14.5, tezina: k == tacan ? FontWeight.w800 : FontWeight.w500),
                      ),
                    ),
                    if (avatari != null)
                      for (final e in odgovori.entries.where((e) => e.value == k && e.key != ja))
                        Padding(
                          padding: const EdgeInsets.only(left: 2),
                          child: AvatarSlika(avatari![e.key] ?? '🙂', velicina: 17),
                        ),
                  ],
                ),
              ),
            if (opis != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6, bottom: 4, right: 8),
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: t.tekst.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(t.zaobljenje),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lightbulb_outline, size: 18, color: slabo),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        opis,
                        style: t.tekstStil(
                          velicina: 13.5,
                          tezina: FontWeight.w500,
                          boja: t.tekst.withValues(alpha: .85),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (stranice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4, right: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in stranice)
                      ActionChip(
                        avatar: Icon(Icons.menu_book_outlined, size: 16, color: slabo),
                        label: Text(latinica(s), style: t.tekstStil(velicina: 13, tezina: FontWeight.w600)),
                        tooltip: 'Pročitaj na Vikipediji',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => launchUrl(stranicaVikipedije(s), mode: LaunchMode.externalApplication),
                      ),
                  ],
                ),
              ),
            if (odgovori.length > 1 && avatari == null)
              Text(
                'Tačno odgovorilo: $tacnoIh od ${odgovori.length}',
                style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w500, boja: slabo),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pretraga na Vikipediji na srpskom: po tačnom odgovoru, a kad je odgovor
/// samo broj ili godina (pa ne vodi nikud), po tekstu pitanja.
Uri vikipedija(String pitanje, String odgovor) {
  final recima = RegExp(r'\p{L}{3,}', unicode: true).hasMatch(odgovor);
  return Uri.https('sr.wikipedia.org', '/w/index.php', {'search': recima ? odgovor : pitanje, 'variant': 'sr-el'});
}

/// Proverena stranica na Vikipediji na srpskom, latinicom.
Uri stranicaVikipedije(String naslov) => Uri.https('sr.wikipedia.org', '/sr-el/${naslov.replaceAll(' ', '_')}');

const _cirilica = {
  'а': 'a',
  'б': 'b',
  'в': 'v',
  'г': 'g',
  'д': 'd',
  'ђ': 'đ',
  'е': 'e',
  'ж': 'ž',
  'з': 'z',
  'и': 'i',
  'ј': 'j',
  'к': 'k',
  'л': 'l',
  'љ': 'lj',
  'м': 'm',
  'н': 'n',
  'њ': 'nj',
  'о': 'o',
  'п': 'p',
  'р': 'r',
  'с': 's',
  'т': 't',
  'ћ': 'ć',
  'у': 'u',
  'ф': 'f',
  'х': 'h',
  'ц': 'c',
  'ч': 'č',
  'џ': 'dž',
  'ш': 'š',
};

/// Naslov sa Vikipedije (ćirilica) za prikaz latinicom.
String latinica(String tekst) {
  final b = StringBuffer();
  final slova = tekst.runes.map(String.fromCharCode).toList();
  for (var i = 0; i < slova.length; i++) {
    final z = slova[i];
    final malo = z.toLowerCase();
    final l = _cirilica[malo];
    if (l == null) {
      b.write(z);
    } else if (z == malo) {
      b.write(l);
    } else {
      // Veliko Lj/Nj/Dž: sve velikim slovima samo ako je i sledeće slovo veliko.
      final sledece = i + 1 < slova.length ? slova[i + 1] : '';
      final svaVelika = sledece.isNotEmpty && sledece != sledece.toLowerCase();
      b.write(svaVelika ? l.toUpperCase() : l[0].toUpperCase() + l.substring(1));
    }
  }
  return b.toString();
}

const _razlozi = {
  'netacan': 'Tačan odgovor nije tačan',
  'nejasno': 'Pitanje je nejasno',
  'zastarelo': 'Podatak je zastareo',
  'drugo': 'Nešto drugo',
};

/// Dijalog za prijavu lošeg pitanja (razlog i kratka napomena).
Future<void> prijaviPitanje(BuildContext context, int id, String tekst) async {
  final poruke = ScaffoldMessenger.of(context);
  final napomena = TextEditingController();
  String razlog = 'netacan';
  final posalji = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, postavi) => AlertDialog(
        title: const Text('Prijavi pitanje'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tekst, style: const TextStyle(fontStyle: FontStyle.italic)),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: razlog,
                onChanged: (v) => postavi(() => razlog = v ?? razlog),
                child: Column(
                  children: [
                    for (final e in _razlozi.entries)
                      RadioListTile<String>(
                        value: e.key,
                        title: Text(e.value),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                  ],
                ),
              ),
              TextField(
                controller: napomena,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(hintText: 'Šta nije u redu? (nije obavezno)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Pošalji')),
        ],
      ),
    ),
  );
  if (posalji != true) return;
  try {
    await Api.i.prijaviPitanje(id, razlog, napomena.text.trim());
    poruke.showSnackBar(const SnackBar(content: Text('Hvala! Odgovor ćeš videti u Podešavanja → Moje prijave.')));
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('Prijava nije poslata: $e')));
  }
}
