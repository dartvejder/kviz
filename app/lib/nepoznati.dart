import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Brza igra sa nepoznatima: uključuje se u Podešavanjima (podrazumevano isključeno).
/// Nema spiska ljudi na mreži: igrač ulazi u red, a server spoji 2 do 6 igrača u novu sobu,
/// gde se vidi samo avatar i prvo slovo imena. Takva partija ne pravi prijateljstvo.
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
      content: const Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Spajam te sa igračima koji upravo traže partiju.')),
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
  try {
    while (!odustao && kod == null && DateTime.now().isBefore(kraj)) {
      kod = await Api.i.brza();
    }
  } catch (e) {
    greska = e;
  }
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
