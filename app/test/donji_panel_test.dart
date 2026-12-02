import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kviz/ekrani/dueli.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('Izazovi prijatelje: dno panela je iznad navigacione trake', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(bottom: 144); // 48 dp traka
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => izazoviPrijatelje(c, 1, 10), child: const Text('otvori')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('otvori'));
    await tester.pumpAndSettle();
    final tekst = find.text('Za prijatelje koji još nisu u Kvizu.');
    expect(tekst, findsOneWidget);
    expect(tester.getBottomLeft(tekst).dy, lessThanOrEqualTo(780 - 48));
  });
}
