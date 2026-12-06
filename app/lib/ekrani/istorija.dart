import 'package:flutter/material.dart';

import '../analitika.dart';
import '../api.dart';
import '../reklame.dart';
import '../tema.dart';
import 'pregled.dart';
import '../avatari.dart';

/// Vrste partija: naziv, ikonica i boja ikonice u listi.
const _vrste = {
  'soba': ('Sa društvom', Icons.groups, Color(0xFF7FB2FF)),
  'brza': ('Brza igra', Icons.bolt, Color(0xFFFF9B52)),
  'izazov': ('Dnevni izazov', Icons.calendar_month, Color(0xFFFFC83D)),
  'sam': ('Sam', Icons.person, Color(0xFFD8DCEB)),
  'duel': ('Duel', Icons.sports_kabaddi, Color(0xFFC79BFF)),
};

(String, IconData, Color) _vrsta(String? v) => _vrste[v] ?? _vrste['soba']!;

const _meseci = [
  'januar',
  'februar',
  'mart',
  'april',
  'maj',
  'jun',
  'jul',
  'avgust',
  'septembar',
  'oktobar',
  'novembar',
  'decembar',
];

String _dvaMesta(int n) => n.toString().padLeft(2, '0');
String _sat(DateTime d) => '${_dvaMesta(d.hour)}:${_dvaMesta(d.minute)}';

/// "Danas", "Juče" ili "30. novembar" (sa godinom ako nije ova).
String _dan(DateTime d) {
  final sad = DateTime.now();
  final danas = DateTime(sad.year, sad.month, sad.day);
  final taj = DateTime(d.year, d.month, d.day);
  final razlika = danas.difference(taj).inDays;
  if (razlika == 0) return 'Danas';
  if (razlika == 1) return 'Juče';
  return '${d.day}. ${_meseci[d.month - 1]}${d.year != sad.year ? ' ${d.year}.' : ''}';
}

/// Istorija partija: sve moje partije, najnovije prvo, sa filterom po vrsti; dodir otvara detalje.
class IstorijaEkran extends StatefulWidget {
  const IstorijaEkran({super.key});

  @override
  State<IstorijaEkran> createState() => _IstorijaEkranState();
}

class _IstorijaEkranState extends State<IstorijaEkran> {
  String? _filter;
  final List<Map<String, dynamic>> _partije = [];
  Map<String, dynamic>? _zbir;
  bool _jos = false;
  bool _ucitava = true;
  String? _greska;
  int _zahtev = 0;

  @override
  void initState() {
    super.initState();
    Analitika.i.ekran('istorija');
    _ucitaj();
  }

  Future<void> _ucitaj({bool dalje = false}) async {
    final broj = ++_zahtev;
    setState(() {
      _ucitava = true;
      _greska = null;
      if (!dalje) {
        _partije.clear();
        _jos = false;
      }
    });
    try {
      final r = await Api.i.istorija(
        vrsta: _filter,
        pre: dalje && _partije.isNotEmpty ? _partije.last['kraj'] as int : null,
      );
      if (!mounted || broj != _zahtev) return;
      setState(() {
        _partije.addAll(((r['partije'] as List?) ?? const []).cast<Map<String, dynamic>>());
        _jos = r['jos'] == true;
        if (r['zbir'] is Map) _zbir = (r['zbir'] as Map).cast<String, dynamic>();
        _ucitava = false;
      });
    } on Exception catch (e) {
      if (!mounted || broj != _zahtev) return;
      setState(() {
        _greska = '$e';
        _ucitava = false;
      });
    }
  }

