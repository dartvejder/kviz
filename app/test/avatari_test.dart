import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kviz/avatari.dart';

void main() {
  proveriIzvor();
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

/// Avatar je "lik.boja" (npr. hobotnica.7): kao goli tekst se ne sme prikazati nigde.
void proveriIzvor() {
  test('nijedan ekran ne prikazuje avatar kao goli tekst', () {
    final greske = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('avatari.dart')) continue;
      final s = f.readAsStringSync();
      for (final m in RegExp(r'Text\(\s*([^,()]*avatar[^,()]*)[,)]').allMatches(s)) {
        final arg = m.group(1)!;
        if (!arg.contains('emojiAvatara') && !arg.startsWith("'") && !arg.startsWith('const')) {
          greske.add('${f.path}: $arg');
        }
      }
      for (final m in RegExp(r"\$\{([^{}]*avatar[^{}]*)\}").allMatches(s)) {
        if (!m.group(1)!.contains('emojiAvatara')) greske.add('${f.path}: \${${m.group(1)}}');
      }
    }
    expect(greske, isEmpty);
  });
}
