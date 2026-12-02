import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kviz/api.dart';
import 'package:kviz/ekrani/istorija.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => Api.i.nalog = Nalog(id: 'a', token: 't', ime: 'Gladijator', avatar: '🦁'));

  final sad = DateTime.now().millisecondsSinceEpoch;
  final server = MockClient((r) async {
    final telo = r.url.path == '/api/istorija'
        ? {
            'jos': false,
            'zbir': {'partija': 2, 'pobeda': 1, 'tacnih': 15, 'pitanja': 20},
            'partije': [
              {
                'id': '11111111-1111-1111-1111-111111111111',
                'vrsta': 'soba',
                'kraj': sad,
                'poeni': 34,
                'tacnih': 9,
                'pitanja': 10,
                'detalji': true,
                'mesto': 1,
                'protivnici': [
                  {'ime': 'Ana', 'avatar': '🐮', 'poeni': 28},
                  {'ime': 'Marko', 'avatar': '🦊', 'poeni': 19},
                ],
              },
              {
                'id': '22222222-2222-2222-2222-222222222222',
                'vrsta': 'duel',
                'kraj': sad - 86400000,
                'poeni': 27,
                'tacnih': 9,
                'pitanja': 10,
                'detalji': true,
                'mesto': 1,
                'protivnici': [
                  {'ime': 'Marko', 'avatar': '🦊', 'poeni': 21},
                ],
              },
            ],
          }
        : {
            'id': '11111111-1111-1111-1111-111111111111',
            'vrsta': 'soba',
            'soba': 'K7QX2M',
            'kraj': sad,
            'brojPitanja': 1,
            'vreme': 15,
            'mesto': 1,
            'igraci': [
              {'id': 'a', 'ime': 'Gladijator', 'avatar': '🦁', 'poeni': 3, 'tacnih': 1, 'ja': true},
              {'id': 'b', 'ime': 'Ana', 'avatar': '🐮', 'poeni': -1, 'tacnih': 0},
            ],
            'pitanja': [
              {
                'id': 5,
                'oblast': 'Istorija',
                'tekst': 'Koje godine je počeo Prvi srpski ustanak?',
                'opcije': ['1815.', '1804.', '1789.', '1830.'],
                'tacan': 1,
                'odgovori': {'a': 1, 'b': 0},
              },
            ],
          };
    return http.Response(jsonEncode(telo), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });

  testWidgets('lista partija i detalji sa pitanjima', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await http.runWithClient(() => tester.pumpWidget(const MaterialApp(home: IstorijaEkran())), () => server);
    await tester.pumpAndSettle();
    expect(find.text('DANAS'), findsOneWidget);
    expect(find.text('JUČE'), findsOneWidget);
    expect(find.textContaining('Ana, Marko'), findsOneWidget);
    expect(find.text('Pobeda'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);

    await http.runWithClient(() async {
      await tester.tap(find.textContaining('Sa društvom ·'));
      await tester.pump();
    }, () => server);
    await tester.pumpAndSettle();
    expect(find.text('SA DRUŠTVOM · SOBA K7QX2M'), findsOneWidget);
    expect(find.text('Ti · Gladijator'), findsOneWidget);
    expect(find.text('Koje godine je počeo Prvi srpski ustanak?'), findsOneWidget);
    expect(find.text('1804.  (tvoj odgovor)'), findsOneWidget);
  });
}