  void _izaberi(String? v) {
    if (_filter == v) return;
    _filter = v;
    _ucitaj();
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final redovi = <Widget>[];
    String? poslednjiDan;
    for (final p in _partije) {
      final d = DateTime.fromMillisecondsSinceEpoch(p['kraj'] as int);
      final dan = _dan(d);
      if (dan != poslednjiDan) {
        redovi.add(_NaslovDana(dan.toUpperCase()));
        poslednjiDan = dan;
      }
      redovi.add(_RedPartije(p: p));
    }
    return KvizEkran(
      tema: t,
      naslov: 'Istorija partija',
      dno: const BanerReklama(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  children: [
                    _Filter(tekst: 'Sve', izabran: _filter == null, onTap: () => _izaberi(null)),
                    for (final v in const ['soba', 'brza', 'izazov', 'sam', 'duel'])
                      _Filter(tekst: _vrsta(v).$1, izabran: _filter == v, onTap: () => _izaberi(v)),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _ucitaj(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      if (_filter == null && _zbir != null && (_zbir!['partija'] as int? ?? 0) > 0) _Zbir(z: _zbir!),
                      ...redovi,
                      if (_ucitava)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_greska != null)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              Text('Istorija nije učitana.', style: t.tekstStil(velicina: 15)),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: () => _ucitaj(dalje: _partije.isNotEmpty),
                                child: const Text('Pokušaj ponovo'),
                              ),
                            ],
                          ),
                        )
                      else if (_partije.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            _filter == null ? 'Još nisi odigrao nijednu partiju.' : 'Nema partija ove vrste.',
                            textAlign: TextAlign.center,
                            style: t.tekstStil(velicina: 15, boja: t.tekst.withValues(alpha: .75)),
                          ),
                        )
                      else if (_jos)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Center(
                            child: TextButton(
                              key: const Key('istorija-jos'),
                              onPressed: () => _ucitaj(dalje: true),
                              child: const Text('Starije partije'),
                            ),
                          ),
                        ),
                    ],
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

class _Filter extends StatelessWidget {
  const _Filter({required this.tekst, required this.izabran, required this.onTap});
  final String tekst;
  final bool izabran;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: izabran ? t.primarna : Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: izabran ? t.primarna : t.tekst.withValues(alpha: .25))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(
              tekst,
              style: t.naslov(velicina: 13.5, tezina: FontWeight.w700, boja: izabran ? t.naPrimarnoj : t.tekst),
            ),
          ),
        ),
      ),
    );
  }
}

class _Zbir extends StatelessWidget {
  const _Zbir({required this.z});
  final Map<String, dynamic> z;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final pitanja = z['pitanja'] as int? ?? 0;
    final procenat = pitanja > 0 ? ((z['tacnih'] as int? ?? 0) * 100 / pitanja).round() : 0;
    Widget stavka(String broj, String opis, [Color? boja]) => Expanded(
      child: Column(
        children: [
          Text(
            broj,
            style: t.naslov(velicina: 20, tezina: FontWeight.w800, boja: boja),
          ),
          Text(
            opis,
            style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(color: t.povrsina2, borderRadius: BorderRadius.circular(t.zaobljenje + 2)),
      child: Row(
        children: [
          stavka('${z['partija']}', 'partija'),
          stavka('${z['pobeda']}', 'pobeda', t.istaknut),
          stavka('$procenat%', 'tačnih'),
        ],
      ),
    );
  }
}

class _NaslovDana extends StatelessWidget {
  const _NaslovDana(this.tekst);
  final String tekst;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Text(
        tekst,
        style: t
            .naslov(velicina: 12, tezina: FontWeight.w800, boja: t.tekst.withValues(alpha: .6))
            .copyWith(letterSpacing: 2),
      ),
    );
  }
}

/// Značka mesta: zlato, srebro, bronza ili siva; u duelu "Pobeda"/"Poraz"/"Nerešeno".
class _Mesto extends StatelessWidget {
  const _Mesto({required this.p});
  final Map<String, dynamic> p;

