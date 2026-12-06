import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'tema.dart';
import 'zvuk.dart';
import 'avatari.dart';

/// Brza igra sa nepoznatima i "Dostupan za brzu igru" (prekidač ispod dugmeta Brza igra; podrazumevano
/// isključeno dok igrač prvi put ne pristane). Igrač ulazi u red, a server spoji 2 do 6 igrača u novu
/// sobu, gde se vidi samo avatar i nadimak koji je igrač izabrao sa liste. Dostupni na početnom ekranu
/// vide "X traži partiju" i mogu da se priključe. Takva partija ne pravi prijateljstvo.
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

/// Nadimci za brzu igru: ISTA lista i isti račun kao server/src/nadimci.ts (test na serveru proverava
/// da se liste poklapaju). Igrač bira pridev i životinju; dok ne izabere, važi nadimak iz id-ja.
/// U sobi važi ono što pošalje server (ako je nadimak već zauzet, server dodeli sledeći slobodan).
const pridevi = [
  "Brzi", "Hrabri", "Mudri", "Veseli", "Snažni", "Lukavi", "Vešti", "Smeli", "Plavi", "Zlatni",
  "Srebrni", "Crveni", "Zeleni", "Tihi", "Vredni", "Odvažni", "Nasmejani", "Razigrani", "Pametni", "Okretni",
  "Budni", "Ponosni", "Sjajni", "Hitri", "Vatreni", "Ledeni", "Noćni", "Planinski", "Šumski", "Mali",
  "Veliki", "Čupavi", "Pegavi", "Prugasti", "Mirni", "Strpljivi", "Srećni", "Dobri", "Gromki", "Snalažljivi",
];

const zivotinje = [
  "Soko", "Vuk", "Medved", "Lav", "Tigar", "Ris", "Jež", "Zec", "Orao", "Delfin",
  "Pingvin", "Jazavac", "Dabar", "Galeb", "Gavran", "Slavuj", "Labud", "Jelen", "Bizon", "Gepard",
  "Leopard", "Kengur", "Papagaj", "Pelikan", "Krokodil", "Kit", "Hrčak", "Leptir", "Kameleon", "Rakun",
  "Tukan", "Ovan", "Konj", "Som", "Detlić", "Vrabac", "Ždral", "Fazan", "Paun", "Mungos",
];

