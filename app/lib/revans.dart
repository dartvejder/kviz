import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'tema.dart';
import 'avatari.dart';

/// Glas igrača za revanš na kraju partije: true = igra, false = ne ovaj put, null = još odlučuje.
bool? mojGlas(Map<String, dynamic> s, String? ja) => (s['glasovi'] as Map?)?[ja] as bool?;

/// Server zna za glasanje (novi server šalje "glasovi"); sam, izazov i senka ga nemaju.
bool imaGlasanje(Map<String, dynamic> s) {
  if (s['glasovi'] is! Map || s['izazov'] != null || s['senka'] != null) return false;
  final ljudi = (s['igraci'] as List).where((i) => (i as Map)['senka'] != true).length;
  return ljudi > 1;
}

/// Na kraju partije: u novu sobu za revanš prelazi svako ko nije rekao "Ne ovaj put".
bool prelaziURevans(Map<String, dynamic> s, String? ja) =>
    s['faza'] == 'kraj' && s['sledeca'] is String && mojGlas(s, ja) != false;

/// Stanje jednog igrača u glasanju.
enum GlasIgraca { igra, ne, odlucuje, izasao }

GlasIgraca glasIgraca(Map<String, dynamic> s, Map<String, dynamic> igrac) {
  if (igrac['povezan'] == false) return GlasIgraca.izasao;
  return switch ((s['glasovi'] as Map?)?[igrac['id']]) {
    true => GlasIgraca.igra,
    false => GlasIgraca.ne,
    _ => GlasIgraca.odlucuje,
  };
}

/// Povezani igrači koji su za revanš.
int brojZa(Map<String, dynamic> s) => (s['igraci'] as List)
    .cast<Map<String, dynamic>>()
    .where((i) => i['senka'] != true && glasIgraca(s, i) == GlasIgraca.igra)
    .length;

/// Kartica "Revanš?" na kraju partije: svako bira "Igram" ili "Ne ovaj put", svi vide uživo.
/// Kad su svi preostali za, server posle 3 s pravi novu sobu; moderator (u brzoj igri svako ko je
/// za) može da krene i ranije, sa onima koji su za.
class RevansGlasanje extends StatefulWidget {
  const RevansGlasanje({super.key, required this.s, required this.soba, required this.moderator});
  final Map<String, dynamic> s;
  final Soba soba;
  final bool moderator;

  @override
  State<RevansGlasanje> createState() => _RevansGlasanjeState();
}

class _RevansGlasanjeState extends State<RevansGlasanje> {
  Timer? _tik;

