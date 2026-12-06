// Pregled tema u pregledaču (samo za razvoj, ne ide u aplikaciju):
// flutter build web -t tool/pregled.dart, pa otvori ?tema=neon&ekran=pitanje
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/dueli.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/ekrani/javno_ime.dart';
import 'package:kviz/ekrani/profil.dart';
import 'package:kviz/main.dart';
import 'package:kviz/nepoznati.dart';
import 'package:kviz/tema.dart';
import 'package:kviz/tokom_igre.dart';
import 'package:kviz/prisustvo.dart';
import 'package:kviz/u_kvizu.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final q = Uri.base.queryParameters;
  final r = await http.get(Uri.base.resolve('teme/${q['tema'] ?? 'studio'}.json'));
  Teme.i.tema.value = KvizTema(jsonDecode(utf8.decode(r.bodyBytes)));
  if (q['zvono'] == '1') {
    TokomIgre.i.dodaj(const Propusteno(tekst: 'Hrabri Lav je sada u tvom krugu prijatelja.', avatar: '🦁'));
    TokomIgre.i.dodaj(const Propusteno(tekst: 'Jelena te zove u sobu K4PR9T', kod: 'K4PR9T'));
  }
  Api.i.nalog = Nalog(id: 'ja', token: 'x', ime: 'Marko', avatar: '🦊')..nadimak = 'Lukavi Ris';
  // Jedno ime za sve: novi igrač (bez naloga) i jednokratan izbor za postojećeg.
  if (q['ekran'] == 'ime-novi') Api.i.nalog = null;
  if (q['u'] != null) {
    Nepoznati.i.ukljuceno = q['dostupan'] != '0';
    Prisustvo.i.broj.value = int.parse(q['u']!);
  }
  runApp(
    TemaScope(
      builder: (c, t) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: t.themeData(),
        home: switch (q['ekran']) {
          'pitanje' || 'otkriveno' || 'kraj' => _Igra(q['ekran']!),
          'opcije' || 'brza' || 'trazenje' || 'ko-je-tu' || 'trazi' => _SaProzorom(q['ekran']!),
          'kraj-sam' || 'kraj-duel' => _Igra(q['ekran']!),
          'duel-kartica' => Builder(
            builder: (c) => KvizEkran(
              tema: temaOd(c),
              naslov: 'Početna (deo)',
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DuelKartica(
                    duel: const {'ime': 'Ana', 'avatar': '🐼', 'pitanja': 10},
                    jos: 2,
                    prihvati: () {},
                    svi: () {},
                  ),
                  const SizedBox(height: 16),
                  IzazovKartica(izazov: null, niz: 3, sporedno: true, onTap: () {}),
                ],
              ),
            ),
          ),
          'ime-novi' => const ProfilEkran(prvi: true),
          'ime-prelaz' => const JavnoImeEkran(),
          'duel' => const DuelPozivEkran(duel: {'snimak': 6, 'ime': 'Jelena', 'avatar': '🐼', 'pitanja': 10}),
          _ => const PocetnaEkran(),
        },
      ),
    ),
  );
}

class _Igra extends StatelessWidget {
  const _Igra(this.ekran);
  final String ekran;

