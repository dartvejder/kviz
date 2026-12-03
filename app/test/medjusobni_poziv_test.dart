import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/prijatelji.dart';
import 'package:kviz/medjusobni_poziv.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  test('zove me samo ko je sada u svojoj sobi, jedan poziv po osobi', () {
    final pozivi = [
      {'id': 'm', 'kod': 'NOVIJI', 'tu': true},
      {'id': 'm', 'kod': 'STARIJ', 'tu': true},
      {'id': 'j', 'kod': 'JELENA', 'tu': false},
      {'id': 's', 'kod': 'STEFAN', 'tu': true},
    ];
    expect(zoveMe(pozivi, {'m', 'j'}).map((p) => p['kod']), ['NOVIJI']);
    expect(zoveMe(pozivi).map((p) => p['kod']), ['NOVIJI', 'STEFAN']);
  });

  test('ko još dobija poziv u tu sobu', () {
    expect(kogaVodim(const []), '');
    expect(kogaVodim(const ['Ana']), 'Ana');
    expect(kogaVodim(const ['Ana', 'Ivan']), 'Ana i Ivan');
    expect(kogaVodim(const ['Ana', 'Ivan', 'Mila']), 'Ana, Ivan i Mila');
  });

  test('poruka posle poziva ne broji onoga ko me je već pozvao', () {
    expect(
      porukaOPozivu(const [
        {'ime': 'Marko', 'ishod': 'vec', 'kod': 'AAAAAA'},
        {'ime': 'Ana', 'ishod': 'stiglo'},
      ]),
      'Poziv je poslat.',
    );
  });

  testWidgets('prijatelj koji me zove ima oznaku i dugme Uđi umesto kružića', (tester) async {
    Map<String, dynamic>? usao;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPrijatelja(
            lista: const [
              {'id': 'm', 'ime': 'Marko', 'avatar': '🦊'},
              {'id': 'a', 'ime': 'Ana', 'avatar': '🐼'},
            ],
            izabrani: {},
            promena: () {},
            stanja: const {'m': 'pocetna', 'a': 'pocetna'},
            zovu: const {
              'm': {'id': 'm', 'kod': 'K7QX2M', 'tu': true},
            },
            udji: (p) => usao = p,
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('zove-m')), findsOneWidget);
    expect(find.byKey(const Key('zove-a')), findsNothing);
    await tester.tap(find.byKey(const Key('udji-m')));
    expect(usao?['kod'], 'K7QX2M');
  });

  testWidgets('"već te je pozvao": izbor njegove sobe ili svoje', (tester) async {
    String? izbor = 'nista';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async => izbor = await pitajVecPozvan(
                c,
                const [
                  {'id': 'm', 'ime': 'Marko', 'avatar': '🦊', 'kod': 'K7QX2M', 'vreme': 0, 'tu': true},
                ],
                vodim: const ['Ana'],
                proveriSobu: false,
              ),
              child: const Text('otvori'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvori'));
    await tester.pumpAndSettle();
    expect(find.text('Marko te je već pozvao!'), findsOneWidget);
    expect(find.text('Poziv u tu sobu dobija i: Ana.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('udji-kod-m')));
    await tester.pumpAndSettle();
    expect(izbor, 'K7QX2M');

    await tester.tap(find.text('otvori'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ipak-moja-soba')));
    await tester.pumpAndSettle();
    expect(izbor, '');
  });

  testWidgets('pozvali se u isto vreme: sama u sobi prelazim posle odbrojavanja', (tester) async {
    String? cilj = 'nista';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async =>
                  cilj = await pitajIstovremeno(c, const {'ime': 'Marko', 'avatar': '🦊', 'kod': 'K7QX2M'}, sama: true),
              child: const Text('otvori'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvori'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Marko je tebe pozvao baš sad'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(cilj, 'K7QX2M');
  });
}
