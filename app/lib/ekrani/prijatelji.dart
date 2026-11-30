import 'package:flutter/material.dart';

import '../api.dart';
import '../pozivnica.dart';
import '../tema.dart';
import 'dueli.dart';
import 'igra.dart';
import 'top.dart' show partija;

/// Krug prijatelja: ljudi sa kojima si igrao i oni koji su prihvatili tvoj link (ili ti njihov).
/// Izabrani dobijaju poziv u novu sobu. Meni pored imena: ukloni, blokiraj, prijavi.
class PrijateljiEkran extends StatefulWidget {
  const PrijateljiEkran({super.key});
  @override
  State<PrijateljiEkran> createState() => _PrijateljiEkranState();
}

class _PrijateljiEkranState extends State<PrijateljiEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.prijatelji();

  void _osvezi() => setState(() => _lista = Api.i.prijatelji());

  Future<void> _dodaj(BuildContext c) async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      final link = await Api.i.licniLink();
      if (c.mounted) await podeliLicniLink(c, link);
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  final Set<String> _izabrani = {};
  bool _radim = false;

  Future<void> _pozovi() async {
    if (_izabrani.isEmpty) return;
    setState(() => _radim = true);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final kod = await Api.i.novaSoba();
      // Prvo uđi u sobu (server proverava da si u njoj), pa pošalji pozive.
      final soba = Api.i.udji(kod);
      await soba.stanja.first.timeout(const Duration(seconds: 8));
      final n = await Api.i.pozovi(kod, _izabrani.toList());
      soba.zatvori();
      poruke.showSnackBar(SnackBar(content: Text(n == 1 ? 'Poziv je poslat.' : 'Poslato poziva: $n')));
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod, nova: true)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Prijatelji',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          final dodaj = Builder(
            builder: (c) => TextButton.icon(
              onPressed: () => _dodaj(c),
              icon: const Icon(Icons.person_add),
              label: const Text('Dodaj prijatelja (pošalji link)'),
            ),
          );
          final nedavni = TextButton.icon(
            key: const Key('nedavni-igraci'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NedavniEkran())),
            icon: const Icon(Icons.history),
            label: const Text('Nedavni igrači iz brze igre'),
          );
          final dueli = TextButton.icon(
            key: const Key('dueli'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DueliEkran())),
            icon: const Text('⚔️'),
            label: const Text('Dueli'),
          );
          if (lista.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Tvoj krug prijatelja je prazan. U njemu su svi sa kojima odigraš partiju i svi koji '
                      'prihvate tvoj link (Viber, WhatsApp...). Samo njih možeš da zoveš odavde i samo njih '
                      'vidiš na top listi.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    dodaj,
                    nedavni,
                    dueli,
                  ],
                ),
              ),
            );
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Izaberi koga zoveš. Dobiće obaveštenje i poziv na početnom ekranu.',
                  textAlign: TextAlign.center,
                  style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w500),
                ),
              ),
              Wrap(alignment: WrapAlignment.center, children: [dodaj, nedavni, dueli]),
              Expanded(
                child: ListaPrijatelja(
                  lista: lista,
                  izabrani: _izabrani,
                  promena: () => setState(() {}),
                  meni: (p) async {
                    if (await meniIgraca(context, p, prijatelj: true)) {
                      _izabrani.remove(p['id']);
                      _osvezi();
                    }
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: TemaDugme(
                  glavno: true,
                  poravnanje: MainAxisAlignment.center,
                  onTap: _izabrani.isEmpty || _radim ? null : _pozovi,
                  child: Text(_izabrani.isEmpty ? 'Izaberi prijatelje' : 'Nova igra i pozovi (${_izabrani.length})'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Spisak prijatelja sa kvačicama.
class ListaPrijatelja extends StatelessWidget {
  const ListaPrijatelja({
    super.key,
    required this.lista,
    required this.izabrani,
    required this.promena,
    this.vecTu,
    this.meni,
  });
  final List<Map<String, dynamic>> lista;
  final Set<String> izabrani;
  final VoidCallback promena;

  /// Ko je već u sobi (ne nudi se).
  final Set<String>? vecTu;

  /// Meni pored imena (ukloni, blokiraj, prijavi).
  final void Function(Map<String, dynamic>)? meni;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ponudi = lista.where((p) => !(vecTu?.contains(p['id']) ?? false)).toList();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      itemCount: ponudi.length,
      itemBuilder: (context, k) {
        final p = ponudi[k];
        final id = p['id'] as String;
        final n = p['partija'] as int? ?? 0;
        return Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                value: izabrani.contains(id),
                onChanged: (da) {
                  da == true ? izabrani.add(id) : izabrani.remove(id);
                  promena();
                },
                secondary: Text(p['avatar'], style: const TextStyle(fontSize: 28)),
                title: Text(p['ime']),
                subtitle: Text(
                  n > 0 ? 'Zajedno: ${partija(n)}' : 'Prijatelj preko linka',
                  style: t.tekstStil(velicina: 12.5),
                ),
              ),
            ),
            if (meni != null) IconButton(tooltip: 'Više', icon: const Icon(Icons.more_vert), onPressed: () => meni!(p)),
          ],
        );
      },
    );
  }
}

