import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Brza igra sa nepoznatima: uključuje se u Podešavanjima (podrazumevano isključeno).
/// Nema spiska ljudi na mreži: igrač ulazi u red, a server spoji 2 do 6 igrača u novu sobu,
/// gde se vidi samo avatar i nadimak koji je igrač izabrao sa liste. Takva partija ne pravi prijateljstvo.
class Nepoznati {
  Nepoznati._();
  static final Nepoznati i = Nepoznati._();

  bool ukljuceno = false;

  Future<void> ucitaj() async {
    final p = await SharedPreferences.getInstance();
    ukljuceno = p.getBool('nepoznati') ?? false;
  }

  Future<void> postavi(bool da) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('nepoznati', ukljuceno = da);
  }
}

/// Nadimci za brzu igru: ISTA lista i isti račun kao server/src/nadimci.ts (test na serveru proverava
/// da se liste poklapaju). Igrač bira pridev i životinju; dok ne izabere, važi nadimak iz id-ja.
/// U sobi važi ono što pošalje server (ako je nadimak već zauzet, server dodeli sledeći slobodan).
const pridevi = [
  "Brzi", "Hrabri", "Mudri", "Veseli", "Snažni", "Lukavi", "Vešti", "Smeli", "Plavi", "Zlatni",
  "Srebrni", "Crveni", "Zeleni", "Tihi", "Vredni", "Odvažni", "Nasmejani", "Razigrani", "Pametni", "Okretni",
  "Budni", "Ponosni", "Sjajni", "Hitri", "Vatreni", "Ledeni", "Noćni", "Planinski", "Šumski", "Mali",
  "Veliki", "Čupavi", "Pegavi", "Prugasti", "Mirni", "Strpljivi", "Srećni", "Dobri", "Gromki", "Snalažljivi",
];

const zivotinje = [
  "Soko", "Vuk", "Medved", "Lav", "Tigar", "Ris", "Jež", "Zec", "Orao", "Delfin",
  "Pingvin", "Jazavac", "Dabar", "Galeb", "Gavran", "Slavuj", "Labud", "Jelen", "Bizon", "Gepard",
  "Leopard", "Kengur", "Papagaj", "Pelikan", "Krokodil", "Kit", "Hrčak", "Leptir", "Kameleon", "Rakun",
  "Tukan", "Ovan", "Konj", "Som", "Detlić", "Vrabac", "Ždral", "Fazan", "Paun", "Mungos",
];

String nadimakZa(String id) {
  var h = 0x811c9dc5;
  for (final c in id.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  final n = h % (pridevi.length * zivotinje.length);
  return '${pridevi[n % pridevi.length]} ${zivotinje[(n ~/ pridevi.length) % zivotinje.length]}';
}

/// Moj nadimak: izabrani, a dok ga nema, onaj iz id-ja (isti kao na serveru).
String mojNadimak() => Api.i.nalog?.nadimak ?? nadimakZa(Api.i.nalog?.id ?? '');

const objasnjenjeNadimka =
    'Kad igraš sa nepoznatima, oni vide samo tvoj avatar i nadimak, nikad tvoje ime. '
    'Prijatelji u sobama i na top listi i dalje vide tvoje pravo ime.';

/// Biranje nadimka: pridev + životinja sa liste i kockica za nasumičan izbor.
class BiracNadimka extends StatefulWidget {
  const BiracNadimka({super.key, required this.pocetni, required this.promena, this.avatar});
  final String pocetni;
  final ValueChanged<String> promena;
  final String? avatar;
  @override
  State<BiracNadimka> createState() => _BiracNadimkaState();
}

class _BiracNadimkaState extends State<BiracNadimka> {
  late String _pridev, _zivotinja;
  int _kljuc = 0;

  @override
  void initState() {
    super.initState();
    final d = widget.pocetni.split(' ');
    _pridev = pridevi.contains(d.first) ? d.first : pridevi.first;
    _zivotinja = d.length > 1 && zivotinje.contains(d[1]) ? d[1] : zivotinje.first;
  }

  void _javi() => widget.promena('$_pridev $_zivotinja');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${widget.avatar ?? ''} $_pridev $_zivotinja'.trim(),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('nadimak-pridev-$_kljuc'),
                initialValue: _pridev,
                isExpanded: true,
                menuMaxHeight: 360,
                decoration: const InputDecoration(labelText: 'Kakav', border: OutlineInputBorder()),
                items: [for (final p in pridevi) DropdownMenuItem(value: p, child: Text(p))],
                onChanged: (v) {
                  setState(() => _pridev = v!);
                  _javi();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('nadimak-zivotinja-$_kljuc'),
                initialValue: _zivotinja,
                isExpanded: true,
                menuMaxHeight: 360,
                decoration: const InputDecoration(labelText: 'Ko', border: OutlineInputBorder()),
                items: [for (final z in zivotinje) DropdownMenuItem(value: z, child: Text(z))],
                onChanged: (v) {
                  setState(() => _zivotinja = v!);
                  _javi();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () {
            final r = Random();
            // Novi ključ ponovo gradi padajuće liste sa novim izborom.
            setState(() {
              _pridev = pridevi[r.nextInt(pridevi.length)];
              _zivotinja = zivotinje[r.nextInt(zivotinje.length)];
              _kljuc++;
            });
            _javi();
          },
          icon: const Icon(Icons.casino_outlined),
          label: const Text('Nasumično'),
        ),
      ],
    );
  }

}

