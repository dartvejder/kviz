import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/revans.dart';

Map<String, dynamic> igrac(String id, int poeni, {bool povezan = true}) => {
  'id': id,
  'ime': 'Igrač $id',
  'avatar': '🦊',
  'spreman': true,
  'uIgri': true,
  'poeni': poeni,
  'tacnih': 2,
  'povezan': povezan,
  'zaredom': 0,
};

Map<String, dynamic> kraj(
  Map<String, bool> glasovi, {
  String mod = 'a',
  bool dPovezan = true,
  String? sledeca,
  int revansU = 0,
}) => {
  'faza': 'kraj',
  'moderatorId': mod,
  'opcije': {'vreme': 20, 'brojPitanja': 10, 'oblasti': []},
  'igraci': [igrac('a', 9), igrac('b', 7), igrac('c', 5), igrac('d', 3, povezan: dPovezan)],
  'glasovi': glasovi,
  'revansU': revansU,
  'sledeca': sledeca,
};

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'A', avatar: '🦊'));

  test('prelazi u revanš svako ko nije rekao ne', () {
    expect(prelaziURevans(kraj({}, sledeca: 'NOVA12'), 'a'), isTrue);
    expect(prelaziURevans(kraj({'a': true}, sledeca: 'NOVA12'), 'a'), isTrue);
    expect(prelaziURevans(kraj({'a': false}, sledeca: 'NOVA12'), 'a'), isFalse);
    expect(prelaziURevans(kraj({'a': true}), 'a'), isFalse);
    // Stari server (bez glasanja): kao i do sad, svi prelaze.
    expect(prelaziURevans({'faza': 'kraj', 'sledeca': 'NOVA12'}, 'a'), isTrue);
  });

  test('glasanje samo kad server zna za njega i ima bar dvoje ljudi', () {
    expect(imaGlasanje(kraj({})), isTrue);
    expect(
      imaGlasanje({
        'igraci': [igrac('a', 1), igrac('b', 1)],
      }),
      isFalse,
    );
    expect(
      imaGlasanje({
        'glasovi': {},
        'igraci': [igrac('a', 1)],
      }),
      isFalse,
    );
    expect(imaGlasanje({...kraj({}), 'izazov': '2026-12-05'}), isFalse);
  });

  testWidgets('kraj: svi vide ko je za, ko izašao; moderator kreće sa onima koji su za', (tester) async {
    final soba = Soba('ABCDEF', Api.i.nalog!, povezi: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Kraj(s: kraj({'b': true, 'c': false}, dPovezan: false), soba: soba, moderator: true, solo: false),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.scrollUntilVisible(find.byKey(const Key('revans-kreni')), 200);
    expect(find.text('✅ Igram'), findsOneWidget);
    expect(find.text('❌ Ne ovaj put'), findsOneWidget);
    expect(find.text('🚪 Izašao'), findsOneWidget);
    expect(find.text('⏳ Odlučuje…'), findsOneWidget);
    expect(find.byKey(const Key('revans-da')), findsOneWidget);
    expect(find.text('Kreni sa 2 igrača'), findsOneWidget);
    // Stari tekst "Kad moderator pokrene revanš..." i staro dugme više ne stoje.
    expect(find.text('Revanš'), findsNothing);
  });

  testWidgets('svi su za: odbrojavanje, bez dugmeta za pokretanje', (tester) async {
    final soba = Soba('ABCDEF', Api.i.nalog!, povezi: false);
    final za = DateTime.now().millisecondsSinceEpoch + 3000;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Kraj(
            s: kraj({'a': true, 'b': true, 'c': true}, dPovezan: false, revansU: za),
            soba: soba,
            moderator: false,
            solo: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.scrollUntilVisible(find.byKey(const Key('revans-odbrojavanje')), 200);
    expect(find.text('Svi su za! 🎉'), findsOneWidget);
    expect(find.byKey(const Key('revans-kreni')), findsNothing);
    expect(find.byKey(const Key('revans-ipak-ne')), findsOneWidget);
  });

  testWidgets('rekao sam ne, ostali su otišli: mogu da se predomislim', (tester) async {
    final soba = Soba('ABCDEF', Api.i.nalog!, povezi: false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Kraj(
            s: kraj({'a': false, 'b': true}, mod: 'b', sledeca: 'NOVA12'),
            soba: soba,
            moderator: false,
            solo: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.scrollUntilVisible(find.byKey(const Key('revans-ipak-da')), 200);
    expect(find.text('Ipak igram'), findsOneWidget);
    expect(find.text('Revanš je počeo'), findsOneWidget);
  });
}
