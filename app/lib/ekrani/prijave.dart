import 'package:flutter/material.dart';

import '../api.dart';
import '../tema.dart';

const _razlozi = {
  'pitanje': {
    'netacan': 'Tačan odgovor nije tačan',
    'nejasno': 'Pitanje je nejasno',
    'zastarelo': 'Podatak je zastareo',
    'drugo': 'Nešto drugo',
  },
  'igrac': {'ime': 'Uvredljivo ime', 'ponasanje': 'Ponašanje u igri', 'drugo': 'Drugo'},
};

String _datum(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String dva(int x) => x.toString().padLeft(2, '0');
  return '${d.day}. ${d.month}. ${d.year}. u ${dva(d.hour)}:${dva(d.minute)}';
}

/// "Moje prijave": pitanja i igrači koje sam prijavio, stanje (na čekanju / prihvaćena / odbijena)
/// i komentar moderatora.
class MojePrijaveEkran extends StatefulWidget {
  const MojePrijaveEkran({super.key});
  @override
  State<MojePrijaveEkran> createState() => _MojePrijaveEkranState();
}

class _MojePrijaveEkranState extends State<MojePrijaveEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.mojePrijave();

  Future<void> _osvezi() async {
    final f = Api.i.mojePrijave();
    setState(() => _lista = f);
    await f.catchError((_) => <Map<String, dynamic>>[]);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Moje prijave',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Prijave nisu stigle. Proveri internet.', textAlign: TextAlign.center),
                    TextButton(onPressed: _osvezi, child: const Text('Pokušaj ponovo')),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          return RefreshIndicator(
            onRefresh: _osvezi,
            child: lista.isEmpty
                ? ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Nisi ništa prijavio. Pitanje prijaviš zastavicom u pregledu posle partije, '
                          'a igrača dodirom na njegovo ime u sobi ili među prijateljima.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [for (final p in lista) KarticaPrijave(p: p, tema: t)],
                  ),
          );
        },
      ),
    );
  }
}

class KarticaPrijave extends StatelessWidget {
  const KarticaPrijave({super.key, required this.p, required this.tema});
  final Map<String, dynamic> p;
  final KvizTema tema;

  @override
  Widget build(BuildContext context) {
    final t = tema;
    final vrsta = p['vrsta'] as String? ?? 'pitanje';
    final stanje = p['stanje'] as String? ?? 'ceka';
    final (oznaka, boja, ikona) = switch (stanje) {
      'prihvacena' => ('Prihvaćena', t.tacno, Icons.check_circle),
      'odbijena' => ('Odbijena', t.netacno, Icons.cancel),
      _ => ('Na čekanju', t.tekst.withValues(alpha: .7), Icons.hourglass_empty),
    };
    final komentar = (p['komentar'] as String? ?? '').trim();
    final napomena = (p['napomena'] as String? ?? '').trim();
    final razlog = _razlozi[vrsta]?[p['razlog']] ?? p['razlog'] ?? '';
    final odluka = p['odluka_vreme'] as int?;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(vrsta == 'igrac' ? Icons.person_outline : Icons.help_outline, size: 18),
                const SizedBox(width: 6),
                Text(vrsta == 'igrac' ? 'Igrač' : 'Pitanje', style: const TextStyle(fontWeight: FontWeight.w600)),
                const Spacer(),
                Icon(ikona, size: 18, color: boja),
                const SizedBox(width: 4),
                Text(oznaka, style: TextStyle(color: boja, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              vrsta == 'igrac' ? '${p['avatar'] ?? ''} ${p['naslov'] ?? ''}'.trim() : '${p['naslov'] ?? ''}',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text('Razlog: $razlog${napomena.isEmpty ? '' : ' · „$napomena”'}'),
            Text(
              'Poslato ${_datum(p['vreme'] as int)}',
              style: TextStyle(fontSize: 12.5, color: t.tekst.withValues(alpha: .7)),
            ),
            if (komentar.isNotEmpty || odluka != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: boja.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Odgovor moderatora', style: TextStyle(fontWeight: FontWeight.w700)),
                    if (komentar.isNotEmpty) Text(komentar),
                    if (odluka != null)
                      Text(_datum(odluka), style: TextStyle(fontSize: 12.5, color: t.tekst.withValues(alpha: .7))),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
