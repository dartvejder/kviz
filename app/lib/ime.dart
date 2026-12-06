import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Jedno ime za sve (zajednički standard `standard-imena.md`): isto ime vide prijatelji i nepoznati.
/// Pravila i poruke su ISTI kao na serveru (server/src/ime.ts; test na serveru proverava poruke i granice),
/// a filter psovki i reči za predloge su zajednički fajlovi (assets/filter_imena.json i
/// assets/predlozi_imena.json, iste kopije kao na serveru). Telefon proverava odmah, server odlučuje.
const najmanjeZnakova = 3;
const najviseZnakova = 20;

/// Verzija pravila ponašanja koju igrač prihvata kad prvi put potvrdi javno ime.
const verzijaPravila = 1;

const _rezervisanoPocetak = ['admin', 'moderator', 'dartbyte'];
const _rezervisanoCelo = ['kviz', 'podrska', 'support', 'igrac', 'player', 'sistem', 'system', 'claude'];

Map<String, dynamic>? _filter;
Map<String, dynamic>? _predlozi;

/// Učita filter i reči za predloge (jednom); do tada telefon proverava samo oblik imena.
Future<void> ucitajImena() async {
  try {
    _filter ??= jsonDecode(await rootBundle.loadString('assets/filter_imena.json')) as Map<String, dynamic>;
    _predlozi ??= jsonDecode(await rootBundle.loadString('assets/predlozi_imena.json')) as Map<String, dynamic>;
  } catch (_) {
    // Bez fajlova (testovi): proverava server.
  }
}

/// Skine kontrolne i nevidljive znakove i spoji razmake.
String ocistiIme(String sirovo) => sirovo
    .replaceAll(RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true), '')
    .replaceAll(RegExp(r'\s+', unicode: true), ' ')
    .trim();

String _normalizuj(String tekst) {
  final f = _filter!;
  final b = StringBuffer();
  for (final ch in tekst.toLowerCase().runes.map(String.fromCharCode)) {
    b.write(f['cirilica'][ch] ?? f['leet'][ch] ?? f['posebna'][ch] ?? f['akcenti'][ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp('[^a-z]'), ' ');
}

String _stisni(String rec) => rec.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);

bool _bezPsovki(String ime) {
  final f = _filter;
  if (f == null) return true;
  final reci = _normalizuj(ime).split(' ').where((r) => r.isNotEmpty).toList();
  final spojeno = reci.join();
  if (((f['izuzeci'] as List?) ?? const []).contains(spojeno)) return true;
  final stisnuto = _stisni(spojeno);
  for (final rec in (f['bilo_gde'] as List).cast<String>()) {
    if (spojeno.contains(rec) || (_stisni(rec) == rec && stisnuto.contains(rec))) return false;
  }
  final cele = (f['cele_reci'] as List).cast<String>();
  for (final r in [...reci, spojeno]) {
    if (cele.contains(r) || cele.contains(_stisni(r))) return false;
  }
  return true;
}

bool _rezervisano(String ime) {
  if (_filter == null) return false;
  final reci = _normalizuj(ime).split(' ').where((r) => r.isNotEmpty).toList();
  final spojeno = reci.join();
  for (final r in [...reci, spojeno]) {
    for (final x in [r, _stisni(r)]) {
      if (_rezervisanoPocetak.any(x.startsWith)) return true;
    }
  }
  return _rezervisanoCelo.contains(spojeno) || _rezervisanoCelo.contains(_stisni(spojeno));
}

final _latinica = RegExp(r'\p{Script=Latin}', unicode: true);
final _cirilica = RegExp(r'\p{Script=Cyrillic}', unicode: true);

/// Poruka zašto ime ne valja, ili null ako je dobro (isti redosled i tekst kao server).
String? greskaImena(String sirovo) {
  final ime = ocistiIme(sirovo);
  final duzina = ime.runes.length;
  if (duzina == 0) return 'Upiši ime.';
  if (duzina < najmanjeZnakova) return 'Ime mora da ima bar $najmanjeZnakova znaka.';
  if (duzina > najviseZnakova) return 'Ime može da ima najviše $najviseZnakova znakova.';
  if (RegExp(r'@|https?:|www\.|\.(com|net|org|rs|me|io|app|ba|hr|info|xyz)\b', caseSensitive: false).hasMatch(ime)) {
    return 'Ime ne sme da sadrži adrese ni linkove.';
  }
  final dozvoljeno = RegExp(r'^[\p{L}0-9 ._-]+$', unicode: true);
  final pismo = ime.runes.map(String.fromCharCode).every(
    (c) => !RegExp(r'\p{L}', unicode: true).hasMatch(c) || _latinica.hasMatch(c) || _cirilica.hasMatch(c),
  );
  if (!dozvoljeno.hasMatch(ime) || !pismo) {
    return 'Dozvoljena su slova, brojevi, razmak, crtica, tačka i donja crta.';
  }
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(ime)) return 'Ime mora da ima bar jedno slovo.';
  if (_latinica.hasMatch(ime) && _cirilica.hasMatch(ime)) return 'Piši ili latinicom ili ćirilicom, ne mešano.';
  if (RegExp(r'[0-9]{5,}').hasMatch(ime)) return 'Ime ne sme da ima više od 4 cifre zaredom.';
  if (_rezervisano(ime)) return 'To ime je rezervisano. Izaberi drugo.';
  if (!_bezPsovki(ime)) return 'To ime nije dozvoljeno. Izaberi drugo.';
  return null;
}

