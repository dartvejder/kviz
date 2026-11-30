import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'tema/vidzeti.dart';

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
        const SizedBox(height: 16),
        // Jedno ispod drugog, cela širina: duži pridevi ("Snalažljivi") staju bez skraćivanja.
        DropdownButtonFormField<String>(
          key: ValueKey('nadimak-pridev-$_kljuc'),
          initialValue: _pridev,
          isExpanded: true,
          menuMaxHeight: 360,
          decoration: const InputDecoration(
            labelText: 'Kakav si',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          items: [for (final p in pridevi) DropdownMenuItem(value: p, child: Text(p))],
          onChanged: (v) {
            setState(() => _pridev = v!);
            _javi();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('nadimak-zivotinja-$_kljuc'),
          initialValue: _zivotinja,
          isExpanded: true,
          menuMaxHeight: 360,
          decoration: const InputDecoration(
            labelText: 'Ko si',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          items: [for (final z in zivotinje) DropdownMenuItem(value: z, child: Text(z))],
          onChanged: (v) {
            setState(() => _zivotinja = v!);
            _javi();
          },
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
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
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

/// Prvi ulazak u brzu igru: objašnjenje, pristanak i izbor nadimka u jednom koraku.
/// Vraća true ako je igrač pristao (opcija "Igram i sa nepoznatima" se tada uključuje).
Future<bool> pristaniNaBrzu(BuildContext context) async {
  if (Nepoznati.i.ukljuceno && Api.i.nalog?.nadimak != null) return true;
  var izbor = mojNadimak();
  if (Api.i.nalog?.nadimak == null) {
    final r = Random();
    izbor = '${pridevi[r.nextInt(pridevi.length)]} ${zivotinje[r.nextInt(zivotinje.length)]}';
  }
  final da = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Brza igra sa nepoznatima'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Spajamo te sa igračima koji upravo traže partiju (2 do 6 igrača, 10 pitanja). '
                'Oni vide samo tvoj avatar i nadimak, nikad tvoje ime. Ako niko nije na mreži, '
                'igraš protiv snimka: ranije odigrane partije pravog igrača na istim pitanjima.',
              ),
              const SizedBox(height: 16),
              BiracNadimka(pocetni: izbor, avatar: Api.i.nalog?.avatar, promena: (n) => izbor = n),
              const SizedBox(height: 4),
              const Text('Nadimak i ovu opciju menjaš u Podešavanjima.', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ne sada')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Igraj')),
      ],
    ),
  );
  if (da != true) return false;
  try {
    if (Api.i.nalog?.nadimak != izbor) await Api.i.postaviNadimak(izbor);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nadimak nije sačuvan. Proveri internet i probaj ponovo.')),
      );
    }
    return false;
  }
  await Nepoznati.i.postavi(true);
  return true;
}

/// Ishod traženja protivnika: kod sobe (sa ljudima ili protiv senke), ili predlog da igra sam.
class IshodBrze {
  const IshodBrze({this.kod, this.senka, this.sam = false});
  final String? kod;

  /// Igra protiv senke: {ime, avatar}.
  final Map<String, dynamic>? senka;

  /// Igrač je izabrao "Igraj sam".
  final bool sam;
}

/// Traži protivnike do oko minut (dijalog sa "Ne čekaj" i "Odustani"). Ako niko ne stigne,
/// nudi igru protiv senke ili igru sam. Vraća null kad igrač odustane.
Future<IshodBrze?> nadjiProtivnike(BuildContext context) async {
  var odustao = false;
  var nestrpljiv = false;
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
        TextButton(
          key: const Key('brza-ne-cekaj'),
          onPressed: () {
            nestrpljiv = true;
            Api.i.odustaniBrza().ignore();
            Navigator.pop(c);
          },
          child: const Text('Ne čekaj, igraj odmah'),
        ),
      ],
    ),
  );
  final kraj = DateTime.now().add(const Duration(seconds: 15));
  // Prekid veze (mobilna mreža, promena Wi-Fi) ne prekida traženje: pokušava ponovo do isteka 15 s.
  // Ako nijedan pokušaj ne uspe, igrač dobija razumljivu poruku umesto tehničke greške.
  var uspeo = false;
  while (!odustao && !nestrpljiv && kod == null && DateTime.now().isBefore(kraj)) {
    try {
      final k = await Api.i.brza();
      if (odustao || nestrpljiv) break;
      kod = k;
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
  if (!nestrpljiv && context.mounted) Navigator.of(context).pop();
  await dijalog;
  if (kod != null) return IshodBrze(kod: kod);
  // Bez protivnika: skloni se iz reda da te ne spoji kad već odeš.
  Api.i.odustaniBrza().ignore();
  if (greska != null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$greska')));
    return null;
  }
  if (!context.mounted) return null;
  // Niko nije na mreži (ili igrač ne želi da čeka): senka ili igra sam.
  final izbor = nestrpljiv
      ? 'senka'
      : await izborBezProtivnika(context);
  if (izbor == 'sam') return const IshodBrze(sam: true);
  if (izbor != 'senka') return null;
  try {
    final s = await Api.i.senka();
    if (s == null) return const IshodBrze(sam: true);
    return IshodBrze(kod: s.$1, senka: s.$2);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    return null;
  }
}

/// Veliko dugme izbora u dijalogu brze igre: ikona, naslov i jedan red objašnjenja.
class IzborIgre extends StatelessWidget {
  const IzborIgre({
    super.key,
    required this.ikona,
    required this.naslov,
    required this.opis,
    required this.onTap,
    this.glavno = false,
  });
  final IconData ikona;
  final String naslov;
  final String opis;
  final VoidCallback onTap;
  final bool glavno;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return TemaDugme(
      glavno: glavno,
      okvir: glavno ? null : t.primarna,
      visina: 64,
      onTap: onTap,
      child: Row(
        children: [
          Icon(ikona, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(naslov, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text(opis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kad nema nikog na mreži: "senka", "sam" ili null (odustao).
Future<String?> izborBezProtivnika(BuildContext context) => showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Trenutno nema slobodnog protivnika'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Ne moraš da čekaš. Izaberi kako igraš:'),
            const SizedBox(height: 16),
            IzborIgre(
              key: const Key('brza-senka'),
              ikona: Icons.people_alt,
              naslov: 'Igraj protiv snimka',
              opis: 'Ista pitanja kao u partiji drugog igrača',
              glavno: true,
              onTap: () => Navigator.pop(c, 'senka'),
            ),
            const SizedBox(height: 10),
            IzborIgre(
              key: const Key('brza-sam'),
              ikona: Icons.person,
              naslov: 'Igraj sam',
              opis: '10 pitanja odmah, bez protivnika',
              onTap: () => Navigator.pop(c, 'sam'),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Nazad'))],
      ),
    );
