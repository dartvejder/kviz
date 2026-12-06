import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/ime.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ucitajImena);

  test('pravila za ime su ista kao na serveru', () {
    for (final ime in ['Marko', 'Đorđe Ćirić', 'Ana_92', 'Dr. Who', 'Јелена', 'Snalažljivi Krokodil', 'Badminton']) {
      expect(greskaImena(ime), isNull, reason: ime);
    }
    expect(greskaImena('Al'), contains('bar 3'));
    expect(greskaImena('Marko 🦊'), contains('slova'));
    expect(greskaImena('mail@me'), contains('linkove'));
    expect(greskaImena('Zovi 06412345'), contains('4 cifre'));
    expect(greskaImena('Mаrko'), contains('mešano'));
    expect(greskaImena('1234'), contains('slovo'));
    expect(greskaImena('Admin Marko'), contains('rezervisano'));
    expect(greskaImena('Kviz'), contains('rezervisano'));
    expect(greskaImena('Курац'), contains('nije dozvoljeno'));
    expect(greskaImena('j3b3m'), contains('nije dozvoljeno'));
    expect(ocistiIme('  Ma\u200Brko   Kraljević '), 'Marko Kraljević');
  });

  test('kockica bez interneta daje ispravno ime sa pridevom u rodu', () {
    final r = Random(7);
    for (var i = 0; i < 500; i++) {
      final ime = nasumicanPredlog(r);
      expect(greskaImena(ime), isNull, reason: ime);
    }
  });

  testWidgets('polje imena: kockica upiše predlog, greška se vidi dok kucaš', (t) async {
    final k = TextEditingController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: PoljeImena(kontroler: k, predlog: () async => 'Mudra Sova')),
    ));
    await t.tap(find.byKey(const Key('kockica-ime')));
    await t.pumpAndSettle();
    expect(k.text, 'Mudra Sova');
    await t.enterText(find.byKey(const Key('polje-imena')), 'Admin');
    await t.pump();
    expect(find.textContaining('rezervisano'), findsOneWidget);
  });
}
