import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/pregled.dart';
import 'package:kviz/tema.dart';

Map<String, dynamic> pitanje({String? opis}) => {
  'id': 1,
  'oblast': 'Istorija',
  'tekst': 'Ko su osnivači Rima?',
  'opcije': ['Romul i Rem', 'B', 'C', 'D'],
  'tacan': 0,
  'odgovori': {'a': 0},
  'vikipedija': ['Ромул и Рем'],
  'opis': ?opis,
};

Future<void> prikazi(WidgetTester tester, Map<String, dynamic> p) => tester.pumpWidget(
  TemaScope(
    builder: (context, t) => MaterialApp(theme: t.themeData(), home: PregledEkran(pregled: [p])),
  ),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'A', avatar: '🦊'));

  testWidgets('opis ima prednost nad Vikipedijom', (tester) async {
    await prikazi(tester, pitanje(opis: 'Othranila ih je vučica.'));
    await tester.pumpAndSettle();
    expect(find.text('Othranila ih je vučica.'), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
    expect(find.byTooltip('Pročitaj više'), findsNothing);
  });

  testWidgets('bez opisa idu stranice sa Vikipedije', (tester) async {
    await prikazi(tester, pitanje());
    await tester.pumpAndSettle();
    expect(find.text('Romul i Rem', skipOffstage: false), findsWidgets);
    expect(find.byType(ActionChip), findsOneWidget);
  });

  test('naslov sa Vikipedije se prikazuje latinicom', () {
    expect(latinica('Први светски рат'), 'Prvi svetski rat');
    expect(latinica('Љубљаница'), 'Ljubljanica');
    expect(latinica('Џорџ Лукас'), 'Džordž Lukas');
    expect(latinica('Gangnam Style'), 'Gangnam Style');
  });

  test('link vodi na stranicu latinicom', () {
    final u = stranicaVikipedije('Сарајевски атентат');
    expect(u.host, 'sr.wikipedia.org');
    expect(Uri.decodeComponent(u.path), '/sr-el/Сарајевски_атентат');
  });
}