/// Iz čekaonice: pozovi prijatelje iz Kviza u ovu sobu.
Future<void> pozoviUSobu(BuildContext context, String kod, Set<String> vecTu) async {
  final poruke = ScaffoldMessenger.of(context);
  final izabrani = <String>{};
  final posalji = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SizedBox(
      height: MediaQuery.of(c).size.height * .7,
      child: FutureBuilder(
        future: Api.i.prijatelji(),
        builder: (c, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.data!.where((p) => !vecTu.contains(p['id'])).isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nema koga da pozoveš odavde. Ovde je tvoj krug prijatelja: oni sa kojima si igrao '
                  'i oni koji su prihvatili tvoj link.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return StatefulBuilder(
            builder: (c, postavi) => Column(
              children: [
                const Padding(padding: EdgeInsets.all(16), child: Text('Pozovi prijatelje iz Kviza')),
                Expanded(
                  child: ListaPrijatelja(
                    lista: snap.data!,
                    izabrani: izabrani,
                    vecTu: vecTu,
                    promena: () => postavi(() {}),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: izabrani.isEmpty ? null : () => Navigator.pop(c, true),
                    child: Text('Pošalji poziv (${izabrani.length})'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
  if (posalji != true) return;
  try {
    final n = await Api.i.pozovi(kod, izabrani.toList());
    poruke.showSnackBar(SnackBar(content: Text(n == 1 ? 'Poziv je poslat.' : 'Poslato poziva: $n')));
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Meni za drugog igrača: ukloni iz kruga, blokiraj, prijavi. Vraća true ako je nešto promenjeno
/// (igrač više nije u krugu). [prijatelj]: nudi se i obično uklanjanje.
/// [zahtevIzSobe]: kod sobe brze igre, pa se nudi "Pošalji zahtev za prijateljstvo".
Future<bool> meniIgraca(
  BuildContext context,
  Map<String, dynamic> igrac, {
  bool prijatelj = false,
  String? zahtevIzSobe,
}) async {
  final poruke = ScaffoldMessenger.of(context);
  final id = igrac['id'] as String;
  final ime = igrac['ime'] as String? ?? 'Igrač';
  final izbor = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Text(igrac['avatar'] as String? ?? '', style: const TextStyle(fontSize: 28)),
            title: Text(ime),
            // Međusobni skor: partije u kojima ste oboje igrali.
            subtitle: prijatelj
                ? FutureBuilder(
                    future: Api.i.medjusobno(id),
                    builder: (_, snap) {
                      final m = snap.data;
                      if (m == null) return const Text(' ');
                      final n = m['partija'] as int? ?? 0;
                      if (n == 0) return const Text('Još niste igrali zajedno.');
                      return Text('Zajedno ${partija(n)} · pobede: ti ${m['ja']}, $ime ${m['on']}');
                    },
                  )
                : null,
          ),
          if (zahtevIzSobe != null)
            ListTile(
              leading: const Icon(Icons.person_add),
              title: const Text('Pošalji zahtev za prijateljstvo'),
              subtitle: const Text('Kad prihvati, videćete puna imena i bićete u istom krugu.'),
              onTap: () => Navigator.pop(c, 'zahtev'),
            ),
          if (prijatelj)
            ListTile(
              leading: const Icon(Icons.person_remove),
              title: const Text('Ukloni iz prijatelja'),
              subtitle: const Text('Ne vidite se više na listama i ne možete da se zovete.'),
              onTap: () => Navigator.pop(c, 'ukloni'),
            ),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('Blokiraj'),
            subtitle: const Text('Kao uklanjanje, a uz to ne može da uđe u tvoje sobe.'),
            onTap: () => Navigator.pop(c, 'blokiraj'),
          ),
          ListTile(
            leading: const Icon(Icons.flag),
            title: const Text('Prijavi igrača'),
            subtitle: const Text('Uvredljivo ime ili ponašanje'),
            onTap: () => Navigator.pop(c, 'prijavi'),
          ),
        ],
      ),
    ),
  );
  if (izbor == null || !context.mounted) return false;
  try {
    if (izbor == 'zahtev') {
      final poruka = await Api.i.posaljiZahtev(zahtevIzSobe!, id);
      poruke.showSnackBar(SnackBar(content: Text(poruka)));
      return false;
    }
    if (izbor == 'prijavi') {
      final razlog = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Prijavi: $ime'),
          children: [
            for (final (k, opis) in const [
              ('ime', 'Uvredljivo ime'),
              ('ponasanje', 'Ponašanje u igri'),
              ('drugo', 'Drugo'),
            ])
              SimpleDialogOption(onPressed: () => Navigator.pop(c, k), child: Text(opis)),
          ],
        ),
      );
      if (razlog == null) return false;
      await Api.i.prijaviIgraca(id, razlog, '');
      poruke.showSnackBar(const SnackBar(content: Text('Hvala, prijava je poslata (vidi Podešavanja → Moje prijave). Možeš i da ga blokiraš.')));
      return false;
    }
    final blok = izbor == 'blokiraj';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(blok ? 'Blokiraj: $ime?' : 'Ukloni: $ime?'),
        content: Text(
          blok
              ? 'Nestaćete jedno drugom sa listi prijatelja i top lista, ne možete da se zovete, '
                    'i $ime ne može da uđe u tvoje sobe. Možeš da poništiš u Podešavanjima.'
              : 'Nestaćete jedno drugom sa listi prijatelja i top lista i ne možete da se zovete. '
                    'Nova zajednička partija vas ne vraća u krug, samo novi link. Možeš da poništiš u Podešavanjima.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(blok ? 'Blokiraj' : 'Ukloni')),
        ],
      ),
    );
    if (ok != true) return false;
    await Api.i.raskini(id, blok: blok);
    poruke.showSnackBar(SnackBar(content: Text(blok ? '$ime je blokiran.' : '$ime više nije u tvom krugu.')));
    return true;
  } on Exception catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('$e')));
    return false;
  }
}