  static const _medalje = [Color(0xFFF5C542), Color(0xFFC9D3DD), Color(0xFFD9955B)];
  static const _naMedalji = [Color(0xFF3A2A00), Color(0xFF1F2A36), Color(0xFF3A1F00)];

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final mesto = p['mesto'] as int?;
    final protivnici = ((p['protivnici'] as List?) ?? const []).cast<Map>();
    final dvoboj = protivnici.length == 1 && p['vrsta'] != 'izazov';
    String tekst;
    int boja;
    if (mesto == null) {
      tekst = '—';
      boja = -1;
    } else if (dvoboj) {
      final drugi = protivnici.first['poeni'] as int? ?? 0;
      final moji = p['poeni'] as int? ?? 0;
      tekst = moji > drugi
          ? 'Pobeda'
          : moji < drugi
          ? 'Poraz'
          : 'Nerešeno';
      boja = moji > drugi ? 0 : -1;
    } else {
      tekst = '$mesto.';
      boja = mesto <= 3 ? mesto - 1 : -1;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: boja >= 0 ? _medalje[boja] : t.tekst.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        tekst,
        style: t.naslov(velicina: 13, tezina: FontWeight.w800, boja: boja >= 0 ? _naMedalji[boja] : t.tekst),
      ),
    );
  }
}

