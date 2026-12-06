import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analitika.dart';
import '../api.dart';
import '../prijava.dart';
import '../tema.dart';
import 'sacuvaj.dart';

/// Strana uvoda: velika sličica, naslov, kratak tekst i (po želji) bodovi kao obojene pločice.
class StranaUvoda {
  const StranaUvoda(this.slika, this.naslov, this.tekst, {this.bodovi = false, this.prenos = false});
  final String slika;
  final String naslov;
  final String tekst;
  final bool bodovi;

  /// Umesto sličice animacija: telefon → oblak → novi telefon (ekran o prijavi).
  final bool prenos;
}

/// Tekst uvoda (doteran uz pomoć ChatGPT-a, 2026-11-29). Činjenice moraju da prate pravila igre.
const straneUvoda = [
  StranaUvoda(
    '🎤',
    'Da vidimo šta znaš!',
    'Preko 10.000 pitanja iz 18 oblasti čeka na tebe. Okupi ekipu ili testiraj svoje znanje u dnevnom izazovu!',
  ),
  StranaUvoda(
    '🎛️',
    'Tvoja soba, tvoja pravila',
    'Napravi sobu i preuzmi ulogu moderatora. Biraj oblasti, broj pitanja i vreme za odgovor. '
        'Svi dobijaju isto pitanje u isto vreme!',
  ),
  StranaUvoda(
    '⚡',
    'Znanje, brzina i taktika',
    'Džoker 50:50 uklanja dva netačna odgovora. Dupli poeni dupliraju i plus i minus. '
        'Svaki džoker koristiš jednom u partiji.',
    bodovi: true,
  ),
  StranaUvoda(
    '📅',
    'Dnevna doza mozganja',
    'Svaki dan 10 istih pitanja za sve, po 15 sekundi za odgovor. Imaš samo jedan pokušaj, nema popravnog! '
        'Ujutru u 8 stiže obaveštenje o jučerašnjem plasmanu.',
  ),
  StranaUvoda(
    '👋',
    'Okupi svoju ekipu!',
    'Podeli link sobe preko Vibera ili WhatsAppa. Posle partije dodirni „+ Dodaj“ pored igrača i postaćete prijatelji, '
        'a prijatelja možeš dodati i svojim kodom (Prijatelji → Dodaj). Prijatelje zoveš u igru jednim dodirom. '
        'Na top listi prati ekipu i svoj plasman među svima.',
  ),
  StranaUvoda(
    '🎲',
    'Ekipa nije na vezi?',
    'Dodirni „Brza igra“ i odigraj partiju sa nepoznatima. Tamo igraš pod nadimkom (npr. Brzi Soko), pravo ime se ne vidi, '
        'a prijatelji postajete tek kad prihvatiš zahtev. Ako niko nije na mreži, igraš protiv snimka: ranije odigrane partije pravog igrača. '
        'Dodirom na ime igrača možeš da ga ukloniš, blokiraš ili prijaviš.',
  ),
  StranaUvoda(
    '☁️',
    'Ne kreći ispočetka',
    'Prijavi se Google ili Apple nalogom i rezultati, značke, niz izazova i prijatelji ostaju i kad promeniš telefon. '
        'Mejl ne čuvamo, a igra radi i bez prijave.',
    prenos: true,
  ),
];

/// Kratak uvod pri prvom pokretanju: samo ono što treba za prvu partiju. Ostalo (džokeri, izazov,
/// prijatelji, prijava) se objašnjava kad zatreba, a ceo uvod je u Podešavanjima.
const kratakUvod = [
  StranaUvoda(
    '🎤',
    'Da vidimo šta znaš!',
    'Preko 10.000 pitanja iz 18 oblasti. Svi dobijaju isto pitanje u isto vreme. '
        'Tačan odgovor donosi poene, a kad igrate zajedno uživo, najbrži dobija i bonus. Pogađanje se ne isplati!',
    bodovi: true,
  ),
  StranaUvoda(
    '🎲',
    'Igraj kako ti odgovara',
    'Sa društvom: napravi sobu i pošalji link preko Vibera. Brza igra: sa nepoznatima pod nadimkom. '
        'Igraj sam: 10 pitanja odmah. A svakog dana čeka te i dnevni izazov.',
  ),
];

/// Uvod sa pravilima: kratak se sam otvori pri prvom pokretanju, a ceo iz podešavanja.
class UvodEkran extends StatefulWidget {
  const UvodEkran({super.key, this.strane = straneUvoda});

  final List<StranaUvoda> strane;

  static const _kljuc = 'uvod_vidjen';

  /// Pokazuje uvod ako ga igrač još nije video na ovom telefonu.
  static Future<void> prviPut(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool(_kljuc) == true || !context.mounted) return;
    await p.setBool(_kljuc, true);
    if (!context.mounted) return;
    Analitika.i.dogadjaj('uvod_prikazan');
    final ishod = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const UvodEkran(strane: kratakUvod), fullscreenDialog: true));
    // "zavrsen", "preskocen" ili "prijava" (prijava je posle poslednjeg ekrana, pa se broji i kao završen).
    if (ishod == 'prijava') {
      Analitika.i.dogadjaj('uvod_zavrsen');
      Analitika.i.dogadjaj('uvod_prijava');
    } else {
      Analitika.i.dogadjaj(ishod == 'zavrsen' ? 'uvod_zavrsen' : 'uvod_preskocen');
    }
  }

  @override
  State<UvodEkran> createState() => _UvodEkranState();
}

