// Crtani avatari (decembar 2026). Isti spisak je na serveru (server/src/avatari.ts); test proverava da su isti.
//
// Avatar je jedan tekst "id.boja" (npr. "lisica.3"): lik sa slike assets/avatari/<id>.webp na krugu boje
// iz [bojeAvatara]. Stari avatari su emoji ("🦊") i crtaju se kao odgovarajući lik, sa bojom iz emoji-ja.
import 'package:flutter/material.dart';

class Lik {
  const Lik(this.id, this.emoji, this.ime, this.grupa, [this.znacka]);
  final String id, emoji, ime;

  /// 0 = Životinje, 1 = Mašta i more, 2 = Osvajaju se.
  final int grupa;

  /// Značka koja otključava lika (spisak u znacke.dart); bez nje je slobodan za sve.
  final String? znacka;
}

const likovi = <Lik>[
  Lik('lisica', '🦊', 'Lisica', 0),
  Lik('sova', '🦉', 'Sova', 0),
  Lik('lav', '🦁', 'Lav', 0),
  Lik('panda', '🐼', 'Panda', 0),
  Lik('zaba', '🐸', 'Žaba', 0),
  Lik('zmaj', '🐲', 'Zmaj', 1),
  Lik('tigar', '🐯', 'Tigar', 0),
  Lik('majmun', '🐵', 'Majmun', 0),
  Lik('koala', '🐨', 'Koala', 0),
  Lik('hobotnica', '🐙', 'Hobotnica', 1),
  Lik('jednorog', '🦄', 'Jednorog', 1),
  Lik('pingvin', '🐧', 'Pingvin', 0),
  Lik('kornjaca', '🐢', 'Kornjača', 0),
  Lik('dinosaurus', '🦖', 'Dinosaurus', 1),
  Lik('pcela', '🐝', 'Pčela', 0),
  Lik('delfin', '🐬', 'Delfin', 1),
  Lik('rak', '🦀', 'Rak', 1),
  Lik('vuk', '🐺', 'Vuk', 0),
  Lik('krava', '🐮', 'Krava', 0),
  Lik('prase', '🐷', 'Prase', 0),
  Lik('leptir', '🦋', 'Leptir', 0),
  Lik('bubamara', '🐞', 'Bubamara', 0),
  Lik('medved', '🐻', 'Medved', 0),
  Lik('zec', '🐰', 'Zec', 0),
  Lik('zirafa', '🦒', 'Žirafa', 0),
  Lik('macka', '🐱', 'Mačka', 0),
  Lik('pas', '🐶', 'Pas', 0),
  Lik('jez', '🦔', 'Jež', 0),
  Lik('rakun', '🦝', 'Rakun', 0),
  Lik('slon', '🐘', 'Slon', 0),
  Lik('papagaj', '🦜', 'Papagaj', 0),
  Lik('kit', '🐳', 'Kit', 1),
  Lik('ajkula', '🦈', 'Ajkula', 1),
  Lik('lama', '🦙', 'Lama', 0),
  Lik('flamingo', '🦩', 'Flamingo', 0),
  Lik('vanzemaljac', '👽', 'Vanzemaljac', 1),
  Lik('robot', '🤖', 'Robot', 1),
  Lik('duh', '👻', 'Duh', 1),
  // Osvajaju se značkama.
  Lik('orao', '🦅', 'Orao', 2, 'pobeda'),
  Lik('feniks', '🔥', 'Feniks', 2, 'savrseno'),
  Lik('vatreni_zmaj', '🐉', 'Vatreni zmaj', 2, 'zaredom10'),
  Lik('gepard', '🐆', 'Gepard', 2, 'munja'),
  Lik('tukan', '🐦', 'Tukan', 2, 'drustvo'),
  Lik('dabar', '🦫', 'Dabar', 2, 'tim'),
  Lik('kameleon', '🦎', 'Kameleon', 2, 'partija10'),
  Lik('beli_tigar', '🐅', 'Beli tigar', 2, 'partija100'),
  Lik('jelen', '🦌', 'Jelen', 2, 'izazov7'),
  Lik('zlatni_jednorog', '🌟', 'Zlatni jednorog', 2, 'izazov30'),
];

const grupeLikova = ['Životinje', 'Mašta i more', 'Osvajaju se'];

/// Boje pozadine (8): redni broj je deo avatara ("lisica.3").
const bojeAvatara = <Color>[
  Color(0xFFFFB27A), // narandžasta
  Color(0xFF9FD8FF), // plava
  Color(0xFFFFE27A), // žuta
  Color(0xFFB8EBA0), // zelena
  Color(0xFFF7A8D0), // roze
  Color(0xFFC9B6FF), // ljubičasta
  Color(0xFFF2F2F2), // bela
  Color(0xFF3B4FB8), // tamnoplava
];

final _poId = {for (final l in likovi) l.id: l};
final _poEmoji = {for (final l in likovi) l.emoji: l};

/// Prvi avatar novog igrača.
const prviAvatar = 'lisica.0';

/// Lik i boja iz teksta avatara; null kad to nije ni crtani ni stari emoji avatar.
(Lik, int)? rastaviAvatar(String? avatar) {
  if (avatar == null || avatar.isEmpty) return null;
  final m = RegExp(r'^([a-z_]+)\.(\d)$').firstMatch(avatar);
  if (m != null) {
    final lik = _poId[m.group(1)];
    final boja = int.parse(m.group(2)!);
    if (lik == null || boja >= bojeAvatara.length) return null;
    return (lik, boja);
  }
  final lik = _poEmoji[avatar];
  if (lik == null || lik.grupa == 2) return null;
  // Stari emoji avatar: boja uvek ista za isti emoji.
  return (lik, likovi.indexOf(lik) % bojeAvatara.length);
}

String avatarIz(Lik lik, int boja) => '${lik.id}.$boja';

/// Emoji za tekst (poruke, obaveštenja): "lisica.3" -> 🦊; ostalo ostaje kako jeste.
String emojiAvatara(String? avatar) => avatar == null ? '' : rastaviAvatar(avatar)?.$1.emoji ?? avatar;

/// Da li igrač sa ovim značkama sme da izabere lika.
bool otkljucan(Lik lik, Iterable<String> znacke) => lik.znacka == null || znacke.contains(lik.znacka);

/// Avatar u krugu: crtani lik na svojoj boji. Bilo šta drugo (npr. 🔔) se crta kao emoji.
/// [velicina] je kao veličina slova emoji-ja koji je ovde ranije stajao; krug je malo veći.
class AvatarSlika extends StatelessWidget {
  const AvatarSlika(this.avatar, {super.key, this.velicina = 26, this.boja});
  final String? avatar;
  final double velicina;

  /// Druga boja pozadine (npr. kad dvoje u istoj partiji imaju isti avatar).
  final int? boja;

  @override
  Widget build(BuildContext context) {
    final r = rastaviAvatar(avatar);
    final precnik = velicina * 1.3;
    if (r == null) {
      return SizedBox(
        width: precnik,
        height: precnik,
        child: Center(child: Text(avatar ?? '', style: TextStyle(fontSize: velicina))),
      );
    }
    return Semantics(
      label: r.$1.ime,
      image: true,
      child: Container(
        width: precnik,
        height: precnik,
        decoration: BoxDecoration(color: bojeAvatara[boja ?? r.$2], shape: BoxShape.circle),
        padding: EdgeInsets.all(precnik * .06),
        child: Image.asset(
          'assets/avatari/${r.$1.id}.webp',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => Center(child: Text(r.$1.emoji, style: TextStyle(fontSize: velicina * .8))),
        ),
      ),
    );
  }
}
