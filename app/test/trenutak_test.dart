import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/ekrani/igra.dart';

Map<String, dynamic> stanje(List<(String, int, int?)> igraci, {int tacan = 0, int n = 2, int ukupno = 10}) => {
  'igraci': [
    for (final (id, poeni, _) in igraci)
      {'id': id, 'ime': id.toUpperCase(), 'avatar': '🦊', 'poeni': poeni, 'uIgri': true},
  ],
  'pitanje': {
    'n': n,
    'ukupno': ukupno,
    'tacan': tacan,
    'odgovori': {
      for (final (id, _, izbor) in igraci) id: ?izbor,
    },
    'poeni': {
      for (final (id, _, izbor) in igraci)
        if (izbor != null) id: izbor == tacan ? 10 : 0,
    },
  },
};

void main() {
  test('preuzimam vođstvo', () {
    // a je imao 20, b 15; b tačno (+10) -> 25, a netačno -> 20.
    final t = trenutakOtkrivanja(stanje([('a', 20, 1), ('b', 25, 0)]), 'b');
    expect(t?.vodstvo, true);
    expect(t?.tekst, 'Jedini si znao i preuzimaš vođstvo!');
  });
  test('jedini znao i vodi i dalje', () {
    final t = trenutakOtkrivanja(stanje([('a', 40, 0), ('b', 10, 1), ('c', 5, 2)]), 'a');
    expect(t?.tekst, 'Jedini si znao!');
  });
  test('svi pogrešili', () {
    expect(trenutakOtkrivanja(stanje([('a', 10, 1), ('b', 5, 2)]), 'a')?.tekst, 'Svi ste pogrešili');
  });
  test('drugi preuzima vođstvo', () {
    expect(trenutakOtkrivanja(stanje([('a', 20, 1), ('b', 25, 0), ('c', 25, 0)]), 'a'), isNull);
    expect(trenutakOtkrivanja(stanje([('a', 20, 1), ('b', 25, 0), ('c', 3, 1)]), 'a')?.tekst, 'B preuzima vođstvo');
  });
  test('blizu prvog mesta', () {
    // a 30 -> 30 (netačno), b 20 -> 28 (tačno, ali sa 8 poena po pitanju zbog vremena).
    final s = stanje([('a', 30, 1), ('b', 28, 0), ('c', 0, 0)]);
    (s['pitanje']['poeni'] as Map)['b'] = 8;
    expect(trenutakOtkrivanja(s, 'b')?.tekst, 'Samo 2 poena do prvog mesta!');
  });
  test('sam u igri: ništa', () {
    expect(trenutakOtkrivanja(stanje([('a', 10, 0)]), 'a'), isNull);
  });
}
