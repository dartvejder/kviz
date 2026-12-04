import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/reklame.dart';

void main() {
  test('probni baner samo u režimu "proba", pravi tek kad postoji ad unit', () {
    expect(jedinicaBanera('proba', android: true), 'ca-app-pub-3940256099942544/6300978111');
    expect(jedinicaBanera('proba', android: false), 'ca-app-pub-3940256099942544/2934735716');
    expect(jedinicaBanera('ne', android: true), isNull);
    expect(jedinicaBanera(null, android: false), isNull);
    expect(jedinicaBanera('prave', android: true), isNull);
  });
}
