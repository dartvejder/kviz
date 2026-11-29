import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/igra.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('postolje: četvorocifreni poeni ne izlaze iz kartice ni uz krupna slova', (tester) async {
    final igraci = [
      {'ime': 'Dart', 'avatar': '🦖', 'ukupno': 1109},
      {'ime': 'Lalala', 'avatar': '🦒', 'ukupno': 1054},
      {'ime': 'Aca', 'avatar': '🦊', 'ukupno': 1038},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(1.4)),
          child: Scaffold(
            body: Postolje(igraci: igraci, mesta: const [1, 2, 3], poeni: 'ukupno'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('1038'), findsOneWidget);
    // Stepenici ostaju: prvi je viši od drugog, drugi od trećeg.
    final h = [
      for (final ime in ['Dart', 'Lalala', 'Aca']) tester.getTopLeft(find.text(ime)).dy,
    ];
    expect(h[0] < h[1] && h[1] < h[2], isTrue);
  });
}
