import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/tokom_igre.dart';

Map<String, dynamic> stanje({bool otkriveno = false, Map<String, dynamic>? dzokeri}) => {
  'faza': otkriveno ? 'otkriveno' : 'pitanje',
  'kod': 'K7QX2M',
  'moderatorId': 'a',
  'opcije': {'vreme': 20, 'pauza': 5, 'brojPitanja': 10, 'oblasti': [], 'dzokeri': true},
  'igraci': [
    {'id': 'b', 'ime': 'Jelena', 'avatar': '🐼', 'poeni': 52, 'tacnih': 8, 'uIgri': true, 'odgovorio': true},
    {'id': 'a', 'ime': 'Marko', 'avatar': '🦊', 'poeni': 38, 'tacnih': 6, 'uIgri': true, 'dzokeri': ?dzokeri},
  ],
  'pitanje': {
    'n': 3,
    'ukupno': 10,
    'oblast': 'Književnost',
    'tekst': 'Ko je napisao roman „Na Drini ćuprija“?',
    'opcije': ['Ivo Andrić', 'Meša Selimović', 'Branko Ćopić', 'Miloš Crnjanski'],
    'krajU': DateTime.now().millisecondsSinceEpoch + 12000,
    if (otkriveno) ...{
      'tacan': 0,
      'poeni': {'b': 4, 'a': -1},
    },
  },
};

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'Marko', avatar: '🦊');
    TokomIgre.i.lista.value = const [];
  });

  Future<void> prikazi(WidgetTester tester, Map<String, dynamic> s) async {
    tester.view.physicalSize = const Size(720, 1480);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final soba = Soba('K7QX2M', Api.i.nalog!, povezi: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PitanjeView(s: s, soba: soba, sakriveno: const {}),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('pitanje: moji poeni i mesto gore, džokeri ispod odgovora', (tester) async {
    await prikazi(tester, stanje(dzokeri: {'pola': true}));
    expect(find.text('2. od 2'), findsOneWidget);
    expect(find.text('Ti'), findsOneWidget);
    final odgovorD = tester.getBottomLeft(find.text('Miloš Crnjanski')).dy;
    final pitanje = tester.getTopLeft(find.textContaining('Na Drini')).dy;
    expect(tester.getTopLeft(find.text('Jelena')).dy, lessThan(pitanje));
    expect(tester.getTopLeft(find.byKey(const Key('dzoker-pola'))).dy, greaterThan(odgovorD));
    expect(find.text('iskorišćen'), findsOneWidget);
    expect(find.text('dupli poeni'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('otkrivanje: promena poena u redu igrača, bez džokera', (tester) async {
    await prikazi(tester, stanje(otkriveno: true));
    expect(find.text('+4'), findsOneWidget);
    expect(find.text('-1'), findsOneWidget);
    expect(find.byKey(const Key('dzoker-pola')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('zvonce i "Dok si igrao": poziv čeka, "Uđi" vodi u sobu', (tester) async {
    String? usao;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [ZvonceIgre(onUdji: (k) => usao = k)]),
          body: DokSiIgrao(onUdji: (k) => usao = k),
        ),
      ),
    );
    expect(find.byKey(const Key('zvonce-igre')), findsNothing);
    expect(find.byKey(const Key('dok-si-igrao')), findsNothing);

    TokomIgre.i.dodaj(const Propusteno(tekst: 'Jelena te zove u sobu K4PR9T', kod: 'K4PR9T'));
    TokomIgre.i.dodaj(const Propusteno(tekst: 'Ana je sada u tvom krugu prijatelja.', avatar: '🐢'));
    await tester.pump();
    expect(find.byKey(const Key('zvonce-igre')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('Uđi'));
    await tester.pump();
    expect(usao, 'K4PR9T');
    expect(TokomIgre.i.lista.value, hasLength(1));
  });

  testWidgets('„Ne znam“: šalje preskok i više ne nudi odgovore', (tester) async {
    await prikazi(tester, stanje());
    expect(find.byKey(const Key('ne-znam')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('ne-znam')));
    await tester.tap(find.byKey(const Key('ne-znam')));
    await tester.pump();
    expect(find.byKey(const Key('ne-znam')), findsNothing);
    expect(find.textContaining('Zaključano'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('„Igraj sam“: ekran se otvara odmah, a greška vraća nazad sa porukom', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const Text('početna');
            },
          ),
        ),
      ),
    );
    Navigator.of(ctx).push(
      MaterialPageRoute(
        builder: (_) => NovaSolo(
          napravi: () => Future.delayed(const Duration(milliseconds: 300), () => throw Exception('Nema veze')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Pripremam pitanja…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('početna'), findsOneWidget);
    expect(find.textContaining('Nema veze'), findsOneWidget);
  });

  test('ekran igre: brojač ostaje otvoren dok se „Igraj ponovo“ menja sobu', () {
    expect(TokomIgre.i.uIgri, isFalse);
    TokomIgre.i.otvorenEkranIgre();
    TokomIgre.i.otvorenEkranIgre(); // nova soba pre nego što se stara zatvori
    TokomIgre.i.zatvorenEkranIgre();
    expect(TokomIgre.i.uIgri, isTrue);
    TokomIgre.i.zatvorenEkranIgre();
    TokomIgre.i.zatvorenEkranIgre();
    expect(TokomIgre.i.uIgri, isFalse);
  });
}
