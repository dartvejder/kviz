import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kviz/api.dart';
import 'package:kviz/nepoznati.dart';
import 'package:kviz/zvuk.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() {
    Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'A', avatar: '🦊');
    Zvuk.i.zvuk = false; // bez audio plugina u testovima
  });

  // Server drži igrača u redu (niko ne stiže), pa vraća prazan kod.
  final server = MockClient((r) async {
    if (r.method == 'POST') await Future<void>.delayed(const Duration(seconds: 3));
    return http.Response('{"kod":null}', 200, headers: {'content-type': 'application/json'});
  });

  Future<List<IshodBrze?>> otvori(WidgetTester tester) async {
    final ishodi = <IshodBrze?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => http.runWithClient(() async => ishodi.add(await nadjiProtivnike(c)), () => server),
                child: const Text('Brza igra'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Brza igra'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('brza-trazim')), findsOneWidget);
    expect(find.textContaining('Igraš kao'), findsOneWidget);
    return ishodi;
  }

  testWidgets('sistemsko Nazad dok traži: odustaje i ostaje na početnom ekranu (bez crnog ekrana)', (tester) async {
    final ishodi = await otvori(tester);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('brza-trazim')), findsNothing);
    expect(find.text('Brza igra'), findsOneWidget);
    expect(ishodi, [null]);
  });

  testWidgets('Odustani zatvara samo dijalog', (tester) async {
    final ishodi = await otvori(tester);
    await tester.tap(find.byKey(const Key('brza-odustani')));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('brza-trazim')), findsNothing);
    expect(find.text('Brza igra'), findsOneWidget);
    expect(ishodi, [null]);
  });
}
