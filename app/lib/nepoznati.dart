import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Brza igra sa nepoznatima: uključuje se u Podešavanjima (podrazumevano isključeno).
/// Nema spiska ljudi na mreži: igrač ulazi u red, a server spoji 2 do 6 igrača u novu sobu,
/// gde se vidi samo avatar i nadimak sa liste (server ga dodeljuje). Takva partija ne pravi prijateljstvo.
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
/// da se liste poklapaju). Ovde služi samo da igrač pre ulaska vidi svoj nadimak; u sobi važi
/// ono što pošalje server (ako je nadimak već zauzet, server dodeli sledeći slobodan).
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
              'Igraš kao ${Api.i.nalog?.avatar ?? ''} ${nadimakZa(Api.i.nalog?.id ?? '')}.',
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
