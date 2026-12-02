import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/prijatelji.dart';
import 'package:kviz/ekrani/profil.dart' show imaSlovo;
import 'package:kviz/main.dart' show PrijateljiDugme;

void main() {
  test('poruka posle poziva kaže ko čeka kraj partije, a ko dobija obaveštenje', () {
    expect(porukaOPozivu(const []), 'Poziv je poslat.');
    expect(
      porukaOPozivu(const [
        {'ime': 'Jelena', 'ishod': 'stiglo'},
        {'ime': 'Stefan', 'ishod': 'ceka'},
        {'ime': 'Ivan', 'ishod': 'push'},
      ]),
      'Poslato poziva: 3. Stefan: u partiji, poziv stiže čim završi. Ivan: nije u Kvizu, stiže obaveštenje.',
    );
    expect(stanjaPrijatelja(const {
      'prijatelji': [
        {'id': 'a', 'stanje': 'igra'},
        {'id': 'b'},
      ],
    }), {'a': 'igra', 'b': 'pocetna'});
  });

  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('dodir na karticu označava prijatelja; podnaslov samo ako ste igrali', (tester) async {
    final izabrani = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (c, osvezi) => ListaPrijatelja(
              lista: const [
                {'id': 'a', 'ime': 'Ana', 'avatar': '🐮', 'partija': 2},
                {'id': 'g', 'ime': 'Goran', 'avatar': '🦊', 'partija': 0},
              ],
              izabrani: izabrani,
              promena: () => osvezi(() {}),
              meni: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('2 partije zajedno'), findsOneWidget);
    expect(find.textContaining('preko linka'), findsNothing);
    await tester.tap(find.text('Goran'));
    await tester.pump();
    expect(izabrani, {'g'});
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.text('Goran'));
    await tester.pump();
    expect(izabrani, isEmpty);
  });

  testWidgets('međusobni skor: pobede kao brojevi, bez partija samo rečenica', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MedjusobniSkor(m: {'partija': 10, 'ja': 6, 'on': 4}, ime: 'Ana'),
              MedjusobniSkor(m: {'partija': 0, 'ja': 0, 'on': 0}, ime: 'Goran'),
            ],
          ),
        ),
      ),
    );
    expect(find.text('10 partija zajedno'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('POBEDE'), findsOneWidget);
    expect(find.text('Još niste igrali zajedno'), findsOneWidget);
  });

  testWidgets('tačka i stanje samo kod prijatelja koji su u Kvizu', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPrijatelja(
            lista: const [
              {'id': 'a', 'ime': 'Ana', 'avatar': '🐮'},
              {'id': 'g', 'ime': 'Goran', 'avatar': '🦊'},
              {'id': 's', 'ime': 'Stefan', 'avatar': '🦉'},
            ],
            izabrani: {},
            promena: () {},
            stanja: const {'a': 'pocetna', 's': 'igra'},
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('u-kvizu-a')), findsOneWidget);
    expect(find.byKey(const Key('u-kvizu-g')), findsNothing);
    expect(find.text('u Kvizu'), findsOneWidget);
    expect(find.text('u partiji'), findsOneWidget);
  });

  testWidgets('dugme Prijatelji: "N u Kvizu" samo kad su tu, značka za zahteve', (tester) async {
    var dodir = 0;
    Widget dugme(int tu, int broj) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: PrijateljiDugme(uKvizu: tu, broj: broj, onTap: () => dodir++),
        ),
      ),
    );
    await tester.pumpWidget(dugme(3, 2));
    expect(find.text('Prijatelji'), findsOneWidget);
    expect(find.text('3 u Kvizu'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('prijatelji')));
    expect(dodir, 1);
    await tester.pumpWidget(dugme(0, 0));
    expect(find.textContaining('u Kvizu'), findsNothing);
  });

  test('ime mora da ima bar jedno slovo ili cifru', () {
    expect(imaSlovo('🧎🏾'), isFalse);
    expect(imaSlovo('★ ★'), isFalse);
    expect(imaSlovo('Đorđe'), isTrue);
    expect(imaSlovo('🦊 7'), isTrue);
  });
}
