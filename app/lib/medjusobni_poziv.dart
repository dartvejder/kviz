import 'package:flutter/material.dart';

import 'api.dart';
import 'ekrani/igra.dart';
import 'moje_sobe.dart';
import 'tema.dart';
import 'avatari.dart';

/// Međusobni poziv: Marko je već pozvao Anu u svoju sobu, a Ana sad zove Marka. Umesto druge sobe
/// sa po jednim igračem, Ani se nudi da uđe kod Marka (i povede ostale koje je označila).

/// Pozivi za mene od [ids], u sobe koje još čekaju igrače i u kojima je onaj ko zove sada tu.
Future<List<Map<String, dynamic>>> poziviOd(Iterable<String> ids) async {
  final skup = ids.toSet();
  try {
    final lista = await Api.i.pozivi().timeout(const Duration(seconds: 6));
    return zoveMe(lista, skup);
  } catch (_) {
    // Bez odgovora: radi kao ranije (nova soba); server svakako hvata poziv u istom trenutku.
    return const [];
  }
}

/// Iz liste mojih poziva: oni od [ids] (null: od svih) u čijoj je sobi pozivalac sada, najviše
/// jedan po osobi (najnoviji; lista stiže od najnovijeg).
List<Map<String, dynamic>> zoveMe(List<Map<String, dynamic>> pozivi, [Set<String>? ids]) {
  final r = <String, Map<String, dynamic>>{};
  for (final p in pozivi) {
    final id = p['id'] as String?;
    if (id == null || (ids != null && !ids.contains(id)) || p['tu'] != true) continue;
    r.putIfAbsent(id, () => p);
  }
  return r.values.toList();
}

/// "Ana", "Ana i Ivan", "Ana, Ivan i Mila": ko još dobija poziv u tu sobu.
String kogaVodim(List<String> imena) {
  if (imena.length < 2) return imena.join();
  return '${imena.sublist(0, imena.length - 1).join(', ')} i ${imena.last}';
}

