import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/igra.dart';
import 'package:kviz/nepoznati.dart';
import 'package:kviz/prisustvo.dart';
import 'package:kviz/u_kvizu.dart';

import 'tokom_igre_test.dart' show stanje;

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'Marko', avatar: '🦊')..nadimak = 'Lukavi Ris';
    Prisustvo.i.iskljuci();
  });

  test('broj ljudi i ko traži partiju (samo kad sam dostupan)', () {
    final p = Prisustvo.i;
    p.primi({'t': 'broj', 'n': 4});
    expect(p.broj.value, 4);
    // Nisam dostupan: zahtev se ne pamti.
    p.primi({'t': 'trazi', 'k': 'x', 'avatar': '🦁', 'nadimak': 'Hrabri Lav', 'za': 12000});
    expect(p.traze.value, isEmpty);
  });

  test('odgovor poslat bez veze ide ponovo samo na isto, još otvoreno pitanje', () {
    final odgovor = {'t': 'odgovor', 'pitanje': 3, 'izbor': 1};
    final s = stanje();
    expect(Soba.zaPonovnoSlanje([odgovor], s, 'a'), [odgovor]);
    // Server ga je ipak primio.
    expect(Soba.zaPonovnoSlanje([odgovor], s, 'b'), isEmpty);
    // Pitanje je u međuvremenu otkriveno ili je sledeće.
    expect(Soba.zaPonovnoSlanje([odgovor], stanje(otkriveno: true), 'a'), isEmpty);
    expect(
      Soba.zaPonovnoSlanje(
        [
          {...odgovor, 'pitanje': 2},
        ],
        s,
        'a',
      ),
      isEmpty,
    );
  });

  testWidgets('„Nema veze, povezujem…“ tek posle kratkog prekida', (tester) async {
    final povezan = ValueNotifier(true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VezaTraka(povezan: povezan)),
      ),
    );
    povezan.value = false;
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Nema veze, povezujem…'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Nema veze, povezujem…'), findsOneWidget);
    povezan.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Nema veze, povezujem…'), findsNothing);
  });

  testWidgets('igrač bez veze je prigušen u redu poena', (tester) async {
    final s = stanje();
    (s['igraci'] as List)[0]['povezan'] = false;
    (s['igraci'] as List)[0]['odgovorio'] = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TrakaPoena(s: s)),
      ),
    );
    expect(tester.widget<Opacity>(find.byKey(const Key('clan-b'))).opacity, lessThan(1));
    expect(tester.widget<Opacity>(find.byKey(const Key('clan-a'))).opacity, 1);
    expect(find.byIcon(Icons.wifi_off), findsOneWidget);
  });

  testWidgets('„traži partiju“: Igraj, a zatvara se sam kad zahtev nestane', (tester) async {
    Nepoznati.i.ukljuceno = true;
    // Bez naloga nema povezivanja; ostaje samo "dostupan".
    final nalog = Api.i.nalog;
    Api.i.nalog = null;
    Prisustvo.i.ukljuci(dostupan: true);
    Api.i.nalog = nalog;
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    Prisustvo.i.primi({'t': 'trazi', 'k': 'x', 'avatar': '🦁', 'nadimak': 'Hrabri Lav', 'za': 12000});
    final z = Prisustvo.i.traze.value.single;
    bool? igraj;
    nekoTrazi(ctx, z).then((v) => igraj = v);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hrabri Lav traži partiju'), findsOneWidget);
    expect(find.textContaining('Lukavi Ris'), findsOneWidget);
    await tester.tap(find.byKey(const Key('trazi-igraj')));
    await tester.pumpAndSettle();
    expect(igraj, true);

    Prisustvo.i.primi({'t': 'trazi', 'k': 'y', 'avatar': '🐬', 'nadimak': 'Veseli Delfin', 'za': 12000});
    nekoTrazi(ctx, Prisustvo.i.traze.value.last).then((v) => igraj = v);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Veseli Delfin traži partiju'), findsOneWidget);
    Prisustvo.i.primi({'t': 'trazi-kraj', 'k': 'y'});
    await tester.pumpAndSettle();
    expect(find.text('Veseli Delfin traži partiju'), findsNothing);
    expect(igraj, false);
  });

  testWidgets('„Sada u Kvizu“: prijatelji sa imenom i Pozovi, ostali samo nadimak', (tester) async {
    late BuildContext ctx;
    Map<String, dynamic>? pozvan;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    prikaziKoJeTu(
      ctx,
      ucitaj: () async => {
        'prijatelji': [
          {'id': 'f1', 'ime': 'Jelena', 'avatar': '🐼'},
        ],
        'ostali': [
          {'avatar': '🦁', 'nadimak': 'Hrabri Lav'},
        ],
        'skriveni': 2,
      },
      onPozovi: (p) => pozvan = p,
      onBrza: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text('Jelena'), findsOneWidget);
    expect(find.text('Hrabri Lav'), findsOneWidget);
    expect(find.textContaining('Još 2 igrača'), findsOneWidget);
    expect(find.text('Brza igra sa njima'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pozovi-f1')));
    await tester.pumpAndSettle();
    expect(pozvan?['id'], 'f1');
  });
}
