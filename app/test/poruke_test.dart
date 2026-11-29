import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/poruke.dart';
import 'package:kviz/tema.dart';

Future<void> kartica(WidgetTester tester, Map<String, dynamic> p) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: KarticaPoruke(p: p, tema: KvizTema(const {'id': 'studio'})),
    ),
  ),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('nepročitano obaveštenje ima tačku', (tester) async {
    await kartica(tester, {
      'tag': 'prijatelj-x',
      'naslov': 'Novi prijatelj u Kvizu',
      'tekst': '🦊 Pera je prihvatio tvoj zahtev: sada ste prijatelji.',
      'podaci': {'tip': 'prijatelj'},
      'vreme': DateTime.now().millisecondsSinceEpoch,
      'novo': true,
    });
    expect(find.text('Novi prijatelj u Kvizu'), findsOneWidget);
    expect(find.byKey(const ValueKey('novo')), findsOneWidget);
    expect(find.text('upravo'), findsOneWidget);
  });

  testWidgets('pročitano nema tačku', (tester) async {
    await kartica(tester, {
      'tag': 'poziv-ABCDEF',
      'naslov': 'Pera te zove u Kviz',
      'tekst': 'Soba ABCDEF te čeka.',
      'podaci': {'tip': 'poziv', 'kod': 'ABCDEF'},
      'vreme': 0,
      'novo': false,
    });
    expect(find.byKey(const ValueKey('novo')), findsNothing);
  });

  test('vreme obaveštenja', () {
    final sad = DateTime(2026, 11, 29, 22);
    int pre(Duration d) => sad.subtract(d).millisecondsSinceEpoch;
    expect(kadaPoruka(pre(const Duration(minutes: 5)), sad), 'pre 5 min');
    expect(kadaPoruka(pre(const Duration(hours: 3)), sad), 'pre 3 h');
    expect(kadaPoruka(pre(const Duration(hours: 30)), sad), 'juče');
    expect(kadaPoruka(DateTime(2026, 11, 12, 10).millisecondsSinceEpoch, sad), '12. 11.');
  });
}
