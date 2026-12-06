import 'package:flutter/material.dart';

import '../api.dart';
import '../tema.dart';
import 'igra.dart';
import '../avatari.dart';

/// Šta je novi igrač izabrao na ekranu poziva (kad ne ide pravo u sobu sa prijateljem).
enum IzborPozvanog { sam, brza }

/// "Marko te je pozvao": novi igrač je stigao preko linka, a partija u koju je zvan je
/// možda odavno gotova. Sada su prijatelji; odavde zove Marka u novu sobu ili igra odmah.
class PozvanEkran extends StatefulWidget {
  const PozvanEkran({super.key, required this.prijatelj, this.zavrsena = false});

  /// {id, ime, avatar} onoga ko je poslao poziv.
  final Map<String, dynamic> prijatelj;

  /// Soba iz poziva je završena ili istekla.
  final bool zavrsena;

  @override
  State<PozvanEkran> createState() => _PozvanEkranState();
}

class _PozvanEkranState extends State<PozvanEkran> {
  bool _radim = false;

  Future<void> _pozovi() async {
    setState(() => _radim = true);
    final nav = Navigator.of(context);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final kod = await Api.i.novaSoba();
      await Api.i.pozovi(kod, [widget.prijatelj['id'] as String]);
      await nav.pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod, nova: true)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
      if (mounted) setState(() => _radim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final p = widget.prijatelj;
    final ime = p['ime'] as String;
    return KvizEkran(
      tema: t,
      naslov: 'Dobrodošao',
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 12),
              Center(
                child: Container(
                  width: 104,
                  height: 104,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.povrsina2,
                    shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
                    border: Border.all(color: t.istaknut, width: 3),
                    boxShadow: [BoxShadow(color: t.istaknut.withValues(alpha: .35), blurRadius: 24)],
                  ),
                  child: AvatarSlika(p['avatar'] as String, velicina: 56),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '$ime te je pozvao u Kviz!',
                textAlign: TextAlign.center,
                style: t.naslov(velicina: 24, tezina: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                widget.zavrsena
                    ? 'Partija u koju te je zvao je u međuvremenu završena, ali sada ste prijatelji. '
                          '$ime je dobio obaveštenje da si stigao.'
                    : 'Sada ste prijatelji: vidite se na listi prijatelja i možete da se zovete u igru. '
                          '$ime je dobio obaveštenje da si stigao.',
                textAlign: TextAlign.center,
                style: t.tekstStil(velicina: 15, tezina: FontWeight.w500),
              ),
              const SizedBox(height: 28),
              TemaDugme(
                glavno: true,
                poravnanje: MainAxisAlignment.center,
                onTap: _radim ? null : _pozovi,
                child: Text('Napravi sobu i pozovi: $ime', textAlign: TextAlign.center),
              ),
              const SizedBox(height: 6),
              Text(
                'Dobiće poziv na telefon; čim uđe, krećete.',
                textAlign: TextAlign.center,
                style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .7)),
              ),
              const SizedBox(height: 22),
              Text('Ili igraj odmah, dok on ne stigne:', textAlign: TextAlign.center, style: t.tekstStil(velicina: 14)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TemaDugme(
                      poravnanje: MainAxisAlignment.center,
                      onTap: _radim ? null : () => Navigator.of(context).pop(IzborPozvanog.brza),
                      child: const Text('Brza igra'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TemaDugme(
                      poravnanje: MainAxisAlignment.center,
                      onTap: _radim ? null : () => Navigator.of(context).pop(IzborPozvanog.sam),
                      child: const Text('Igraj sam'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