class _UvodEkranState extends State<UvodEkran> {
  final _strane = PageController();
  int _i = 0;

  /// Na poslednjem ekranu nudi prijavu, ako nalog još nije sačuvan i prijava radi na ovom telefonu.
  bool _ponudiPrijavu = false;

  @override
  void initState() {
    super.initState();
    // Ponuda prijave samo u celom uvodu (u kratkom bi bila prepreka do prve partije).
    if ((Api.i.nalog?.prijave ?? const []).isEmpty && widget.strane.length > 2) {
      Prijava.dostupna()
          .then((d) {
            if (mounted) setState(() => _ponudiPrijavu = d);
          })
          .catchError((_) {});
    }
  }

  @override
  void dispose() {
    _strane.dispose();
    super.dispose();
  }

  bool get _poslednja => _i == widget.strane.length - 1;

  void _dalje() {
    if (_poslednja) {
      Navigator.of(context).pop('zavrsen');
    } else {
      _strane.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      nazad: false,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: AnimatedOpacity(
                  opacity: _poslednja ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: TextButton(
                    onPressed: _poslednja ? null : () => Navigator.of(context).pop('preskocen'),
                    child: Text('Preskoči', style: TextStyle(color: t.tekst.withValues(alpha: .8))),
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _strane,
                  itemCount: widget.strane.length,
                  onPageChanged: (i) => setState(() => _i = i),
                  itemBuilder: (_, i) => _Strana(strana: widget.strane[i], tema: t),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < widget.strane.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _i ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _i ? t.primarna : t.tekst.withValues(alpha: .3),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: _poslednja && _ponudiPrijavu
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              key: const Key('uvod-kasnije'),
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                              onPressed: () => Navigator.of(context).pop('zavrsen'),
                              child: const Text('Može kasnije', style: TextStyle(fontSize: 16)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              key: const Key('uvod-prijava'),
                              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                              onPressed: () =>
                                  Navigator.of(context).pushReplacement(
                                    MaterialPageRoute(builder: (_) => const SacuvajEkran()),
                                    result: 'prijava',
                                  ),
                              child: const Text('Prijavi se', style: TextStyle(fontSize: 16)),
                            ),
                          ),
                        ],
                      )
                    : SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const Key('uvod-dalje'),
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                          onPressed: _dalje,
                          child: Text(_poslednja ? 'Neka kviz počne!' : 'Dalje', style: const TextStyle(fontSize: 17)),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Strana extends StatelessWidget {
  const _Strana({required this.strana, required this.tema});
  final StranaUvoda strana;
  final KvizTema tema;

  @override
  Widget build(BuildContext context) {
    final t = tema;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      child: Column(
        children: [
          const SizedBox(height: 24),
          if (strana.prenos) Prenos(tema: t) else Text(strana.slika, style: const TextStyle(fontSize: 72)),
          const SizedBox(height: 24),
          Text(strana.naslov, textAlign: TextAlign.center, style: t.naslov(velicina: 26)),
          const SizedBox(height: 16),
          if (strana.bodovi) ...[
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                _Bod('+3', 'tačno', t.tacno, t),
                _Bod('+1', 'najbrži', t.istaknut, t),
                _Bod('−1', 'greška', t.netacno, t),
                _Bod('0', 'bez odgovora', t.tekst.withValues(alpha: .5), t),
              ],
            ),
            const SizedBox(height: 20),
          ],
          Text(
            strana.tekst,
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 16, tezina: FontWeight.w500).copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _Bod extends StatelessWidget {
  const _Bod(this.broj, this.opis, this.boja, this.t);
  final String broj;
  final String opis;
  final Color boja;
  final KvizTema t;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 74,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: boja.withValues(alpha: .18),
        border: Border.all(color: boja, width: 2),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(broj, style: t.naslov(velicina: 26, boja: boja)),
          const SizedBox(height: 2),
          Text(
            opis,
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 11, tezina: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Telefon → oblak → novi telefon: tačka napretka putuje iz starog telefona preko oblaka u novi.
class Prenos extends StatefulWidget {
  const Prenos({super.key, required this.tema});
  final KvizTema tema;
  @override
  State<Prenos> createState() => _PrenosState();
}

class _PrenosState extends State<Prenos> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    Widget ikona(IconData i, Color boja, double v) => Icon(i, size: v, color: boja);
    return SizedBox(
      height: 96,
      width: 260,
      child: AnimatedBuilder(
        animation: _a,
        builder: (_, _) {
          final x = _a.value; // 0..1: od starog telefona (0) preko oblaka (0.5) do novog (1)
          final stigao = x > .9;
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned(left: 0, child: ikona(Icons.phone_android, t.tekst.withValues(alpha: .55), 52)),
              ikona(Icons.cloud, t.primarna, 64),
              Positioned(top: 38, child: Icon(Icons.check, size: 22, color: t.pozadinaBoja.withValues(alpha: .9))),
              Positioned(
                right: 0,
                child: ikona(Icons.phone_iphone, stigao ? t.tacno : t.tekst.withValues(alpha: .55), 52),
              ),
              Positioned(
                left: 40 + x * 164,
                top: 22 + 20 * (2 * x - 1) * (2 * x - 1),
                child: Opacity(
                  opacity: x < .05 || x > .95 ? 0 : 1,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(color: t.istaknut, shape: BoxShape.circle),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
