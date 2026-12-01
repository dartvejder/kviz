import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'nepoznati.dart';
import 'prisustvo.dart';
import 'tema.dart';

/// Ispod dugmeta "Brza igra": prekidač "Dostupan za brzu igru" i koliko je ljudi sada u Kvizu.
class TrakaDostupnosti extends StatefulWidget {
  const TrakaDostupnosti({super.key, required this.onKoJeTu, required this.onPromena});

  /// Dodir na "N u Kvizu".
  final VoidCallback onKoJeTu;

  /// Prekidač je promenjen (početni ekran javlja serveru).
  final ValueChanged<bool> onPromena;

  @override
  State<TrakaDostupnosti> createState() => _TrakaDostupnostiState();
}

class _TrakaDostupnostiState extends State<TrakaDostupnosti> {
  Future<void> _promeni(bool da) async {
    if (da && !(Nepoznati.i.ukljuceno && Api.i.nalog?.nadimak != null)) {
      // Prvi put: isto objašnjenje i nadimak kao pre prve brze igre.
      if (!await pristaniNaBrzu(context, dugme: 'Uključi')) return;
    } else {
      await Nepoznati.i.postavi(da);
    }
    if (!mounted) return;
    setState(() {});
    widget.onPromena(da);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final da = Nepoznati.i.ukljuceno;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const Key('dostupan'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => _promeni(!da),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Transform.scale(
                      scale: .75,
                      child: Switch(
                        value: da,
                        onChanged: _promeni,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Dostupan za brzu igru', style: t.tekstStil(velicina: 13, tezina: FontWeight.w800)),
                          Text(
                            da ? 'javimo ti kad neko traži partiju' : 'nepoznati te ne vide niti zovu',
                            style: t.tekstStil(
                              velicina: 11,
                              tezina: FontWeight.w600,
                              boja: t.tekst.withValues(alpha: .7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ValueListenableBuilder<int?>(
            valueListenable: Prisustvo.i.broj,
            builder: (context, n, _) => n == null
                ? const SizedBox.shrink()
                : Material(
                    color: t.povrsina,
                    shape: StadiumBorder(side: BorderSide(color: t.ivica ?? t.tekst.withValues(alpha: .2))),
                    child: InkWell(
                      key: const Key('u-kvizu'),
                      customBorder: const StadiumBorder(),
                      onTap: widget.onKoJeTu,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: n > 0 ? t.tacno : t.naPovrsini.withValues(alpha: .4),
                                shape: BoxShape.circle,
                                boxShadow: n > 0 ? [BoxShadow(color: t.tacno, blurRadius: 6)] : null,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              '$n u Kvizu',
                              style: t.tekstStil(velicina: 13, boja: t.naPovrsini, tezina: FontWeight.w800),
                            ),
                            Icon(Icons.chevron_right, size: 18, color: t.naPovrsini),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// "Sada u Kvizu": prijatelji sa imenom (Pozovi), ostali samo nadimak, i to samo ako su dostupni.
Future<void> prikaziKoJeTu(
  BuildContext context, {
  required void Function(Map<String, dynamic> prijatelj) onPozovi,
  required VoidCallback onBrza,
  Future<Map<String, dynamic>> Function()? ucitaj,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (c) => _KoJeTu(ucitaj: ucitaj ?? Api.i.prisutni, onPozovi: onPozovi, onBrza: onBrza),
);

class _KoJeTu extends StatefulWidget {
  const _KoJeTu({required this.ucitaj, required this.onPozovi, required this.onBrza});
  final Future<Map<String, dynamic>> Function() ucitaj;
  final void Function(Map<String, dynamic>) onPozovi;
  final VoidCallback onBrza;

  @override
  State<_KoJeTu> createState() => _KoJeTuState();
}

class _KoJeTuState extends State<_KoJeTu> {
  late final Future<Map<String, dynamic>> _podaci = widget.ucitaj();

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    Widget naslov(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Text(
        s.toUpperCase(),
        style: t
            .tekstStil(velicina: 12, tezina: FontWeight.w800, boja: t.tekst.withValues(alpha: .65))
            .copyWith(letterSpacing: 1.2),
      ),
    );
    Widget red(String avatar, String ime, Widget desno, {String? opis}) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(color: t.povrsina, borderRadius: BorderRadius.circular(t.zaobljenje)),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Text(avatar, style: const TextStyle(fontSize: 28)),
              Positioned(
                right: -2,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: t.tacno,
                    shape: BoxShape.circle,
                    border: Border.all(color: t.povrsina, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ime,
                  style: t.tekstStil(velicina: 15, boja: t.naPovrsini, tezina: FontWeight.w800),
                ),
                if (opis != null)
                  Text(
                    opis,
                    style: t.tekstStil(velicina: 12, boja: t.naPovrsini.withValues(alpha: .7), tezina: FontWeight.w600),
                  ),
              ],
            ),
          ),
          desno,
        ],
      ),
    );
    final sitno = t.tekstStil(velicina: 12, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .7));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: FutureBuilder<Map<String, dynamic>>(
          future: _podaci,
          builder: (context, snap) {
            final d = snap.data;
            final prijatelji = ((d?['prijatelji'] as List?) ?? const []).cast<Map<String, dynamic>>();
            final ostali = ((d?['ostali'] as List?) ?? const []).cast<Map<String, dynamic>>();
            final skriveni = (d?['skriveni'] as num?)?.toInt() ?? 0;
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                Text('Sada u Kvizu', style: t.naslov(velicina: 20)),
                Text('Ljudi koji su upravo na početnom ekranu.', style: sitno),
                if (snap.connectionState != ConnectionState.done)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (snap.hasError)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text('Spisak nije učitan. Proveri internet.', style: t.tekstStil(velicina: 14)),
                  )
                else ...[
                  if (prijatelji.isNotEmpty) naslov('Prijatelji'),
                  for (final p in prijatelji)
                    red(
                      p['avatar'] as String,
                      p['ime'] as String,
                      FilledButton(
                        key: Key('pozovi-${p['id']}'),
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onPozovi(p);
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        child: const Text('Pozovi'),
                      ),
                    ),
                  if (ostali.isNotEmpty) naslov('Dostupni za brzu igru'),
                  for (final o in ostali) red(o['avatar'] as String, o['nadimak'] as String, const SizedBox.shrink()),
                  if (prijatelji.isEmpty && ostali.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Trenutno nema nikog ko je dostupan. Pritisni Brza igra: svi koji uđu u Kviz '
                        'u narednih 15 sekundi i dostupni su, dobiće poziv da igraju sa tobom.',
                        style: t.tekstStil(velicina: 14, tezina: FontWeight.w500),
                      ),
                    ),
                  if (skriveni > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                      child: Text(
                        skriveni == 1
                            ? 'Još 1 igrač je tu, ali nije dostupan za brzu igru.'
                            : 'Još $skriveni igrača je tu, ali nisu dostupni za brzu igru.',
                        style: sitno,
                      ),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const Key('brza-sa-njima'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onBrza();
                    },
                    icon: const Icon(Icons.bolt),
                    label: Text(ostali.isEmpty ? 'Brza igra' : 'Brza igra sa njima'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Na početnom ekranu: neko traži partiju. Vraća true kad igrač pritisne "Igraj".
/// Zatvara se sam kad istekne vreme ili kad onaj koji traži nađe partiju (nestane iz [Prisustvo.traze]).
Future<bool> nekoTrazi(BuildContext context, Trazenje z) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => _NekoTrazi(z: z),
  );
  return r == true;
}

class _NekoTrazi extends StatefulWidget {
  const _NekoTrazi({required this.z});
  final Trazenje z;
  @override
  State<_NekoTrazi> createState() => _NekoTraziState();
}

class _NekoTraziState extends State<_NekoTrazi> {
  late final Duration _ukupno = widget.z.preostalo;
  Timer? _tik;

  @override
  void initState() {
    super.initState();
    _tik = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      if (widget.z.preostalo <= Duration.zero) return _zatvori();
      setState(() {});
    });
    Prisustvo.i.traze.addListener(_promena);
  }

  void _promena() {
    if (!Prisustvo.i.traze.value.any((x) => x.k == widget.z.k)) _zatvori();
  }

  bool _zatvoren = false;
  void _zatvori([bool igraj = false]) {
    if (_zatvoren || !mounted) return;
    _zatvoren = true;
    Navigator.pop(context, igraj);
  }

  @override
  void dispose() {
    _tik?.cancel();
    Prisustvo.i.traze.removeListener(_promena);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final z = widget.z;
    final ostalo = z.preostalo;
    final deo = _ukupno.inMilliseconds <= 0 ? 0.0 : ostalo.inMilliseconds / _ukupno.inMilliseconds;
    final sekundi = (ostalo.inMilliseconds / 1000).ceil().clamp(0, 99);
    return Dialog(
      backgroundColor: t.pozadinaBoja,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: t.primarna, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.povrsina,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.primarna, width: 3),
                  boxShadow: t.senkaPrimarna,
                ),
                child: Text(z.avatar, style: const TextStyle(fontSize: 40)),
              ),
            ),
            const SizedBox(height: 12),
            Text('${z.nadimak} traži partiju', textAlign: TextAlign.center, style: t.naslov(velicina: 21)),
            const SizedBox(height: 4),
            Text(
              'Brza igra, 10 pitanja. Igraš kao ${Api.i.nalog?.avatar ?? ''} ${mojNadimak()}.',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 13, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .8)),
            ),
            const SizedBox(height: 14),
            TrakaTeme(deo: deo),
            const SizedBox(height: 4),
            Text(
              'Još $sekundi s',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 12, tezina: FontWeight.w600, boja: t.tekst.withValues(alpha: .7)),
            ),
            const SizedBox(height: 14),
            TemaDugme(
              key: const Key('trazi-igraj'),
              glavno: true,
              poravnanje: MainAxisAlignment.center,
              onTap: () => _zatvori(true),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.bolt), SizedBox(width: 8), Text('Igraj')],
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              key: const Key('trazi-ne-sada'),
              onPressed: () => _zatvori(),
              style: TextButton.styleFrom(foregroundColor: t.tekst),
              child: const Text('Ne sada'),
            ),
            Text(
              'Stiže samo dok si na početnom ekranu. Isključuje se prekidačem „Dostupan za brzu igru“.',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 11, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .6)),
            ),
          ],
        ),
      ),
    );
  }
}