/// Uklonjeni i blokirani igrači (Podešavanja): vraćanje u krug ili odblokiranje.
class RaskidiEkran extends StatefulWidget {
  const RaskidiEkran({super.key});
  @override
  State<RaskidiEkran> createState() => _RaskidiEkranState();
}

class _RaskidiEkranState extends State<RaskidiEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.raskidi();

  Future<void> _vrati(Map<String, dynamic> r) async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      await Api.i.vratiRaskid(r['id'] as String);
      poruke.showSnackBar(
        SnackBar(
          content: Text(
            r['blok'] == 1
                ? '${r['ime']} je odblokiran.'
                : 'Poništeno. Ako ste igrali zajedno, ${r['ime']} je opet u tvom krugu.',
          ),
        ),
      );
      setState(() => _lista = Api.i.raskidi());
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Uklonjeni i blokirani',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Nikog nisi uklonio ni blokirao.')),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              for (final r in lista)
                ListTile(
                  leading: Text(r['avatar'] as String, style: const TextStyle(fontSize: 28)),
                  title: Text(r['ime'] as String),
                  subtitle: Text(r['blok'] == 1 ? 'Blokiran' : 'Uklonjen iz prijatelja'),
                  trailing: TextButton(
                    onPressed: () => _vrati(r),
                    child: Text(r['blok'] == 1 ? 'Odblokiraj' : 'Poništi'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Nedavni igrači iz brze igre (poslednjih 7 dana) koji ti još nisu prijatelji: avatar i nadimak,
/// i dugme "Pošalji zahtev". Prijatelji postajete kad on prihvati.
class NedavniEkran extends StatefulWidget {
  const NedavniEkran({super.key});
  @override
  State<NedavniEkran> createState() => _NedavniEkranState();
}

class _NedavniEkranState extends State<NedavniEkran> {
  late Future<List<Map<String, dynamic>>> _lista = Api.i.nedavni();
  final Set<String> _poslato = {};

  Future<void> _posalji(Map<String, dynamic> p) async {
    final poruke = ScaffoldMessenger.of(context);
    try {
      final poruka = await Api.i.posaljiZahtev(null, p['id'] as String);
      setState(() => _poslato.add(p['id'] as String));
      poruke.showSnackBar(SnackBar(content: Text(poruka)));
    } on Exception catch (e) {
      poruke.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _kada(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inHours < 1) return 'malopre';
    if (d.inHours < 24) return 'pre ${d.inHours} h';
    return d.inDays == 1 ? 'juče' : 'pre ${d.inDays} dana';
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Nedavni igrači',
      body: FutureBuilder(
        future: _lista,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lista = snap.data!;
          if (lista.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Ovde su igrači iz brze igre sa kojima si igrao u poslednjih 7 dana, a još vam nisu prijatelji. '
                  'Za sada ih nema.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _lista = Api.i.nedavni());
              await _lista;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Igrači iz brze igre u poslednjih 7 dana. Vidiš samo nadimak; pravo ime vidiš kad prihvati zahtev.',
                  textAlign: TextAlign.center,
                  style: t.tekstStil(velicina: 13.5, tezina: FontWeight.w500),
                ),
                const SizedBox(height: 12),
                for (final p in lista)
                  RedTeme(
                    child: Row(
                      children: [
                        Text(p['avatar'] as String, style: const TextStyle(fontSize: 26)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p['ime'] as String, style: t.naslov(velicina: 16, tezina: FontWeight.w700)),
                              Text(
                                '${p['partija']} ${(p['partija'] as int) == 1 ? 'partija' : 'partije'} · ${_kada(p['poslednja'] as int)}',
                                style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                        if (p['zahtev'] != null || _poslato.contains(p['id']))
                          Text('Zahtev poslat', style: t.tekstStil(velicina: 13))
                        else
                          FilledButton(onPressed: () => _posalji(p), child: const Text('Pošalji zahtev')),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
