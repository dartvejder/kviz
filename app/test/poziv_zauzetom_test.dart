import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/ekrani/prijatelji.dart';
import 'package:kviz/prisustvo.dart';
import 'package:kviz/u_kvizu.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  // Bez prave mreže u testovima.
  Prisustvo.napraviKanal = (_) => throw Exception('bez mreže');
  setUp(() {
    Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'Marko', avatar: '🦊');
    Prisustvo.i.iskljuci();
  });

  test('stanje za server: početni ekran, partija ili drugo', () {
    final p = Prisustvo.i;
    p.uPartiji = false;
    p.ukljuci(dostupan: false, pocetna: true);
    expect(p.stanje, 'pocetna');
    p.ukljuci(dostupan: false, pocetna: false);
    expect(p.stanje, 'drugo');
    p.uPartiji = true;
    expect(p.stanje, 'igra');
    p.uPartiji = false;
    p.iskljuci();
  });

  test('"traži partiju" samo na početnom ekranu', () {
    final p = Prisustvo.i;
    p.ukljuci(dostupan: true, pocetna: false);
    p.primi({'t': 'trazi', 'k': 'x', 'avatar': '🦁', 'nadimak': 'Hrabri Lav', 'za': 12000});
    expect(p.traze.value, isEmpty);
    p.iskljuci();
  });

  test('poziv preko veze prisustva', () async {
    final stigao = Completer<PozivUzivo>();
    final sub = Prisustvo.i.pozivi.listen(stigao.complete);
    Prisustvo.i.primi({'t': 'poziv', 'kod': 'K7QX2M', 'ime': 'Jelena', 'avatar': '🐼', 'kasnije': true});
    final p = await stigao.future;
    expect((p.kod, p.ime, p.avatar, p.kasnije), ('K7QX2M', 'Jelena', '🐼', true));
    await sub.cancel();
  });

  testWidgets('prozor poziva: Uđi u sobu ili Ne sada', (tester) async {
    bool? odgovor;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => odgovor = await pozivDijalog(
              c,
              const PozivUzivo(kod: 'K7QX2M', ime: 'Jelena', avatar: '🐼', kasnije: true),
            ),
            child: const Text('otvori'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvori'));
    await tester.pumpAndSettle();
    expect(find.text('Jelena te zove u igru'), findsOneWidget);
    expect(find.textContaining('dok je trajala tvoja partija'), findsOneWidget);
    await tester.tap(find.byKey(const Key('poziv-ne-sada')));
    await tester.pumpAndSettle();
    expect(odgovor, false);
  });

  testWidgets('pozvani u sobi: šta je sa pozivom', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              for (final (id, st) in const [
                ('s', 'ceka'),
                ('j', 'stiglo'),
                ('i', 'push'),
                ('m', 'ne'),
                ('a', 'igra'),
                ('g', 'otisao'),
              ])
                RedPozvanog(p: {'id': id, 'ime': id, 'avatar': '🙂', 'stanje': st}),
            ],
          ),
        ),
      ),
    );
    expect(find.text('u partiji · poziv stiže čim završi'), findsOneWidget);
    expect(find.text('u Kvizu · poziv je stigao'), findsOneWidget);
    expect(find.text('u drugoj partiji · poziv je video'), findsOneWidget);
    expect(find.text('izašao iz Kviza'), findsOneWidget);
    expect(find.text('nije u Kvizu · poslato obaveštenje'), findsOneWidget);
    expect(find.text('ne sada'), findsOneWidget);
  });

  for (final (opis, lista) in [
    (
      'sa prijateljima',
      <Map<String, dynamic>>[
        for (final (id, ime) in const [('s', 'Stefan'), ('j', 'Jelena'), ('i', 'Ivan'), ('m', 'Milica'), ('a', 'Ana')])
          {'id': id, 'ime': ime, 'avatar': '🙂', 'partija': 3},
      ],
    ),
    ('bez prijatelja', <Map<String, dynamic>>[]),
  ]) {
    testWidgets('„Pozovi“ u sobi $opis: prijatelji sa stanjem i link, bez prelivanja', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => pozoviUSobu(
                  c,
                  'K7QX2M',
                  {'a'},
                  slot: 'B',
                  podaciZaTest: Future.value(<Object>[
                    lista,
                    <String, String>{'s': 'igra', 'j': 'pocetna'},
                  ]),
                ),
                child: const Text('otvori'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('otvori'));
      await tester.pumpAndSettle();
      expect(find.text('Pozovi u igru'), findsOneWidget);
      expect(find.byKey(const Key('posalji-link')), findsOneWidget);
      if (lista.isNotEmpty) {
        expect(find.text('u partiji'), findsOneWidget);
        // Ana je već u sobi.
        expect(find.text('Ana'), findsNothing);
        await tester.tap(find.text('Stefan'));
        await tester.pump();
        expect(find.text('Pošalji poziv (1)'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