String nadimakZa(String id) {
  var h = 0x811c9dc5;
  for (final c in id.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  final n = h % (pridevi.length * zivotinje.length);
  return '${pridevi[n % pridevi.length]} ${zivotinje[(n ~/ pridevi.length) % zivotinje.length]}';
}

/// Moj nadimak: izabrani, a dok ga nema, onaj iz id-ja (isti kao na serveru).
String mojNadimak() => Api.i.nalog?.nadimak ?? nadimakZa(Api.i.nalog?.id ?? '');

const objasnjenjeNadimka =
    'Kad igraš sa nepoznatima, oni vide samo tvoj avatar i nadimak, nikad tvoje ime. '
    'Prijatelji u sobama i na top listi i dalje vide tvoje pravo ime.';

/// Biranje nadimka: pridev + životinja sa liste i kockica za nasumičan izbor.
class BiracNadimka extends StatefulWidget {
  const BiracNadimka({super.key, required this.pocetni, required this.promena, this.avatar});
  final String pocetni;
  final ValueChanged<String> promena;
  final String? avatar;
  @override
  State<BiracNadimka> createState() => _BiracNadimkaState();
}

class _BiracNadimkaState extends State<BiracNadimka> {
  late String _pridev, _zivotinja;
  int _kljuc = 0;

  @override
  void initState() {
    super.initState();
    final d = widget.pocetni.split(' ');
    _pridev = pridevi.contains(d.first) ? d.first : pridevi.first;
    _zivotinja = d.length > 1 && zivotinje.contains(d[1]) ? d[1] : zivotinje.first;
  }

  void _javi() => widget.promena('$_pridev $_zivotinja');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${emojiAvatara(widget.avatar ?? '')} $_pridev $_zivotinja'.trim(),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        // Jedno ispod drugog, cela širina: duži pridevi ("Snalažljivi") staju bez skraćivanja.
        DropdownButtonFormField<String>(
          key: ValueKey('nadimak-pridev-$_kljuc'),
          initialValue: _pridev,
          isExpanded: true,
          menuMaxHeight: 360,
          decoration: const InputDecoration(
            labelText: 'Kakav si',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          items: [for (final p in pridevi) DropdownMenuItem(value: p, child: Text(p))],
          onChanged: (v) {
            setState(() => _pridev = v!);
            _javi();
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('nadimak-zivotinja-$_kljuc'),
          initialValue: _zivotinja,
          isExpanded: true,
          menuMaxHeight: 360,
          decoration: const InputDecoration(
            labelText: 'Ko si',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          items: [for (final z in zivotinje) DropdownMenuItem(value: z, child: Text(z))],
          onChanged: (v) {
            setState(() => _zivotinja = v!);
            _javi();
          },
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: () {
            final r = Random();
            // Novi ključ ponovo gradi padajuće liste sa novim izborom.
            setState(() {
              _pridev = pridevi[r.nextInt(pridevi.length)];
              _zivotinja = zivotinje[r.nextInt(zivotinje.length)];
              _kljuc++;
            });
            _javi();
          },
          icon: const Icon(Icons.casino_outlined),
          label: const Text('Nasumično'),
        ),
      ],
    );
  }

}

/// Dijalog za biranje nadimka (Podešavanja, početni ekran, i jednom za igrače koji ga još nemaju).
/// Vraća true ako je nadimak sačuvan.
Future<bool> izaberiNadimak(BuildContext context, {bool prviPut = false}) async {
  var izbor = mojNadimak();
  final sacuvaj = await showDialog<bool>(
    context: context,
    barrierDismissible: !prviPut,
    builder: (c) => AlertDialog(
      title: Text(prviPut ? 'Izaberi svoj nadimak' : 'Nadimak za brzu igru'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(objasnjenjeNadimka),
            const SizedBox(height: 16),
            BiracNadimka(pocetni: izbor, avatar: Api.i.nalog?.avatar, promena: (n) => izbor = n),
            if (prviPut) ...[
              const SizedBox(height: 8),
              const Text('Možeš da ga promeniš kad god hoćeš u Podešavanjima.'),
            ],
          ],
        ),
        ),
      ),
      actions: [
        if (!prviPut) TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sačuvaj')),
      ],
    ),
  );
  if (sacuvaj != true) return false;
  try {
    await Api.i.postaviNadimak(izbor);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nadimak nije sačuvan. Proveri internet i probaj ponovo.')),
      );
    }
    return false;
  }
}

/// Prvi ulazak u brzu igru: objašnjenje, pristanak i izbor nadimka u jednom koraku.
/// Vraća true ako je igrač pristao (opcija "Igram i sa nepoznatima" se tada uključuje).
Future<bool> pristaniNaBrzu(BuildContext context, {String dugme = 'Igraj'}) async {
  if (Nepoznati.i.ukljuceno && Api.i.nalog?.nadimak != null) return true;
  var izbor = mojNadimak();
  if (Api.i.nalog?.nadimak == null) {
    final r = Random();
    izbor = '${pridevi[r.nextInt(pridevi.length)]} ${zivotinje[r.nextInt(zivotinje.length)]}';
  }
  final da = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Brza igra sa nepoznatima'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Spajamo te sa igračima koji upravo traže partiju (2 do 6 igrača, 10 pitanja). '
                'Dok si na početnom ekranu, javićemo ti i kad neko drugi traži partiju. '
                'Oni vide samo tvoj avatar i nadimak, nikad tvoje ime. Ako niko nije na mreži, '
                'igraš protiv snimka: ranije odigrane partije pravog igrača na istim pitanjima.',
              ),
              const SizedBox(height: 16),
              BiracNadimka(pocetni: izbor, avatar: Api.i.nalog?.avatar, promena: (n) => izbor = n),
              const SizedBox(height: 4),
              const Text('Prekidač „Dostupan za brzu igru“ je ispod dugmeta Brza igra, a nadimak menjaš u Podešavanjima.', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ne sada')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(dugme)),
      ],
    ),
  );
  if (da != true) return false;
  try {
    if (Api.i.nalog?.nadimak != izbor) await Api.i.postaviNadimak(izbor);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nadimak nije sačuvan. Proveri internet i probaj ponovo.')),
      );
    }
    return false;
  }
  await Nepoznati.i.postavi(true);
  return true;
}

