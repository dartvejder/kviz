import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/ekrani/igra.dart';

void main() {
  test('Zatvorena veza sa sobom: razlog sa servera, ili poruka po kodu', () {
    expect(porukaZatvaranja(4004, 'Soba ne postoji ili je istekla.'), 'Soba ne postoji ili je istekla.');
    expect(porukaZatvaranja(4003, 'Soba je puna.'), 'Soba je puna.');
    expect(porukaZatvaranja(4004, ''), 'Soba ne postoji ili je istekla.');
    expect(porukaZatvaranja(4001, null), 'Soba je istekla.');
    expect(porukaZatvaranja(4000, null), 'Ušao si u ovu sobu sa drugog uređaja.');
  });
}
