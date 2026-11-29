import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/ponavljanje.dart';

Map<String, dynamic> q(int id, int? moj) => {
  'id': id,
  'tacan': 1,
  'odgovori': {'a': moj},
};

void main() {
  test('greške: nove napred, tačne ispadaju', () {
    final l = Greske.novaLista(['5', '6'], [q(1, 0), q(5, 1), q(7, null), q(8, 1)], 'a');
    expect(l, ['1', '7', '6']);
  });
  test('tema nedelje se menja ponedeljkom', () {
    final o = ['C', 'A', 'B'];
    expect(temaNedelje(o, DateTime(2026, 11, 30)), temaNedelje(o, DateTime(2026, 12, 6)));
    expect(temaNedelje(o, DateTime(2026, 11, 30)) == temaNedelje(o, DateTime(2026, 12, 7)), isFalse);
  });
  test('deljenje izazova', () {
    final t = tekstIzazova([q(1, 1), q(2, 0), q(3, null)], 'a', 42, DateTime(2026, 11, 30), link: 'L');
    expect(t, contains('🟩🟥⬜'));
    expect(t, contains('1/3 tačnih · 42 poena'));
    expect(t, contains('30. 11.'));
  });
}
