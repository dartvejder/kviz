import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/prijatelji.dart';
import 'package:kviz/ekrani/profil.dart' show imaSlovo;

void main() {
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

  test('ime mora da ima bar jedno slovo ili cifru', () {
    expect(imaSlovo('🧎🏾'), isFalse);
    expect(imaSlovo('★ ★'), isFalse);
    expect(imaSlovo('Đorđe'), isTrue);
    expect(imaSlovo('🦊 7'), isTrue);
  });
}