/// Prozor "Marko te je već pozvao!". Vraća kod sobe u koju ulazim, '' za "ipak moja soba"
/// ili null ako je prozor zatvoren. [vodim]: imena ostalih označenih (dobijaju poziv u tu sobu).
Future<String?> pitajVecPozvan(
  BuildContext context,
  List<Map<String, dynamic>> zovu, {
  List<String> vodim = const [],
  String drugo = 'Ipak napravi svoju sobu',
  @visibleForTesting bool proveriSobu = true,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      final t = temaOd(c);
      final prvi = zovu.first;
      final sitno = t.tekstStil(velicina: 13.5, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .75));
      final vise = zovu.length > 1;
      final povedi = kogaVodim(vodim);
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _VelikiAvatar(avatar: vise ? '📨' : prvi['avatar'] as String? ?? '🙂')),
              const SizedBox(height: 12),
              Text(
                vise ? 'Već su te pozvali!' : '${prvi['ime']} te je već pozvao!',
                key: const Key('vec-pozvan'),
                textAlign: TextAlign.center,
                style: t.naslov(velicina: 21, tezina: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                vise
                    ? 'Izaberi u čiju sobu ulaziš. Nema potrebe za novom sobom.'
                    : 'Čeka te u svojoj sobi (${_pre(prvi['vreme'])}). Nema potrebe za novom sobom.',
                textAlign: TextAlign.center,
                style: sitno,
              ),
              if (!vise && proveriSobu) _KoJeUSobi(kod: prvi['kod'] as String, stil: sitno),
              const SizedBox(height: 14),
              for (final p in zovu) ...[
                FilledButton(
                  key: Key('udji-kod-${p['id']}'),
                  onPressed: () => Navigator.pop(c, p['kod'] as String),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  child: Text(
                    vise ? '${emojiAvatara(p['avatar'])} Uđi kod: ${p['ime']}' : 'Uđi u sobu: ${p['ime']}',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton(
                key: const Key('ipak-moja-soba'),
                onPressed: () => Navigator.pop(c, ''),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: Text(drugo),
              ),
              if (povedi.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Poziv u tu sobu dobija i: $povedi.', textAlign: TextAlign.center, style: sitno),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Pozvali smo jedno drugo u istom trenutku: njegov poziv je stigao prvi. Ako sam sama u svojoj
/// sobi, prelazim kod njega posle kratkog odbrojavanja (može "Ostani ovde"); ako sam pozvala još
/// nekog, samo pitam. Vraća kod sobe u koju prelazim ili null.
Future<String?> pitajIstovremeno(BuildContext context, Map<String, dynamic> on, {required bool sama}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (c) => _Istovremeno(on: on, sama: sama),
  );
}

class _Istovremeno extends StatefulWidget {
  const _Istovremeno({required this.on, required this.sama});
  final Map<String, dynamic> on;
  final bool sama;
  @override
  State<_Istovremeno> createState() => _IstovremenoState();
}

class _IstovremenoState extends State<_Istovremeno> {
  int _ostalo = 3;

  @override
  void initState() {
    super.initState();
    if (widget.sama) _kucaj();
  }

  Future<void> _kucaj() async {
    while (mounted && _ostalo > 0) {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      setState(() => _ostalo--);
    }
    if (mounted) Navigator.pop(context, widget.on['kod'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final ime = widget.on['ime'] as String? ?? '';
    final sitno = t.tekstStil(velicina: 13.5, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .75));
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: _VelikiAvatar(avatar: widget.on['avatar'] as String? ?? '🙂')),
            const SizedBox(height: 12),
            Text(
              '$ime je tebe pozvao baš sad',
              key: const Key('istovremeno'),
              textAlign: TextAlign.center,
              style: t.naslov(velicina: 21, tezina: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              widget.sama
                  ? 'Pozvali ste jedno drugo u isto vreme. Njegov poziv je stigao prvi, pa idete u njegovu sobu.'
                  : 'Pozvali ste jedno drugo u isto vreme, pa mu tvoj poziv nije poslat. '
                        'Možeš da pređeš kod njega, a ostali koje si pozvao dobijaju poziv u tu sobu.',
              textAlign: TextAlign.center,
              style: sitno,
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('predji-kod-njega'),
              onPressed: () => Navigator.pop(context, widget.on['kod'] as String),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: Text(widget.sama ? 'Prelazim u sobu: $ime… $_ostalo' : 'Pređi kod: $ime'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('ostani-ovde'),
              onPressed: () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ostani ovde'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uđi u sobu prijatelja koji me je pozvao; [povedi] dobijaju poziv u tu sobu (server traži da sam
/// već u njoj, pa prvo ulazim). Moj poziv u tu sobu se briše sa početnog ekrana.
Future<void> udjiKodPrijatelja(NavigatorState nav, String kod, {List<String> povedi = const []}) async {
  Api.i.skloniPoziv(kod).ignore();
  if (povedi.isNotEmpty) {
    final soba = Api.i.udji(kod);
    try {
      await soba.stanja.first.timeout(const Duration(seconds: 8));
      await Api.i.pozovi(kod, povedi);
    } catch (_) {
      // Ulazak u sobu je važniji; ostale može da pozove i iz sobe.
    } finally {
      soba.zatvori();
    }
  }
  await nav.pushReplacement(MaterialPageRoute(builder: (_) => IgraEkran(kod: kod)));
}

/// Napuštam svoju (praznu) sobu i prelazim kod prijatelja.
Future<void> predjiKodPrijatelja(NavigatorState nav, Soba moja, String kod, {List<String> povedi = const []}) async {
  moja.izadji();
  MojeSobe.zaboravi(moja.kod).ignore();
  await udjiKodPrijatelja(nav, kod, povedi: povedi);
}

String _pre(Object? vreme) {
  if (vreme is! int) return 'malopre';
  final min = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(vreme)).inMinutes;
  if (min < 1) return 'malopre';
  if (min < 60) return 'pre $min min';
  return 'pre ${min ~/ 60} h';
}

/// "U sobi: 🦊 Marko · 🐯 Jelena" (ako se stigne da učita).
class _KoJeUSobi extends StatelessWidget {
  const _KoJeUSobi({required this.kod, required this.stil});
  final String kod;
  final TextStyle stil;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Api.i.pregledSobe(kod).timeout(const Duration(seconds: 5)),
      builder: (c, snap) {
        final ceka = ((snap.data?['ceka'] as List?) ?? const []).cast<Map<String, dynamic>>();
        if (ceka.isEmpty) return const SizedBox(height: 4);
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'U sobi: ${ceka.map((i) => '${emojiAvatara(i['avatar'])} ${i['ime']}').join(' · ')}',
            textAlign: TextAlign.center,
            style: stil,
          ),
        );
      },
    );
  }
}

class _VelikiAvatar extends StatelessWidget {
  const _VelikiAvatar({required this.avatar});
  final String avatar;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Container(
      width: 76,
      height: 76,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.povrsina2,
        shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
        border: Border.all(color: t.istaknut, width: 3),
        boxShadow: [BoxShadow(color: t.istaknut.withValues(alpha: .35), blurRadius: 20)],
      ),
      child: AvatarSlika(avatar, velicina: 42),
    );
  }
}
