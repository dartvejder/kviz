import 'package:flutter/material.dart';

import '../api.dart';
import '../pozivnica.dart';
import '../reklame.dart';
import '../tema.dart';
import 'igra.dart';
import 'prijatelji.dart';

/// "Izazovi prijatelje" sa kraja partije (igra sam, brza igra): biraju se prijatelji iz Kviza (dobiju
/// push) ili se deli link onima koji još nemaju igru. Svaki igra ista pitanja protiv mog rezultata,
/// kad mu odgovara; ja dobijam push kad neko završi.
Future<void> izazoviPrijatelje(BuildContext context, int snimak, int poeni) async {
  final poruke = ScaffoldMessenger.of(context);
  final izabrani = <String>{};
  final izbor = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) {
      final t = temaOd(c);
      final link = Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              key: const Key('duel-link'),
              onPressed: () => Navigator.pop(c, 'link'),
              icon: const Icon(Icons.share),
              label: const Text('Podeli izazov'),
            ),
            const SizedBox(height: 4),
            Text(
              'Za prijatelje koji još nisu u Kvizu.',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 12.5, boja: t.tekst.withValues(alpha: .75)),
            ),
          ],
        ),
      );
      // SafeArea: donji deo (Podeli izazov) iznad Android navigacione trake.
      return SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.of(c).size.height * .75,
          child: FutureBuilder(
            future: Api.i.prijatelji(),
            builder: (c, snap) {
              final zaglavlje = Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Izazovi prijatelje', style: t.naslov(velicina: 20, tezina: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      'Svako igra ista pitanja protiv tvog rezultata, kad mu odgovara.',
                      style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .8)),
                    ),
                  ],
                ),
              );
              if (snap.hasError) {
                return Column(
                  children: [
                    zaglavlje,
                    Expanded(child: Center(child: Text('${snap.error}'))),
                    link,
                  ],
                );
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final lista = snap.data!;
              if (lista.isEmpty) {
                // Bez prazne liste: odmah link.
                return Column(
                  children: [
                    zaglavlje,
                    const Expanded(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Još nemaš prijatelje u Kvizu. Pošalji link, pa kad tvoj prijatelj odigra, postajete prijatelji.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                    link,
                  ],
                );
              }
              return StatefulBuilder(
                builder: (c, postavi) => Column(
                  children: [
                    zaglavlje,
                    Expanded(
                      child: ListaPrijatelja(lista: lista, izabrani: izabrani, promena: () => postavi(() {})),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const Key('duel-posalji'),
                          onPressed: izabrani.isEmpty ? null : () => Navigator.pop(c, 'posalji'),
                          child: Text(
                            izabrani.isEmpty ? 'Izaberi prijatelje' : 'Izazovi ${izabrani.length} prijatelja',
                          ),
                        ),
                      ),
                    ),
                    link,
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
  if (izbor == 'link') {
    if (context.mounted) await podeliDuel(context, snimak, poeni);
    return;
  }
  if (izbor != 'posalji') return;
  try {
    await Api.i.izazovi(snimak, izabrani.toList());
    poruke.showSnackBar(const SnackBar(content: Text('Izazov je poslat! Javićemo ti kad stignu rezultati.')));
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Ekran izazova: "Marko te izaziva!", pa Prihvati izazov (partija protiv njegovog snimka) ili Kasnije.
class DuelPozivEkran extends StatefulWidget {
  const DuelPozivEkran({super.key, required this.duel});

  /// snimak, ime, avatar, pitanja
  final Map<String, dynamic> duel;

  @override
  State<DuelPozivEkran> createState() => _DuelPozivEkranState();
}

class _DuelPozivEkranState extends State<DuelPozivEkran> {
  bool _radim = false;

  Future<void> _prihvati() async {
    setState(() => _radim = true);
    try {
      final r = await Api.i.senka(duel: widget.duel['snimak'] as int);
      if (r == null || !mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: r.$1)));
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ja = Api.i.nalog!;
    final d = widget.duel;
    final ime = d['ime'] as String? ?? 'Prijatelj';
    Widget lice(String avatar, String natpis) => Column(
      children: [
        Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.povrsina2,
            shape: BoxShape.circle,
            border: Border.all(color: t.istaknut, width: 2),
          ),
          child: Text(avatar, style: const TextStyle(fontSize: 38)),
        ),
        const SizedBox(height: 6),
        Text(natpis, style: t.naslov(velicina: 16, tezina: FontWeight.w700)),
      ],
    );
    return KvizEkran(
      tema: t,
      naslov: 'Duel',
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                '$ime te izaziva!',
                textAlign: TextAlign.center,
                style: t.naslov(velicina: 26, tezina: FontWeight.w800),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  lice(d['avatar'] as String? ?? '🙂', ime),
                  Text(
                    'VS',
                    style: t.naslov(velicina: 22, boja: t.istaknut, tezina: FontWeight.w900),
                  ),
                  lice(ja.avatar, 'Ti'),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'Odgovaraš na ista pitanja kao $ime. Ko je bolji, saznaješ na kraju.',
                textAlign: TextAlign.center,
                style: t.tekstStil(velicina: 15),
              ),
              const SizedBox(height: 6),
              Text(
                '${d['pitanja'] ?? 10} pitanja · bodovi: tačan +3, netačan −1',
                textAlign: TextAlign.center,
                style: t.tekstStil(velicina: 13, boja: t.tekst.withValues(alpha: .75)),
              ),
              const SizedBox(height: 28),
              Opacity(
                opacity: _radim ? .55 : 1,
                child: TemaDugme(
                  key: const Key('duel-prihvati'),
                  glavno: true,
                  poravnanje: MainAxisAlignment.center,
                  onTap: _radim ? null : _prihvati,
                  child: const Text('Prihvati izazov'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kasnije')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Prijatelji → Dueli: izazovi koji čekaju mene i moji izazovi sa poretkom svih koje sam izazvao.
class DueliEkran extends StatefulWidget {
  const DueliEkran({super.key, this.otvoriNovi = false});

  /// Dodir na push "te izaziva": odmah otvara najnoviji izazov koji čeka.
  final bool otvoriNovi;

  @override
  State<DueliEkran> createState() => _DueliEkranState();
}

class _DueliEkranState extends State<DueliEkran> {
  late Future<Map<String, dynamic>> _dueli = _ucitaj();

  Future<Map<String, dynamic>> _ucitaj() async {
    final d = await Api.i.dueli();
    final cekaju = (d['cekaju'] as List).cast<Map<String, dynamic>>();
    if (widget.otvoriNovi && cekaju.isNotEmpty && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _igraj(cekaju.first));
    }
    return d;
  }

  bool _otvoren = false;

  Future<void> _igraj(Map<String, dynamic> duel) async {
    if (_otvoren) return;
    _otvoren = true;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => DuelPozivEkran(duel: duel)));
    _otvoren = false;
    if (mounted) setState(() => _dueli = Api.i.dueli());
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final slabo = t.tekst.withValues(alpha: .72);
    Widget naslov(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
      child: Text(
        s,
        style: t.tekstStil(velicina: 12, boja: t.istaknut, tezina: FontWeight.w900).copyWith(letterSpacing: 1.6),
      ),
    );
    return KvizEkran(
      tema: t,
      naslov: 'Dueli',
      dno: const BanerReklama(),
      body: FutureBuilder(
        future: _dueli,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final cekaju = (snap.data!['cekaju'] as List).cast<Map<String, dynamic>>();
          final moji = (snap.data!['moji'] as List).cast<Map<String, dynamic>>();
          if (cekaju.isEmpty && moji.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Još nema duela. Posle partije „Igraj sam“ ili brze igre izaberi „Izazovi prijatelje“: '
                  'oni igraju ista pitanja protiv tvog rezultata, kad im odgovara.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (cekaju.isNotEmpty) ...[
                naslov('ČEKAJU NA TEBE'),
                for (final d in cekaju)
                  DuelCekaKartica(duel: d, kada: _kada(d['vreme'] as int), igraj: () => _igraj(d)),
              ],
              for (final m in moji) ...[naslov('TVOJ IZAZOV · ${_datum(m['vreme'] as int)}'), ..._poredak(m, t, slabo)],
            ],
          );
        },
      ),
    );
  }

  /// Poredak jednog mog izazova: ja i svi koje sam izazvao (ko još nije igrao, na dnu).
  List<Widget> _poredak(Map<String, dynamic> m, KvizTema t, Color slabo) {
    final ja = Api.i.nalog!;
    final redovi = <(String, String, int?, bool)>[
      (ja.avatar, 'Ti', m['poeni'] as int, true),
      for (final i in (m['igraci'] as List).cast<Map<String, dynamic>>())
        (i['avatar'] as String, i['ime'] as String, i['poeni'] as int?, false),
    ];
    final odigrali = redovi.where((r) => r.$3 != null).toList()..sort((a, b) => b.$3!.compareTo(a.$3!));
    final cekaju = redovi.where((r) => r.$3 == null).toList();
    return [
      for (final (k, r) in odigrali.indexed)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: t.povrsina2,
            borderRadius: BorderRadius.circular(t.zaobljenje),
            border: r.$4 ? Border.all(color: t.istaknut, width: 1.5) : null,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text('${k + 1}.', style: t.tekstStil(velicina: 15, tezina: FontWeight.w700)),
              ),
              Text(r.$1, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Expanded(child: Text(r.$2, overflow: TextOverflow.ellipsis)),
              Text('${r.$3}', style: t.naslov(velicina: 16, tezina: FontWeight.w800)),
            ],
          ),
        ),
      for (final r in cekaju)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              const SizedBox(width: 26),
              Text(r.$1, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.$2,
                  style: TextStyle(color: slabo),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('čeka se', style: TextStyle(color: slabo)),
            ],
          ),
        ),
    ];
  }

  String _datum(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day}. ${d.month}.';
  }

  String _kada(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inHours < 1) return 'upravo';
    if (d.inHours < 24) return 'pre ${d.inHours} h';
    return d.inDays == 1 ? 'juče' : 'pre ${d.inDays} dana';
  }
}

/// Duel koji čeka na mene: ko izaziva, kada, i dugme Igraj.
class DuelCekaKartica extends StatelessWidget {
  const DuelCekaKartica({super.key, required this.duel, required this.kada, required this.igraj});
  final Map<String, dynamic> duel;
  final String kada;
  final VoidCallback igraj;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Text(duel['avatar'] as String, style: const TextStyle(fontSize: 28)),
      title: Text('${duel['ime']} te izaziva'),
      subtitle: Text(kada),
      trailing: FilledButton(
        onPressed: igraj,
        // Tema daje dugmetu punu širinu; u redu liste mora biti usko, inače naslovu ne ostane mesta.
        style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
        child: const Text('Igraj'),
      ),
    ),
  );
}