  @override
  void initState() {
    super.initState();
    _tik = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if ((widget.s['revansU'] as int? ?? 0) > 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _tik?.cancel();
    super.dispose();
  }

  void _glasaj(bool da) => widget.soba.posalji({'t': 'glas', 'da': da});

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final s = widget.s;
    final ja = Api.i.nalog?.id;
    final moj = mojGlas(s, ja);
    final ljudi = (s['igraci'] as List).cast<Map<String, dynamic>>().where((i) => i['senka'] != true).toList();
    final za = brojZa(s);
    final revansU = s['revansU'] as int? ?? 0;
    final sad = DateTime.now().millisecondsSinceEpoch + widget.soba.pomakSata;
    final ostalo = revansU > 0 ? ((revansU - sad) / 1000).ceil().clamp(0, 9) : -1;
    final otisli = s['sledeca'] is String;
    final brza = s['nasumicna'] == true;
    // Ko sme da krene odmah: moderator; u brzoj igri svako ko je za, kad su bar dvojica.
    final moguDaKrenem = !otisli && ostalo < 0 && (brza ? moj == true && za >= 2 : widget.moderator);
    final kreniSa = za + (moj == true ? 0 : 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('revans-glasanje'),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(t.zaobljenje + 2),
            border: Border.all(color: t.istaknut, width: 2),
            color: t.povrsina2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    ostalo >= 0 ? 'Svi su za! 🎉' : (otisli ? 'Revanš je počeo' : 'Revanš?'),
                    style: t.naslov(velicina: 18, tezina: FontWeight.w900),
                  ),
                  const SizedBox(width: 8),
                  if (ostalo < 0 && !otisli && za > 0)
                    Text(
                      '$za od ${ljudi.length} za',
                      style: t.tekstStil(velicina: 14, boja: t.tekst.withValues(alpha: .8)),
                    ),
                ],
              ),
              if (ostalo < 0 && !otisli)
                Text(
                  'Svi vide ko je za. Ko izađe, računa se kao „ne“.',
                  style: t.tekstStil(velicina: 12.5, boja: t.tekst.withValues(alpha: .8)),
                ),
              const SizedBox(height: 6),
              for (final i in ljudi) _red(t, i, i['id'] == ja, i['id'] == s['moderatorId'] && !brza),
              if (ostalo >= 0) ...[
                Text(
                  '$ostalo',
                  key: const Key('revans-odbrojavanje'),
                  textAlign: TextAlign.center,
                  style: t.naslov(velicina: 40, boja: t.istaknut, tezina: FontWeight.w900),
                ),
                Text(
                  'Prelazite u novu sobu, svi već spremni.',
                  textAlign: TextAlign.center,
                  style: t.tekstStil(velicina: 13),
                ),
              ],
              if (otisli && moj == false)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Ostali su prešli u novu sobu. Možeš da im se pridružiš dok čekaju.',
                    textAlign: TextAlign.center,
                    style: t.tekstStil(velicina: 13),
                  ),
                ),
              const SizedBox(height: 10),
              if (moj == null)
                Row(
                  children: [
                    Expanded(
                      child: TemaDugme(
                        key: const Key('revans-da'),
                        glavno: true,
                        poravnanje: MainAxisAlignment.center,
                        onTap: () => _glasaj(true),
                        child: const Text('✅ Igram revanš', textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TemaDugme(
                        key: const Key('revans-ne'),
                        poravnanje: MainAxisAlignment.center,
                        onTap: () => _glasaj(false),
                        child: const Text('Ne ovaj put', textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                )
              else if (moj == true && !otisli)
                TemaDugme(
                  key: const Key('revans-ipak-ne'),
                  poravnanje: MainAxisAlignment.center,
                  onTap: () => _glasaj(false),
                  child: const Text('Ipak ne'),
                )
              else if (moj == false)
                TemaDugme(
                  key: const Key('revans-ipak-da'),
                  glavno: otisli,
                  poravnanje: MainAxisAlignment.center,
                  onTap: () => _glasaj(true),
                  child: Text(otisli ? 'Ipak igram' : 'Ipak igram revanš'),
                ),
            ],
          ),
        ),
        if (moguDaKrenem) ...[
          const SizedBox(height: 10),
          TemaDugme(
            key: const Key('revans-kreni'),
            glavno: true,
            poravnanje: MainAxisAlignment.center,
            onTap: () => widget.soba.posalji({'t': 'ponovo'}),
            child: Text(kreniSa <= 1 ? 'Revanš (nova soba)' : 'Kreni sa $kreniSa igrača'),
          ),
          const SizedBox(height: 4),
          Text(
            brza
                ? 'Ne morate da čekate ostale: revanš ide sa onima koji su za.'
                : 'Ne moraš da čekaš: revanš ide sa onima koji su za, ostali mogu da uđu dok ste u čekaonici.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12.5, boja: t.tekst.withValues(alpha: .85)),
          ),
        ] else if (!otisli && ostalo < 0) ...[
          const SizedBox(height: 6),
          Text(
            'Kad svi preostali kažu „Igram“, revanš kreće sam.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12.5, boja: t.tekst.withValues(alpha: .85)),
          ),
        ],
      ],
    );
  }

  Widget _red(KvizTema t, Map<String, dynamic> i, bool ja, bool moderator) {
    final g = glasIgraca(widget.s, i);
    final (tekst, boja) = switch (g) {
      GlasIgraca.igra => ('✅ Igram', t.tacno),
      GlasIgraca.ne => ('❌ Ne ovaj put', t.netacno),
      GlasIgraca.odlucuje => ('⏳ Odlučuje…', t.tekst.withValues(alpha: .15)),
      GlasIgraca.izasao => ('🚪 Izašao', t.tekst.withValues(alpha: .08)),
    };
    return Opacity(
      opacity: g == GlasIgraca.izasao ? .6 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 30, child: AvatarSlika(i['avatar'] as String? ?? '🙂', velicina: 22)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${i['ime']}${ja ? ' (ti)' : ''}${moderator ? ' · moderator' : ''}',
                overflow: TextOverflow.ellipsis,
                style: t.tekstStil(velicina: 15, tezina: FontWeight.w700),
              ),
            ),
            Container(
              key: Key('glas-${i['id']}'),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: boja, borderRadius: BorderRadius.circular(20)),
              child: Text(
                tekst,
                style: t.tekstStil(
                  velicina: 13,
                  tezina: FontWeight.w800,
                  boja: g == GlasIgraca.igra || g == GlasIgraca.ne ? Colors.white : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
