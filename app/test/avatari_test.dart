import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/avatari.dart';

void main() {
  test('crtani i stari emoji avatari', () {
    expect(rastaviAvatar('lisica.3')!.$1.id, 'lisica');
    expect(rastaviAvatar('lisica.3')!.$2, 3);
    expect(rastaviAvatar('lisica.9'), isNull);
    expect(rastaviAvatar('🦊')!.$1.id, 'lisica');
    expect(rastaviAvatar('🔔'), isNull);
    expect(emojiAvatara('sova.1'), '🦉');
    expect(emojiAvatara('🐼'), '🐼');
    final orao = likovi.firstWhere((l) => l.id == 'orao');
    expect(otkljucan(orao, const []), isFalse);
    expect(otkljucan(orao, const ['pobeda']), isTrue);
  });

  testWidgets('AvatarSlika crta sliku za crtani avatar, a tekst za ostalo', (t) async {
    await t.pumpWidget(const MaterialApp(home: Row(children: [AvatarSlika('panda.2'), AvatarSlika('🔔')])));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('🔔'), findsOneWidget);
  });
}
