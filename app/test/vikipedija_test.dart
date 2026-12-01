import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/ekrani/pregled.dart';

void main() {
  test('naslov sa Vikipedije se prikazuje latinicom', () {
    expect(latinica('Први светски рат'), 'Prvi svetski rat');
    expect(latinica('Љубљаница'), 'Ljubljanica');
    expect(latinica('Џорџ Лукас'), 'Džordž Lukas');
    expect(latinica('Gangnam Style'), 'Gangnam Style');
  });

  test('link vodi na stranicu latinicom', () {
    final u = stranicaVikipedije('Сарајевски атентат');
    expect(u.host, 'sr.wikipedia.org');
    expect(Uri.decodeComponent(u.path), '/sr-el/Сарајевски_атентат');
  });
}
