import 'package:flutter/material.dart';

import 'api.dart';
import 'avatari.dart';
import 'tema.dart';
import 'znacke.dart';

/// Izbor avatara na profilu: likovi po grupama, ispod red boja pozadine. Likovi iz grupe "Osvajaju se"
/// su zaključani dok igrač nema njihovu značku; dodir na zaključanog kaže šta treba uraditi.
class BiracAvatara extends StatefulWidget {
  const BiracAvatara({super.key, required this.avatar, required this.promena, this.znacke});

  /// Sadašnji avatar (može i stari emoji).
  final String avatar;
  final ValueChanged<String> promena;

  /// Značke igrača; null = učitava ih sa servera (novi igrač nema nijednu).
  final Set<String>? znacke;

  @override
  State<BiracAvatara> createState() => _BiracAvataraState();
}

class _BiracAvataraState extends State<BiracAvatara> {
  late Lik _lik;
  late int _boja;
  Set<String> _znacke = const {};
  Map<String, String> _opisi = const {};

  @override
  void initState() {
    super.initState();
    final r = rastaviAvatar(widget.avatar) ?? rastaviAvatar(prviAvatar)!;
    _lik = r.$1;
    _boja = r.$2;
    if (widget.znacke != null) {
      _znacke = widget.znacke!;
    } else if (Api.i.nalog != null) {
      Api.i.znacke().then((z) {
        if (!mounted) return;
        setState(() {
          _znacke = {for (final m in (z['moje'] as List? ?? const [])) (m as Map)['znacka'] as String};
          _opisi = {
            for (final s in (z['sve'] as List? ?? const [])) (s as Map)['id'] as String: s['opis'] as String? ?? '',
          };
        });
      }).catchError((_) {});
    }
  }

  void _izaberi(Lik lik, int boja) {
    setState(() {
      _lik = lik;
      _boja = boja;
    });
    widget.promena(avatarIz(lik, boja));
  }

  void _zakljucan(Lik lik) {
    final z = znacke[lik.znacka];
    final opis = _opisi[lik.znacka] ?? '';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${lik.ime} se osvaja značkom ${z?.$1 ?? '🏅'} ${z?.$2 ?? lik.znacka}.${opis.isEmpty ? '' : ' $opis'}',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    Widget lik(Lik l) {
      final moj = otkljucan(l, _znacke);
      final izabran = l.id == _lik.id;
      return Semantics(
        selected: izabran,
        button: true,
        label: moj ? l.ime : '${l.ime}, zaključan',
        child: InkWell(
          key: Key('avatar-${l.id}'),
          customBorder: const CircleBorder(),
          onTap: () => moj ? _izaberi(l, _boja) : _zakljucan(l),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: izabran ? t.primarna : Colors.transparent, width: 3),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: moj ? 1 : .35,
                  child: FittedBox(child: AvatarSlika(avatarIz(l, _boja), velicina: 40)),
                ),
                if (!moj)
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: t.povrsina2, shape: BoxShape.circle),
                      child: Icon(Icons.lock, size: 14, color: t.tekst),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Boja pozadine', style: t.tekstStil(velicina: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var b = 0; b < bojeAvatara.length; b++)
              Semantics(
                selected: b == _boja,
                button: true,
                label: 'Boja ${b + 1}',
                child: InkWell(
                  key: Key('boja-$b'),
                  customBorder: const CircleBorder(),
                  onTap: () => _izaberi(_lik, b),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: bojeAvatara[b],
                      shape: BoxShape.circle,
                      border: Border.all(color: b == _boja ? t.primarna : t.tekst.withValues(alpha: .25), width: b == _boja ? 3.5 : 1),
                    ),
                    child: b == _boja ? Icon(Icons.check, size: 18, color: Colors.black.withValues(alpha: .6)) : null,
                  ),
                ),
              ),
          ],
        ),
        for (var g = 0; g < grupeLikova.length; g++) ...[
          const SizedBox(height: 16),
          Text(grupeLikova[g], style: t.tekstStil(velicina: 14)),
          if (g == 2)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Svaki se otključava jednom značkom. Dodirni zaključanog da vidiš kojom.',
                style: t.tekstStil(velicina: 12, tezina: FontWeight.w500),
              ),
            ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 5,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [for (final l in likovi.where((l) => l.grupa == g)) lik(l)],
          ),
        ],
      ],
    );
  }
}
