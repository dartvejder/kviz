import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/pozivnica.dart';

void main() {
  test('kod iz linka pozivnice', () {
    expect(kodIzLinka(Uri.parse('https://kviz.dartchat.trade/i/k7qx2m')), 'K7QX2M');
    expect(kodIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M/')), 'K7QX2M');
    expect(kodIzLinka(Uri.parse('https://drugo.rs/i/K7QX2M')), isNull);
    expect(kodIzLinka(Uri.parse('https://kviz.dartchat.trade/i/IIIIII')), isNull);
  });
  test('link pozivnice', () => expect(linkPozivnice('K7QX2M'), 'https://kviz.dartbyte.app/i/K7QX2M'));
  test('pozivnica iz linka, i sa starim fragmentom', () {
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/k7qx2m#dc=abc'))!.kod, 'K7QX2M');
    expect(pozivnicaIzLinka(Uri.parse('https://drugo.rs/i/K7QX2M')), isNull);
  });
  test('kratak link nosi slovo onoga ko ga deli', () {
    expect(linkPozivnice('K7QX2M', slot: 'B'), 'https://kviz.dartbyte.app/i/K7QX2M/B');
    expect(linkPozivnice('K7QX2M', slot: '1'), 'https://kviz.dartbyte.app/i/K7QX2M');
    final k = pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M/b'))!;
    expect(k.kod, 'K7QX2M');
    expect(k.od, 'B');
    expect(mojSlot(null), isNull);
  });
  test('stari link nosi onoga ko ga deli', () {
    final p = pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M?od=ab-12'))!;
    expect(p.kod, 'K7QX2M');
    expect(p.od, 'ab-12');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M'))!.od, isNull);
  });
  test('lični link', () {
    final p = pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/p/abcd2345'))!;
    expect(p.licni, 'ABCD2345');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/p/ABCD0000')), isNull);
  });
  test('stari link nosi i lični kod za kasnije prijateljstvo', () {
    final p = pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M?od=ab-12&l=abcd2345'))!;
    expect(p.licniOd, 'ABCD2345');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/i/K7QX2M?l=xx'))!.licniOd, isNull);
  });
  test('duel link', () {
    expect(linkDuela(42, od: 'ab', licni: 'ABCD2345'), 'https://kviz.dartbyte.app/d/42?od=ab&l=ABCD2345');
    final p = pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/d/42?l=abcd2345'))!;
    expect(p.duel, 42);
    expect(p.licniOd, 'ABCD2345');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartchat.trade/d/x')), isNull);
  });
  test('oba domena otvaraju aplikaciju', () {
    expect(kodIzLinka(Uri.parse('https://kviz.dartbyte.app/i/k7qx2m')), 'K7QX2M');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartbyte.app/p/abcd2345'))!.licni, 'ABCD2345');
    expect(pozivnicaIzLinka(Uri.parse('https://kviz.dartbyte.app/d/42'))!.duel, 42);
    expect(kodIzLinka(Uri.parse('https://drugi.sajt/i/K7QX2M')), isNull);
  });
}
