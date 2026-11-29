import 'dart:math';

import 'package:flutter/material.dart';

import '../api.dart';
import '../tema.dart';
import 'igra.dart' show Postolje;
import 'prijatelji.dart';

/// Top lista mog kruga prijatelja: dnevni izazov, dan, nedelja, sve vreme; poredak po ukupno ili prosek.
/// Ispod piše moje mesto među svim igračima (bez tuđih imena).
class TopEkran extends StatefulWidget {
  const TopEkran({super.key, this.period = 'nedelja'});
  final String period;
  @override
  State<TopEkran> createState() => _TopEkranState();
}

class _TopEkranState extends State<TopEkran> {
  late String _period = widget.period;
  String _poredak = 'ukupno';
  late Future<(List<Map<String, dynamic>>, Map<String, dynamic>?)> _lista = _ucitaj();

  /// Lista kruga i moje mesto među svima ({mesto, od}; mesto je null ako nisam igrao).
  Future<(List<Map<String, dynamic>>, Map<String, dynamic>?)> _ucitaj() async {
    if (_period == 'izazov') {
      final r = await Api.i.izazovTop();
      final ja = r['ja'] as Map<String, dynamic>?;
      return (
        (r['lista'] as List).cast<Map<String, dynamic>>(),
        r['svih'] is int ? {'mesto': ja?['mesto'], 'od': r['svih']} : null,
      );
    }
    final r = await Api.i.top(_period, _poredak);
    return ((r['lista'] as List).cast<Map<String, dynamic>>(), r['svi'] as Map<String, dynamic>?);
  }

  /// "Među svima: 37. mesto od 512 igrača".
  Widget _medjuSvima(Map<String, dynamic>? svi) {
    final od = svi?['od'] as int? ?? 0;
    if (od == 0) return const SizedBox.shrink();
    final mesto = svi!['mesto'] as int?;
    final t = temaOd(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Text(
        mesto == null ? 'Među svima: igralo je $od igrača' : 'Među svima: $mesto. mesto od $od igrača',
        textAlign: TextAlign.center,
        style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w700, boja: t.istaknut),
      ),
    );
  }

  void _promeni({String? period, String? poredak}) => setState(() {
    _period = period ?? _period;
    _poredak = poredak ?? _poredak;
    _lista = _ucitaj();
  });

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ja = Api.i.nalog?.id;
    final izazov = _period == 'izazov';
    return KvizEkran(
      tema: t,
      naslov: 'Top lista',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'izazov', label: Text('Izazov')),
                ButtonSegment(value: 'dan', label: Text('Danas')),
                ButtonSegment(value: 'nedelja', label: Text('Nedelja')),
                ButtonSegment(value: 'sve', label: Text('Sve')),
              ],
              selected: {_period},
              onSelectionChanged: (s) => _promeni(period: s.first),
            ),
          ),
          if (!izazov)
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'ukupno', label: Text('Ukupno poena')),
                ButtonSegment(value: 'prosek', label: Text('Prosek')),
              ],
              selected: {_poredak},
              onSelectionChanged: (s) => _promeni(poredak: s.first),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              izazov
                  ? 'Ti i tvoj krug prijatelja, današnji izazov. Isto poena: ispred je ko je pre završio.'
                  : _poredak == 'prosek'
                  ? 'Ti i tvoj krug prijatelja. Prosek se računa posle 3 partije.'
                  : 'Ti i tvoj krug prijatelja.',
              style: t.tekstStil(velicina: 13, tezina: FontWeight.w500),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder(
              future: _lista,
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text('${snap.error}'));
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final (lista, svi) = snap.data!;
                if (lista.isEmpty) {
                  return Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  izazov
                                      ? 'Danas niko iz tvog kruga još nije završio izazov.'
                                      : 'Niko iz tvog kruga nije igrao u ovom periodu.',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: () =>
                                      Navigator.of(context)
                                          .push(MaterialPageRoute(builder: (_) => const PrijateljiEkran())),
                                  icon: const Icon(Icons.group_add),
                                  label: const Text('Pozovi prijatelje'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      _medjuSvima(svi),
                    ],
                  );
                }
                final kljuc = izazov
                    ? 'poeni'
                    : _poredak == 'prosek'
                    ? 'prosek'
                    : 'ukupno';
                // Mesto sa izjednačenjem: isto poena, isto mesto.
                final mesta = <int>[];
                for (final (r, x) in lista.indexed) {
                  mesta.add(r > 0 && x[kljuc] == lista[r - 1][kljuc] ? mesta[r - 1] : r + 1);
                }
                final moj = lista.indexWhere((x) => x['id'] == ja);
                final naPostolju = min(3, lista.length);

                Widget red(int i, {bool prikacen = false}) {
                  final r = lista[i];
                  final ispod = izazov
                      ? '${r['tacnih']} tačnih'
                      : _poredak == 'prosek'
                      ? partija(r['partija'] as int)
                      : null;
                  // Koliko ti fali do mesta iznad.
                  String? doGore;
                  if (prikacen && i > 0 && lista[i - 1][kljuc] is num && r[kljuc] is num) {
                    final fali = (lista[i - 1][kljuc] as num) - (r[kljuc] as num);
                    if (fali > 0) {
                      doGore =
                          'do ${mesta[i - 1]}. mesta: ${fali is int ? fali : fali.toStringAsFixed(1).replaceAll('.', ',')}';
                    }
                  }
                  return RedTeme(
                    ja: r['id'] == ja,
                    child: Row(
                      children: [
                        SizedBox(width: 30, child: Text('${mesta[i]}.', textAlign: TextAlign.right)),
                        const SizedBox(width: 8),
                        Text(r['avatar'], style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r['id'] == ja ? 'Ti · ${r['ime']}' : r['ime'], overflow: TextOverflow.ellipsis),
                              if (doGore != null || ispod != null)
                                Text(doGore ?? ispod!, style: t.tekstStil(velicina: 12, tezina: FontWeight.w500)),
                            ],
                          ),
                        ),
                        Text('${r[kljuc]}', style: t.naslov(velicina: 18, tezina: FontWeight.w800)),
                      ],
                    ),
                  );
                }

                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          Postolje(
                            igraci: lista.take(naPostolju).toList(),
                            mesta: mesta.take(naPostolju).toList(),
                            poeni: kljuc,
                          ),
                          const SizedBox(height: 12),
                          for (var i = naPostolju; i < lista.length; i++) red(i),
                        ],
                      ),
                    ),
                    // Tvoje mesto je uvek vidljivo dole, ako nisi na postolju.
                    if (moj >= naPostolju)
                      Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 4), child: red(moj, prikacen: true)),
                    _medjuSvima(svi),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// "1 partija", "2 partije", "5 partija", "21 partija", "22 partije".
String partija(int n) {
  final d = n % 10, s = n % 100;
  if (d >= 2 && d <= 4 && (s < 12 || s > 14)) return '$n partije';
  return '$n partija';
}