/// Ishod traženja protivnika: kod sobe (sa ljudima ili protiv senke), ili predlog da igra sam.
class IshodBrze {
  const IshodBrze({this.kod, this.senka, this.sam = false});
  final String? kod;

  /// Igra protiv senke: {ime, avatar}.
  final Map<String, dynamic>? senka;

  /// Igrač je izabrao "Igraj sam".
  final bool sam;
}

/// Koliko dugo se traže protivnici pre nego što se ponudi senka ili igra sam.
const trajanjeTrazenja = Duration(seconds: 15);

/// Traži protivnike do [trajanjeTrazenja] (dijalog sa "Ne čekaj" i "Odustani"). Ako niko ne stigne,
/// nudi igru protiv senke ili igru sam. Vraća null kad igrač odustane.
Future<IshodBrze?> nadjiProtivnike(BuildContext context) async {
  var odustao = false;
  var nestrpljiv = false;
  String? kod;
  Object? greska;
  // Dijalog se zatvara isključivo preko sopstvene rute: ranije je `Navigator.of(context).pop()`
  // posle isteka vremena skidao početni ekran ako je dijalog već bio zatvoren (dugme Nazad na
  // Androidu), pa je ostajao crn ekran.
  BuildContext? dijalogKontekst;
  var otvoren = true;
  void zatvori() {
    final c = dijalogKontekst;
    if (otvoren && c != null && c.mounted) Navigator.of(c).pop();
    otvoren = false;
  }

  void odustani() {
    if (odustao || nestrpljiv) return;
    odustao = true;
    Api.i.odustaniBrza().ignore();
    zatvori();
  }

  final dijalog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) {
      dijalogKontekst = c;
      return PopScope(
        canPop: false,
        // Sistemsko "Nazad" znači isto što i "Odustani".
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) odustani();
        },
        child: TrazenjeDijalog(
          avatar: Api.i.nalog?.avatar ?? '🙂',
          nadimak: mojNadimak(),
          trajanje: trajanjeTrazenja,
          onOdustani: odustani,
          onNeCekaj: () {
            if (odustao || nestrpljiv) return;
            nestrpljiv = true;
            Api.i.odustaniBrza().ignore();
            zatvori();
          },
        ),
      );
    },
  ).whenComplete(() => otvoren = false);
  final kraj = DateTime.now().add(trajanjeTrazenja);
  // Prekid veze (mobilna mreža, promena Wi-Fi) ne prekida traženje: pokušava ponovo do isteka 15 s.
  // Ako nijedan pokušaj ne uspe, igrač dobija razumljivu poruku umesto tehničke greške.
  var uspeo = false;
  while (!odustao && !nestrpljiv && kod == null && DateTime.now().isBefore(kraj)) {
    try {
      final k = await Api.i.brza();
      if (odustao || nestrpljiv) break;
      kod = k;
      uspeo = true;
    } on GreskaServera catch (e) {
      greska = e;
      break;
    } catch (_) {
      if (!uspeo) greska = 'Nema veze sa serverom. Proveri internet i probaj ponovo.';
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
  if (uspeo && greska is String) greska = null;
  if (odustao) return null;
  zatvori();
  await dijalog;
  if (kod != null) return IshodBrze(kod: kod);
  // Bez protivnika: skloni se iz reda da te ne spoji kad već odeš.
  Api.i.odustaniBrza().ignore();
  if (greska != null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$greska')));
    return null;
  }
  if (!context.mounted) return null;
  // Niko nije na mreži (ili igrač ne želi da čeka): senka ili igra sam.
  final izbor = nestrpljiv
      ? 'senka'
      : await izborBezProtivnika(context);
  if (izbor == 'sam') return const IshodBrze(sam: true);
  if (izbor != 'senka') return null;
  try {
    final s = await Api.i.senka();
    if (s == null) return const IshodBrze(sam: true);
    return IshodBrze(kod: s.$1, senka: s.$2);
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    return null;
  }
}

/// Veliko dugme izbora u dijalogu brze igre: ikona, naslov i jedan red objašnjenja.
class IzborIgre extends StatelessWidget {
  const IzborIgre({
    super.key,
    required this.ikona,
    required this.naslov,
    required this.opis,
    required this.onTap,
    this.glavno = false,
  });
  final IconData ikona;
  final String naslov;
  final String opis;
  final VoidCallback onTap;
  final bool glavno;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return TemaDugme(
      glavno: glavno,
      okvir: glavno ? null : t.primarna,
      visina: 64,
      onTap: onTap,
      child: Row(
        children: [
          Icon(ikona, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(naslov, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text(opis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kad nema nikog na mreži: "senka", "sam" ili null (odustao).
Future<String?> izborBezProtivnika(BuildContext context) => showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Trenutno nema slobodnog protivnika'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Ne moraš da čekaš. Izaberi kako igraš:'),
            const SizedBox(height: 16),
            IzborIgre(
              key: const Key('brza-senka'),
              ikona: Icons.people_alt,
              naslov: 'Igraj protiv snimka',
              opis: 'Ista pitanja kao u partiji drugog igrača',
              glavno: true,
              onTap: () => Navigator.pop(c, 'senka'),
            ),
            const SizedBox(height: 10),
            IzborIgre(
              key: const Key('brza-sam'),
              ikona: Icons.person,
              naslov: 'Igraj sam',
              opis: '10 pitanja odmah, bez protivnika',
              onTap: () => Navigator.pop(c, 'sam'),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Nazad'))],
      ),
    );

/// Dijalog dok se traže protivnici: radar sa avatarom igrača u sredini, upitnici koji kruže
/// (protivnici koji tek treba da stignu), traka preostalog vremena i dva dugmeta.
class TrazenjeDijalog extends StatefulWidget {
  const TrazenjeDijalog({
    super.key,
    required this.avatar,
    required this.nadimak,
    required this.trajanje,
    required this.onOdustani,
    required this.onNeCekaj,
  });
  final String avatar;
  final String nadimak;
  final Duration trajanje;
  final VoidCallback onOdustani;
  final VoidCallback onNeCekaj;

  @override
  State<TrazenjeDijalog> createState() => _TrazenjeDijalogState();
}

class _TrazenjeDijalogState extends State<TrazenjeDijalog> with TickerProviderStateMixin {
  late final _radar = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();
  late final _vreme = AnimationController(vsync: this, duration: widget.trajanje)..forward();
  double _prosliKrug = 0;

  @override
  void initState() {
    super.initState();
    // Sonar „ping” na početku i svaki put kad linija radara završi krug.
    Zvuk.i.sonar();
    _radar.addListener(() {
      if (_radar.value < _prosliKrug) Zvuk.i.sonar();
      _prosliKrug = _radar.value;
    });
  }

  @override
  void dispose() {
    // Dijalog se zatvara kad je protivnik nađen, na Odustani ili "Ne čekaj": ping odmah staje.
    Zvuk.i.utisaj('sonar');
    _radar.dispose();
    _vreme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Dialog(
      backgroundColor: t.pozadinaBoja,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(max(t.zaobljenje, 20)),
        side: t.ivica != null && t.debljinaIvice > 0
            ? BorderSide(color: t.ivica!, width: t.debljinaIvice)
            : BorderSide.none,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedBuilder(
              animation: _radar,
              builder: (_, _) {
                // Tri tačke se pale redom; neupaljene su providne da naslov ne poskakuje.
                final n = 1 + (_radar.value * 3).floor() % 3;
                return Text.rich(
                  TextSpan(
                    text: 'Tražim protivnike',
                    children: [
                      TextSpan(text: '.' * n),
                      TextSpan(
                        text: '.' * (3 - n),
                        style: const TextStyle(color: Colors.transparent),
                      ),
                    ],
                  ),
                  key: const Key('brza-trazim'),
                  textAlign: TextAlign.center,
                  style: t.naslov(velicina: 22),
                );
              },
            ),
            const SizedBox(height: 4),
            Text(
              'Spajam te sa igračima koji upravo traže partiju',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 13, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .75)),
            ),
            const SizedBox(height: 12),
            Center(
              child: SizedBox(
                width: 210,
                height: 210,
                child: AnimatedBuilder(
                  animation: _radar,
                  builder: (_, _) => CustomPaint(
                    painter: _Radar(napredak: _radar.value, boja: t.primarna, linija: t.tekst, upitnik: t.istaknut),
                    child: Center(
                      child: _Avatar(avatar: widget.avatar, t: t),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: t.povrsina,
                  borderRadius: BorderRadius.circular(999),
                  border: t.ivica != null ? Border.all(color: t.ivica!, width: max(1, t.debljinaIvice)) : null,
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Igraš kao '),
                      TextSpan(
                        text: '${emojiAvatara(widget.avatar)} ${widget.nadimak}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  style: t.tekstStil(velicina: 14, boja: t.naPovrsini, tezina: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedBuilder(
              animation: _vreme,
              builder: (_, _) {
                final ostalo = (widget.trajanje.inSeconds * (1 - _vreme.value)).ceil();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TrakaTeme(deo: 1 - _vreme.value),
                    const SizedBox(height: 6),
                    Text(
                      ostalo > 0 ? 'Još najviše $ostalo s' : 'Još samo trenutak…',
                      textAlign: TextAlign.center,
                      style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            TemaDugme(
              key: const Key('brza-ne-cekaj'),
              glavno: true,
              poravnanje: MainAxisAlignment.center,
              onTap: widget.onNeCekaj,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bolt),
                  SizedBox(width: 8),
                  Flexible(child: Text('Ne čekaj, igraj odmah')),
                ],
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('brza-odustani'),
              onPressed: widget.onOdustani,
              style: TextButton.styleFrom(foregroundColor: t.tekst),
              child: Text('Odustani', style: t.tekstStil(velicina: 15, tezina: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.avatar, required this.t});
  final String avatar;
  final KvizTema t;

  @override
  Widget build(BuildContext context) => Container(
    width: 78,
    height: 78,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: t.povrsina,
      shape: BoxShape.circle,
      border: Border.all(color: t.primarna, width: 3),
      boxShadow: t.senkaPrimarna,
    ),
    child: AvatarSlika(avatar, velicina: 40),
  );
}

/// Talasi koji se šire od igrača, zrak koji kruži i upitnici (protivnici) koji se pale kad ih zrak pređe.
class _Radar extends CustomPainter {
  _Radar({required this.napredak, required this.boja, required this.linija, required this.upitnik});
  final double napredak;
  final Color boja;
  final Color linija;
  final Color upitnik;

  static const _mesta = [(.35, .62), (1.45, .82), (2.5, .58), (3.6, .86), (4.7, .66), (5.6, .8)];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    // Mreža radara.
    final mreza = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = linija.withValues(alpha: .12);
    for (final k in [.45, .72, .98]) {
      canvas.drawCircle(c, r * k, mreza);
    }

    // Talasi.
    for (var i = 0; i < 3; i++) {
      final f = (napredak + i / 3) % 1;
      canvas.drawCircle(
        c,
        r * (.38 + .6 * f),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = boja.withValues(alpha: .55 * (1 - f)),
      );
    }

    // Zrak.
    final ugao = napredak * 2 * pi;
    final zrak = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * pi,
        colors: [boja.withValues(alpha: 0), boja.withValues(alpha: .35)],
        stops: const [.8, 1],
        transform: GradientRotation(ugao - 2 * pi),
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r * .98, zrak);

    // Upitnici: najsvetliji odmah pošto ih zrak pređe, pa polako blede.
    for (final (u, d) in _mesta) {
      final iza = ((ugao - u) % (2 * pi)) / (2 * pi); // 0 = zrak upravo prešao
      final jacina = 1 - iza;
      final p = c + Offset(cos(u), sin(u)) * r * d;
      final pr = 10 + 3 * jacina;
      canvas.drawCircle(p, pr, Paint()..color = upitnik.withValues(alpha: .25 + .6 * jacina));
      final tp = TextPainter(
        text: TextSpan(
          text: '?',
          style: TextStyle(
            fontSize: 13 + 3 * jacina,
            fontWeight: FontWeight.w900,
            color: Colors.white.withValues(alpha: .5 + .5 * jacina),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_Radar s) => s.napredak != napredak || s.boja != boja;
}
