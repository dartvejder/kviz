import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/prijave.dart';
import 'package:kviz/tema.dart';

Future<void> kartica(WidgetTester tester, Map<String, dynamic> p) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: KarticaPrijave(p: p, tema: KvizTema(const {'id': 'studio'})),
    ),
  ),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('prihvaćena prijava pitanja sa komentarom moderatora', (tester) async {
    await kartica(tester, {
      'vrsta': 'pitanje',
      'naslov': 'Kako se zove pomeranje kontinenata?',
      'razlog': 'nejasno',
      'napomena': 'tektonske ploče su uzrok',
      'vreme': 1764000000000,
      'stanje': 'prihvacena',
      'komentar': 'Hvala, pitanje je ispravljeno.',
      'odluka_vreme': 1764100000000,
    });
    expect(find.text('Prihvaćena'), findsOneWidget);
    expect(find.text('Odgovor moderatora'), findsOneWidget);
    expect(find.text('Hvala, pitanje je ispravljeno.'), findsOneWidget);
    expect(find.textContaining('Pitanje je nejasno'), findsOneWidget);
  });

  testWidgets('prijava igrača na čekanju nema odgovor', (tester) async {
    await kartica(tester, {
      'vrsta': 'igrac',
      'naslov': 'Pera',
      'avatar': '🦊',
      'razlog': 'ime',
      'napomena': '',
      'vreme': 1764000000000,
      'stanje': 'ceka',
      'komentar': '',
    });
    expect(find.text('Na čekanju'), findsOneWidget);
    expect(find.text('🦊 Pera'), findsOneWidget);
    expect(find.text('Odgovor moderatora'), findsNothing);
  });

  testWidgets('admin kartica pokazuje pitanje, tačan odgovor i ko je prijavio', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminKartica(
            tema: KvizTema(const {'id': 'studio'}),
            p: const {
              'vrsta': 'pitanje',
              'cilj': '2797',
              'pitanje': {
                'oblast': 'Nauka',
                'tekst': 'Kako se zove pomeranje kontinenata?',
                'tacan': 'Tektonika ploča',
                'netacni': ['Erozija', 'Vulkanizam', 'Sedimentacija'],
              },
              'prijavio': 'm',
              'prijavio_ime': 'Marko',
              'prijavio_avatar': '🐼',
              'razlog': 'nejasno',
              'napomena': '',
              'vreme': 1764000000000,
              'stanje': 'ceka',
              'komentar': '',
            },
          ),
        ),
      ),
    );
    expect(find.text('Na čekanju'), findsOneWidget);
    expect(find.text('✓ Tektonika ploča'), findsOneWidget);
    expect(find.textContaining('Marko'), findsOneWidget);
  });

  testWidgets('dijalog odluke za igrača nudi mere', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OdlukaDijalog(p: {'vrsta': 'igrac', 'komentar': ''})),
      ),
    );
    expect(find.text('Sakrij ime (bira novo)'), findsOneWidget);
    expect(find.text('Zabrani nalog'), findsOneWidget);
  });
}