/// Nasumičan predlog sa telefona (bez interneta): pridev u rodu imenice, kao server/src/predlozi.ts.
/// Sa internetom kockica pita server, koji nudi samo ime koje niko još nema.
String nasumicanPredlog([Random? r]) {
  r ??= Random();
  final p = _predlozi;
  if (p == null) return 'Brzi Soko';
  final pridevi = (p['pridevi'] as List).cast<List>();
  final imenice = (p['imenice'] as Map).cast<String, List>();
  const rodovi = ['m', 'z', 's'];
  final sve = [
    for (final rod in rodovi)
      for (final im in imenice[rod]!) (rodovi.indexOf(rod), im as String),
  ];
  for (;;) {
    final (rod, imenica) = sve[r.nextInt(sve.length)];
    final ime = '${pridevi[r.nextInt(pridevi.length)][rod]} $imenica';
    if (ime.runes.length <= najviseZnakova) return ime;
  }
}

const tekstPravila =
    '• Ime vide svi igrači: ne upisuj prezime, adresu ni broj telefona.\n'
    '• Bez psovki, uvreda, mržnje i lažnog predstavljanja (npr. „Admin“).\n'
    '• Igrači mogu da prijave ime. Ako ga prijavi više igrača, ime se zameni nasumičnim i biraš novo.\n'
    '• Ko više puta krši pravila, može da izgubi nalog.\n'
    '• Ime možeš da promeniš jednom dnevno, u Profilu.';

/// „Prihvatam pravila ponašanja“ (Google Play traži pristanak pre prvog javnog imena).
class PrihvatamPravila extends StatelessWidget {
  const PrihvatamPravila({super.key, required this.prihvaceno, required this.promena});
  final bool prihvaceno;
  final ValueChanged<bool> promena;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Checkbox(key: const Key('prihvatam-pravila'), value: prihvaceno, onChanged: (v) => promena(v == true)),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Prihvatam '),
              InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Pravila ponašanja'),
                    content: const Text(tekstPravila),
                    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('U redu'))],
                  ),
                ),
                child: Text(
                  'pravila ponašanja',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    decoration: TextDecoration.underline,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Polje „Kako da te zovemo?“ sa kockicom (predlog koji niko nema) i napomenom da ime vide svi.
class PoljeImena extends StatefulWidget {
  const PoljeImena({super.key, required this.kontroler, this.predlog, this.promena, this.greska});
  final TextEditingController kontroler;

  /// Odakle kockica dobija predlog (server; bez interneta [nasumicanPredlog]).
  final Future<String> Function()? predlog;
  final VoidCallback? promena;

  /// Poruka servera (npr. ime je rezervisano ili se menja jednom dnevno); briše se čim igrač kuca.
  final String? greska;

  @override
  State<PoljeImena> createState() => _PoljeImenaState();
}

class _PoljeImenaState extends State<PoljeImena> {
  bool _baca = false;
  bool _kucao = false;

  @override
  void initState() {
    super.initState();
    ucitajImena().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _kockica() async {
    setState(() => _baca = true);
    String ime;
    try {
      ime = await (widget.predlog?.call() ?? Future.value(nasumicanPredlog()));
    } catch (_) {
      ime = nasumicanPredlog();
    }
    if (!mounted) return;
    widget.kontroler.text = ime;
    setState(() {
      _baca = false;
      _kucao = true;
    });
    widget.promena?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tekst = widget.kontroler.text;
    final greska = !_kucao ? widget.greska : (tekst.trim().isEmpty ? null : greskaImena(tekst));
    return TextField(
      key: const Key('polje-imena'),
      controller: widget.kontroler,
      maxLength: najviseZnakova,
      textCapitalization: TextCapitalization.words,
      onChanged: (_) {
        setState(() => _kucao = true);
        widget.promena?.call();
      },
      decoration: InputDecoration(
        labelText: 'Kako da te zovemo?',
        helperText: 'Ovo ime vide svi igrači. Ne upisuj prezime.',
        helperMaxLines: 2,
        errorText: greska,
        errorMaxLines: 3,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          key: const Key('kockica-ime'),
          tooltip: 'Nasumično ime',
          onPressed: _baca ? null : _kockica,
          icon: _baca
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.casino_outlined),
        ),
      ),
    );
  }
}
