import 'package:flutter/material.dart';

import '../api.dart';
import '../tema.dart';
import '../avatari.dart';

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
              vrsta == 'igrac' ? '${emojiAvatara(p['avatar'] ?? '')} ${p['naslov'] ?? ''}'.trim() : '${p['naslov'] ?? ''}',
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

/// Moderator (samo nalozi iz ADMIN_IDS): sve prijave, prihvati ili odbij uz komentar.
/// Onaj ko je prijavio dobija push i vidi odgovor u "Moje prijave".
class AdminPrijaveEkran extends StatefulWidget {
  const AdminPrijaveEkran({super.key});
  @override
  State<AdminPrijaveEkran> createState() => _AdminPrijaveEkranState();
}

class _AdminPrijaveEkranState extends State<AdminPrijaveEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.adminPrijave();
  bool _sve = false;

  Future<void> _osvezi() async {
    final f = Api.i.adminPrijave();
    setState(() => _lista = f);
    await f.catchError((_) => <Map<String, dynamic>>[]);
  }

  Future<void> _odluci(Map<String, dynamic> p) async {
    final poruke = ScaffoldMessenger.of(context);
    final rez = await showDialog<(bool, String, String?)>(
      context: context,
      builder: (_) => OdlukaDijalog(p: p),
    );
    if (rez == null) return;
    try {
      final push = await Api.i.adminOdluka(
        vrsta: p['vrsta'] as String,
        cilj: p['cilj'] as String,
        prijavio: p['prijavio'] as String,
        prihvati: rez.$1,
        komentar: rez.$2,
        mera: rez.$3,
      );
      poruke.showSnackBar(
        SnackBar(
          content: Text(
            '${rez.$1 ? 'Prihvaćeno' : 'Odbijeno'}. ${push ? 'Igraču je poslat push.' : 'Igrač nema push, videće u Moje prijave.'}'
            '${rez.$1 && p['vrsta'] == 'pitanje' ? ' Za ispravku teksta pitanja javi Claude-u.' : ''}',
          ),
        ),
      );
      await _osvezi();
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('Odluka nije sačuvana: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Prijave igrača',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${snap.error}', textAlign: TextAlign.center),
                  TextButton(onPressed: _osvezi, child: const Text('Pokušaj ponovo')),
                ],
              ),
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final sve = snap.data!;
          final ceka = sve.where((p) => p['stanje'] == 'ceka').length;
          final lista = _sve ? sve : sve.where((p) => p['stanje'] == 'ceka').toList();
          return RefreshIndicator(
            onRefresh: _osvezi,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('Na čekanju ($ceka)'),
                      selected: !_sve,
                      onSelected: (_) => setState(() => _sve = false),
                    ),
                    ChoiceChip(
                      label: Text('Sve (${sve.length})'),
                      selected: _sve,
                      onSelected: (_) => setState(() => _sve = true),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (lista.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Nema prijava na čekanju.', textAlign: TextAlign.center),
                  ),
                for (final p in lista)
                  InkWell(
                    onTap: () => _odluci(p),
                    child: AdminKartica(p: p, tema: t),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class AdminKartica extends StatelessWidget {
  const AdminKartica({super.key, required this.p, required this.tema});
  final Map<String, dynamic> p;
  final KvizTema tema;

  @override
  Widget build(BuildContext context) {
    final t = tema;
    final vrsta = p['vrsta'] as String;
    final pitanje = p['pitanje'] as Map<String, dynamic>?;
    final napomena = (p['napomena'] as String? ?? '').trim();
    final komentar = (p['komentar'] as String? ?? '').trim();
    final stanje = p['stanje'] as String? ?? 'ceka';
    final (oznaka, boja) = switch (stanje) {
      'prihvacena' => ('Prihvaćena', t.tacno),
      'odbijena' => ('Odbijena', t.netacno),
      _ => ('Na čekanju', t.primarna),
    };
    final slabo = TextStyle(fontSize: 12.5, color: t.tekst.withValues(alpha: .7));
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  vrsta == 'igrac' ? 'Igrač' : 'Pitanje${pitanje != null ? ' · ${pitanje['oblast']}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(oznaka, style: TextStyle(color: boja, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            if (vrsta == 'pitanje') ...[
              Text(pitanje?['tekst'] as String? ?? (p['staro'] as String? ?? 'Pitanje je izmenjeno ili obrisano'),
                  style: const TextStyle(fontSize: 16)),
              if (pitanje != null) ...[
                const SizedBox(height: 4),
                Text('✓ ${pitanje['tacan']}', style: TextStyle(color: t.tacno, fontWeight: FontWeight.w600)),
                Text('✗ ${(pitanje['netacni'] as List).join(' · ')}', style: slabo),
              ],
            ] else ...[
              Text('${emojiAvatara(p['avatar'])} ${p['ime']}', style: const TextStyle(fontSize: 16)),
              if (p['staro_ime'] != null) Text('Ranije ime: ${p['staro_ime']}', style: slabo),
              if (p['zabranjen'] == true) Text('Nalog je zabranjen', style: TextStyle(color: t.netacno)),
            ],
            const SizedBox(height: 6),
            Text('Razlog: ${_razlozi[vrsta]?[p['razlog']] ?? p['razlog']}${napomena.isEmpty ? '' : ' · „$napomena”'}'),
            Text('Prijavio ${emojiAvatara(p['prijavio_avatar'])} ${p['prijavio_ime']}, ${_datum(p['vreme'] as int)}', style: slabo),
            if (komentar.isNotEmpty) Text('Tvoj komentar: $komentar', style: slabo),
          ],
        ),
      ),
    );
  }
}

/// Dijalog odluke: komentar (vidi ga igrač) i za prijavu igrača mera. Vraća (prihvati, komentar, mera).
class OdlukaDijalog extends StatefulWidget {
  const OdlukaDijalog({super.key, required this.p});
  final Map<String, dynamic> p;
  @override
  State<OdlukaDijalog> createState() => _OdlukaDijalogState();
}

class _OdlukaDijalogState extends State<OdlukaDijalog> {
  late final _komentar = TextEditingController(text: widget.p['komentar'] as String? ?? '');
  String? _mera;

  @override
  void dispose() {
    _komentar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final igrac = widget.p['vrsta'] == 'igrac';
    return AlertDialog(
      title: const Text('Odluka o prijavi'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _komentar,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Komentar za igrača',
                hintText: 'npr. Hvala, pitanje je ispravljeno.',
              ),
            ),
            if (igrac) ...[
              const Text('Ako prihvatiš:'),
              RadioGroup<String?>(
                groupValue: _mera,
                onChanged: (v) => setState(() => _mera = v),
                child: const Column(
                  children: [
                    RadioListTile<String?>(value: null, title: Text('Bez mere'), dense: true, contentPadding: EdgeInsets.zero),
                    RadioListTile<String?>(
                      value: 'sakrij_ime',
                      title: Text('Sakrij ime (bira novo)'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<String?>(
                      value: 'zabrani',
                      title: Text('Zabrani nalog'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ] else
              const Text(
                'Ako prihvatiš primedbu na pitanje, ispravku teksta radi Claude: napiši mu šta da promeni.',
                style: TextStyle(fontSize: 12.5),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Otkaži')),
        TextButton(
          onPressed: () => Navigator.pop(context, (false, _komentar.text.trim(), null)),
          child: const Text('Odbij'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (true, _komentar.text.trim(), _mera)),
          child: const Text('Prihvati'),
        ),
      ],
    );
  }
}