/// Dijalog za biranje nadimka (Podešavanja, početni ekran, i jednom za igrače koji ga još nemaju).
/// Vraća true ako je nadimak sačuvan.
Future<bool> izaberiNadimak(BuildContext context, {bool prviPut = false}) async {
  var izbor = mojNadimak();
  final sacuvaj = await showDialog<bool>(
    context: context,
    barrierDismissible: !prviPut,
    builder: (c) => AlertDialog(
      title: Text(prviPut ? 'Izaberi svoj nadimak' : 'Nadimak za brzu igru'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(objasnjenjeNadimka),
            const SizedBox(height: 16),
            BiracNadimka(pocetni: izbor, avatar: Api.i.nalog?.avatar, promena: (n) => izbor = n),
            if (prviPut) ...[
              const SizedBox(height: 8),
              const Text('Možeš da ga promeniš kad god hoćeš u Podešavanjima.'),
            ],
          ],
        ),
      ),
      actions: [
        if (!prviPut) TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sačuvaj')),
      ],
    ),
  );
  if (sacuvaj != true) return false;
  try {
    await Api.i.postaviNadimak(izbor);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nadimak nije sačuvan. Proveri internet i probaj ponovo.')),
      );
    }
    return false;
  }
}

/// Traži protivnike do oko minut (dijalog sa "Odustani"); vraća kod sobe ili null.
Future<String?> nadjiProtivnike(BuildContext context) async {
  var odustao = false;
  String? kod;
  Object? greska;
  final dijalog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Tražim protivnike…'),
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              'Spajam te sa igračima koji upravo traže partiju. '
              'Igraš kao ${Api.i.nalog?.avatar ?? ''} ${mojNadimak()}.',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            odustao = true;
            Api.i.odustaniBrza().ignore();
            Navigator.pop(c);
          },
          child: const Text('Odustani'),
        ),
      ],
    ),
  );
  final kraj = DateTime.now().add(const Duration(seconds: 60));
  // Prekid veze (mobilna mreža, promena Wi-Fi) ne prekida traženje: pokušava ponovo do isteka minuta.
  // Ako nijedan pokušaj ne uspe, igrač dobija razumljivu poruku umesto tehničke greške.
  var uspeo = false;
  while (!odustao && kod == null && DateTime.now().isBefore(kraj)) {
    try {
      kod = await Api.i.brza();
      uspeo = true;
    } on GreskaServera catch (e) {
      greska = e;
      break;
    } catch (_) {
      if (!uspeo) greska = 'Nema veze sa serverom. Proveri internet i probaj ponovo.';
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  if (uspeo && greska is String) greska = null;
  if (odustao) return null;
  if (context.mounted) Navigator.of(context).pop();
  await dijalog;
  if (kod == null) {
    // Bez protivnika: skloni se iz reda da te ne spoji kad već odeš.
    Api.i.odustaniBrza().ignore();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            greska != null ? '$greska' : 'Trenutno nema protivnika. Probaj ponovo malo kasnije ili vežbaj sam.',
          ),
        ),
      );
    }
  }
  return kod;
}