class _RedPartije extends StatelessWidget {
  const _RedPartije({required this.p});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final (naziv, ikona, boja) = _vrsta(p['vrsta'] as String?);
    final kraj = DateTime.fromMillisecondsSinceEpoch(p['kraj'] as int);
    final protivnici = ((p['protivnici'] as List?) ?? const []).cast<Map>();
    final slabo = t.tekst.withValues(alpha: .7);
    final Widget opis;
    if (p['vrsta'] == 'izazov') {
      final svih = p['svih'] as int?;
      opis = Text(
        svih != null ? 'Igralo $svih igrača' : 'Ista pitanja za sve',
        style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: slabo),
      );
    } else if (protivnici.isEmpty) {
      opis = Text(
        p['vrsta'] == 'brza' ? 'Protiv snimka igrača' : '${p['pitanja']} pitanja',
        style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: slabo),
      );
    } else {
      final imena = protivnici.length <= 3
          ? protivnici.map((x) => x['ime']).join(', ')
          : '${protivnici.take(2).map((x) => x['ime']).join(', ')} +${protivnici.length - 2}';
      opis = Row(
        children: [
          for (final x in protivnici.take(4))
            AvatarSlika(x['avatar'] as String? ?? '🙂', velicina: 15),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              protivnici.length == 1 && p['vrsta'] == 'duel'
                  ? '$imena · ${p['poeni']} : ${protivnici.first['poeni']}'
                  : imena,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: slabo),
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: t.povrsina2,
        borderRadius: BorderRadius.circular(t.zaobljenje + 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(t.zaobljenje + 2),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => PartijaEkran(id: p['id'] as String))),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: boja.withValues(alpha: .2), borderRadius: BorderRadius.circular(12)),
                  child: Icon(ikona, color: boja, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$naziv · ${_sat(kraj)}', style: t.naslov(velicina: 15, tezina: FontWeight.w800)),
                      const SizedBox(height: 3),
                      opis,
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _Mesto(p: p),
                    const SizedBox(height: 4),
                    Text(
                      '${p['poeni']} p · ${p['tacnih']}/${p['pitanja']}',
                      style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w600, boja: slabo),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Detalji partije: poredak svih igrača i sva pitanja (tačan odgovor, tvoj izbor, ko je šta izabrao).
class PartijaEkran extends StatefulWidget {
  const PartijaEkran({super.key, required this.id});
  final String id;

  @override
  State<PartijaEkran> createState() => _PartijaEkranState();
}

class _PartijaEkranState extends State<PartijaEkran> {
  Map<String, dynamic>? _p;
  String? _greska;

  @override
  void initState() {
    super.initState();
    _ucitaj();
  }

  Future<void> _ucitaj() async {
    setState(() => _greska = null);
    try {
      final p = await Api.i.partija(widget.id);
      if (mounted) setState(() => _p = p);
    } on Exception catch (e) {
      if (mounted) setState(() => _greska = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final p = _p;
    final Widget telo;
    if (p == null) {
      telo = Center(
        child: _greska == null
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_greska!, textAlign: TextAlign.center, style: t.tekstStil(velicina: 15)),
                  TextButton(onPressed: _ucitaj, child: const Text('Pokušaj ponovo')),
                ],
              ),
      );
    } else {
      final ja = Api.i.nalog?.id;
      final igraci = ((p['igraci'] as List?) ?? const []).cast<Map<String, dynamic>>();
      final pitanja = (p['pitanja'] as List?)?.cast<Map<String, dynamic>>();
      final avatari = {for (final i in igraci) i['id'] as String: i['avatar'] as String? ?? '🙂'};
      final (naziv, _, boja) = _vrsta(p['vrsta'] as String?);
      final kraj = DateTime.fromMillisecondsSinceEpoch(p['kraj'] as int);
      final vreme = p['vreme'] as int?;
      final podnaslov = [
        '${_dan(kraj)} u ${_sat(kraj)}',
        '${p['brojPitanja']} pitanja',
        if (vreme != null) '$vreme s po pitanju',
      ].join(' · ');
      final mojih = pitanja?.where((q) => (q['odgovori'] as Map).containsKey(ja)).toList() ?? const [];
      final tacnih = mojih.where((q) => (q['odgovori'] as Map)[ja] == q['tacan']).length;
      final netacnih = mojih.where((q) {
        final m = (q['odgovori'] as Map)[ja];
        return m != null && m != q['tacan'];
      }).length;
      final mesta = <int>[];
      for (var k = 0; k < igraci.length; k++) {
        mesta.add(k > 0 && igraci[k]['poeni'] == igraci[k - 1]['poeni'] ? mesta[k - 1] : k + 1);
      }
      telo = ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            [naziv.toUpperCase(), if (p['soba'] != null) 'SOBA ${p['soba']}'].join(' · '),
            textAlign: TextAlign.center,
            style: t.naslov(velicina: 13, tezina: FontWeight.w800, boja: boja).copyWith(letterSpacing: 1.5),
          ),
          const SizedBox(height: 4),
          Text(
            podnaslov,
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 13, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
          ),
          if (p['vrsta'] == 'izazov' && p['mesto'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '${p['mesto']}. mesto od ${p['svih']} igrača',
                textAlign: TextAlign.center,
                style: t.naslov(velicina: 18, tezina: FontWeight.w800, boja: t.istaknut),
              ),
            ),
          const SizedBox(height: 12),
          for (var k = 0; k < igraci.length; k++)
            RedPoretka(
              mesto: mesta[k],
              avatar: igraci[k]['avatar'] as String? ?? '🙂',
              ime: igraci[k]['ime'] as String,
              poeni: igraci[k]['poeni'] as int,
              ja: igraci[k]['ja'] == true,
              ispod: '🎯 ${igraci[k]['tacnih']}/${p['brojPitanja']} tačnih',
            ),
          if (pitanja == null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Pitanja se čuvaju od ove verzije Kviza. Za stariju partiju vidi se samo rezultat.',
                textAlign: TextAlign.center,
                style: t.tekstStil(velicina: 14, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'PITANJA',
                      style: t
                          .naslov(velicina: 12, tezina: FontWeight.w800, boja: t.tekst.withValues(alpha: .6))
                          .copyWith(letterSpacing: 2),
                    ),
                  ),
                  if (mojih.isNotEmpty)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$tacnih tačno',
                            style: TextStyle(color: t.tacno),
                          ),
                          if (netacnih > 0)
                            TextSpan(
                              text: ' · $netacnih netačno',
                              style: TextStyle(color: t.netacno),
                            ),
                        ],
                      ),
                      style: t.tekstStil(velicina: 13, tezina: FontWeight.w700),
                    ),
                ],
              ),
            ),
            for (var k = 0; k < pitanja.length; k++)
              PitanjeKartica(n: k + 1, p: pitanja[k], ja: ja, avatari: igraci.length > 1 ? avatari : null),
          ],
        ],
      );
    }
    return KvizEkran(
      tema: t,
      naslov: 'Partija',
      dno: const BanerReklama(),
      body: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: telo),
      ),
    );
  }
}
