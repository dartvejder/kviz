import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/uvod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('uvod: listanje do kraja i zatvaranje', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: UvodEkran()));
    expect(find.text(straneUvoda.first.naslov), findsOneWidget);
    for (var i = 1; i < straneUvoda.length; i++) {
      await tester.tap(find.byKey(const Key('uvod-dalje')));
      // Poslednji ekran ima animaciju koja se ponavlja, pa bez pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(straneUvoda[i].naslov), findsOneWidget);
    }
    expect(find.text('Neka kviz počne!'), findsOneWidget);
    expect(find.text('+3'), findsNothing);
    expect(find.byType(Prenos), findsOneWidget);
  });

  testWidgets('uvod se sam otvara samo prvi put', (tester) async {
    SharedPreferences.setMockInitialValues({});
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
    UvodEkran.prviPut(ctx);
    await tester.pumpAndSettle();
    expect(find.byType(UvodEkran), findsOneWidget);
    Navigator.of(tester.element(find.byType(UvodEkran))).pop();
    await tester.pumpAndSettle();
    UvodEkran.prviPut(ctx);
    await tester.pumpAndSettle();
    expect(find.byType(UvodEkran), findsNothing);
  });
}
