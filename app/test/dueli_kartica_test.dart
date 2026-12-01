import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/dueli.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/tema.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('kartica duela: dugme Igraj je usko, naslov ostaje u jednom redu', (tester) async {
    final t = KvizTema(const {'id': 'studio'});
    await tester.pumpWidget(
      MaterialApp(
        theme: t.themeData(),
        home: Scaffold(
          body: DuelCekaKartica(
            duel: const {'ime': '7of9', 'avatar': '🦊'},
            kada: 'upravo',
            igraj: () {},
          ),
        ),
      ),
    );
    final dugme = tester.getSize(find.widgetWithText(FilledButton, 'Igraj'));
    expect(dugme.width, lessThan(200));
    final naslov = tester.getSize(find.text('7of9 te izaziva'));
    expect(naslov.width, greaterThan(100));
  });

  testWidgets('opis posle otkrivanja se prikazuje', (tester) async {
    await tester.pumpWidget(
      TemaScope(
        builder: (c, t) => MaterialApp(
          home: const Scaffold(body: OpisOtkrivanja(opis: 'Ivo Andrić je dobio Nobelovu nagradu 1961.')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ivo Andrić je dobio Nobelovu nagradu 1961.'), findsOneWidget);
  });
}