  @override
  Widget build(BuildContext context) {
    final otkriveno = ekran == 'otkriveno';
    final sam = ekran == 'kraj-sam';
    final q2 = Uri.base.queryParameters;
    if (ekran == 'kraj-duel') {
      final s = {
        'faza': 'kraj',
        'kod': 'K7QX2M',
        'nasumicna': true,
        'senka': {'ime': 'Ana', 'avatar': '🐼', 'duel': true},
        'opcije': {'vreme': 15, 'pauza': 5, 'brojPitanja': 10, 'oblasti': [], 'dzokeri': true},
        'pitanje': {'ukupno': 10},
        'igraci': [
          {'id': 'ja', 'ime': 'Marko', 'avatar': '🦊', 'poeni': 27, 'tacnih': 9, 'uIgri': true},
          {'id': 's', 'ime': 'Ana', 'avatar': '🐼', 'poeni': 24, 'tacnih': 8, 'uIgri': true, 'senka': true},
        ],
      };
      final soba = Soba('K7QX2M', Api.i.nalog!, povezi: false);
      return KvizEkran(
        tema: temaOd(context),
        naslov: 'Duel',
        body: Kraj(s: s, soba: soba, moderator: false, solo: false),
      );
    }
    if (sam) {
      final s = {
        'faza': 'kraj',
        'kod': 'K7QX2M',
        'moderatorId': 'ja',
        'opcije': {'vreme': 20, 'pauza': 5, 'brojPitanja': 10, 'oblasti': [], 'dzokeri': true},
        'snimci': {'ja': 6},
        'igraci': [
          {'id': 'ja', 'ime': 'Marko', 'avatar': '🦊', 'poeni': 24, 'tacnih': 8, 'uIgri': true},
        ],
      };
      final soba = Soba('K7QX2M', Api.i.nalog!, povezi: false);
      return KvizEkran(
        tema: temaOd(context),
        naslov: 'Igraj sam',
        body: Kraj(s: s, soba: soba, moderator: true, solo: true),
      );
    }
    final s = {
      'faza': ekran,
      'kod': 'K7QX2M',
      'moderatorId': 'ja',
      'opcije': {'vreme': 20, 'pauza': 5, 'brojPitanja': 10, 'oblasti': [], 'dzokeri': true},
      'dupli': ['b', if (q2['x2'] == '1') 'ja'],
      'igraci': [
        {'id': 'a', 'ime': 'Jelena', 'avatar': '🐼', 'poeni': 52, 'tacnih': 8, 'uIgri': true, 'odgovorio': true},
        {
          'id': 'ja',
          'ime': 'Marko',
          'avatar': '🦊',
          'poeni': 38,
          'tacnih': 6,
          'uIgri': true,
          'dzokeri': {'pola': q2['pola'] != '0'},
        },
        {'id': 'b', 'ime': 'Stefan', 'avatar': '🦉', 'poeni': 31, 'tacnih': 5, 'uIgri': true, 'odgovorio': true},
        {
          'id': 'c',
          'ime': 'Ana',
          'avatar': '🐢',
          'poeni': 22,
          'tacnih': 4,
          'uIgri': true,
          'povezan': q2['veza'] != '0',
        },
      ],
      'pitanje': {
        'n': 3,
        'ukupno': 10,
        'oblast': 'Književnost',
        'tekst': 'Ko je napisao roman „Na Drini ćuprija“?',
        'opcije': ['Ivo Andrić', 'Meša Selimović', 'Branko Ćopić', 'Miloš Crnjanski'],
        'krajU': DateTime.now().millisecondsSinceEpoch + 12400,
        if (otkriveno) ...{
          'tacan': 0,
          'poeni': {'a': 4, 'ja': -1, 'b': 6},
          if (q2['opis'] != '0')
            'opis': 'Ivo Andrić je „Na Drini ćupriju” objavio 1945. Za svoje delo dobio je Nobelovu nagradu za književnost 1961, kao jedini pisac sa ovih prostora.',
        },
      },
    };
    final soba = Soba('K7QX2M', Api.i.nalog!, povezi: false);
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Soba K7QX2M',
      body: ekran == 'kraj'
          ? Kraj(s: s, soba: soba, moderator: true, solo: false)
          : Stack(
              children: [
                Positioned.fill(
                  child: PitanjeView(
                    s: s,
                    soba: soba,
                    sakriveno: const {},
                    komentar: q2['trenutak'] == '1' ? const TrenutakTraka(tr: Trenutak('🧠', 'Jedini si znao!')) : null,
                  ),
                ),
                if (q2['ja_veza'] == '0')
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 14,
                    child: VezaTraka(povezan: ValueNotifier(false), kasnjenje: Duration.zero),
                  ),
              ],
            ),
    );
  }
}

/// Početni ekran sa otvorenim prozorom: opcije partije ili izbor kad nema protivnika.
class _SaProzorom extends StatefulWidget {
  const _SaProzorom(this.ekran);
  final String ekran;
  @override
  State<_SaProzorom> createState() => _SaProzoromState();
}

class _SaProzoromState extends State<_SaProzorom> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.ekran == 'brza') {
        izborBezProtivnika(context);
        return;
      }
      if (widget.ekran == 'ko-je-tu') {
        prikaziKoJeTu(
          context,
          ucitaj: () async => {
            'prijatelji': [
              {'id': 'f1', 'ime': 'Jelena', 'avatar': '🐼'},
              {'id': 'f2', 'ime': 'Stefan', 'avatar': '🦉'},
            ],
            'ostali': [
              {'avatar': '🦁', 'nadimak': 'Hrabri Lav'},
              {'avatar': '🐬', 'nadimak': 'Veseli Delfin'},
            ],
            'skriveni': 1,
          },
          onPozovi: (_) {},
          onBrza: () {},
        );
        return;
      }
      if (widget.ekran == 'trazi') {
        nekoTrazi(
          context,
          Trazenje(
            k: 'x',
            avatar: '🦁',
            nadimak: 'Hrabri Lav',
            istice: DateTime.now().add(const Duration(seconds: 11)),
          ),
        );
        return;
      }
      if (widget.ekran == 'trazenje') {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => TrazenjeDijalog(
            avatar: '🦊',
            nadimak: 'Hrabri Lav',
            trajanje: trajanjeTrazenja,
            onOdustani: () {},
            onNeCekaj: () {},
          ),
        );
        return;
      }
      final q = Uri.base.queryParameters;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => OpcijeSheet(
          opcije: {
            'vreme': 20,
            'pauza': 5,
            'brojPitanja': 10,
            'oblasti': <String>[],
            'dzokeri': true,
            if (q['napredno'] != null) 'tezina': 'lako',
          },
          soba: Soba('K7QX2M', Api.i.nalog!, povezi: false),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (const ['brza', 'trazenje', 'ko-je-tu', 'trazi'].contains(widget.ekran)) return const PocetnaEkran();
    final t = temaOd(context);
    return KvizEkran(tema: t, naslov: 'Soba K7QX2M', body: const SizedBox());
  }
}
