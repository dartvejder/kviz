import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../analitika.dart';
import '../api.dart';
import '../nepoznati.dart';
import '../obavestenja.dart';
import 'prijatelji.dart';
import 'prijave.dart';
import 'profil.dart';
import 'sacuvaj.dart';
import 'uvod.dart';
import '../prijava.dart';
import '../push.dart';
import '../tema.dart';
import '../zvuk.dart';
import '../avatari.dart';

/// Podešavanja: izbor teme. Spisak tema dolazi sa servera.
class PodesavanjaEkran extends StatefulWidget {
  const PodesavanjaEkran({super.key});
  @override
  State<PodesavanjaEkran> createState() => _PodesavanjaEkranState();
}

class _PodesavanjaEkranState extends State<PodesavanjaEkran> {
  List<OpisTeme> _teme = Teme.i.spisak;
  bool _ucitava = true;
  String? _preuzima;

  @override
  void initState() {
    super.initState();
    Analitika.i.ekran('podesavanja');
    Teme.i.osvezi().then((s) {
      if (mounted) {
        setState(() {
          _teme = s;
          _ucitava = false;
        });
      }
    });
  }

  /// Menja postojeće vreme podsetnika ili dodaje novo ([staro] == null).
  Future<void> _promeniVreme(String? staro) async {
    final hm = (staro ?? '19:00').split(':');
    final izbor = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(hm[0]), minute: int.parse(hm[1])),
      helpText: 'Vreme podsetnika',
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: w!),
    );
    if (izbor == null) return;
    final novo = '${izbor.hour.toString().padLeft(2, '0')}:${izbor.minute.toString().padLeft(2, '0')}';
    final lista = [...Obavestenja.i.vremena];
    if (staro != null) lista.remove(staro);
    await Obavestenja.i.postaviVremena([...lista, novo]);
    if (mounted) setState(() {});
  }

  Future<void> _izaberi(OpisTeme o) async {
    if (_preuzima != null) return;
    setState(() => _preuzima = o.id);
    try {
      await Teme.i.izaberi(o.id);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Tema nije preuzeta. Proveri internet i pokušaj ponovo.')));
      }
    } finally {
      if (mounted) setState(() => _preuzima = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: t,
      naslov: 'Podešavanja',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Naslov('NALOG'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AvatarSlika(Api.i.nalog?.avatar ?? '', velicina: 26),
            title: Text(Api.i.nalog?.ime ?? ''),
            subtitle: Text(
              (Api.i.nalog?.prijave ?? const []).isEmpty
                  ? 'Napredak je samo na ovom telefonu'
                  : 'Sačuvan preko ${(Api.i.nalog!.prijave).map((p) => p == 'google' ? 'Google' : 'Apple').join(' i ')} naloga',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilEkran()));
              if (mounted) setState(() {});
            },
          ),
          FutureBuilder(
            future: Prijava.dostupna(),
            builder: (context, snap) => snap.data == true && (Api.i.nalog?.prijave ?? const []).isEmpty
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SacuvajEkran()));
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.cloud_upload),
                      label: const Text('Sačuvaj napredak'),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.help_outline),
            title: const Text('Kako se igra'),
            subtitle: const Text('Pravila, bodovi i pozivanje prijatelja'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UvodEkran())),
          ),
          const SizedBox(height: 12),
          _Naslov('ZVUK'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Zvuci u igri'),
            value: Zvuk.i.zvuk,
            onChanged: (v) async {
              await Zvuk.i.postavi(zvuk: v);
              setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Otkucavanje sata'),
            subtitle: const Text('Tik-tak dok teče vreme, sve brže i više pred kraj'),
            value: Zvuk.i.sat,
            onChanged: Zvuk.i.zvuk
                ? (v) async {
                    await Zvuk.i.postavi(sat: v);
                    setState(() {});
                  }
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Vibracija'),
            value: Zvuk.i.vibracija,
            onChanged: (v) async {
              await Zvuk.i.postavi(vibracija: v);
              setState(() {});
            },
          ),
          const SizedBox(height: 12),
          _Naslov('PODSETNIK ZA DNEVNI IZAZOV'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Podseti me'),
            subtitle: const Text(
              'Ne javlja se kad je izazov taj dan već odigran. Jutro posle izazova stiže tvoj rezultat.',
            ),
            value: Obavestenja.i.ukljuceno,
            onChanged: (v) async {
              final poruke = ScaffoldMessenger.of(context);
              final ok = await Obavestenja.i.postavi(v);
              await Push.i.uskladi();
              if (!ok) {
                poruke.showSnackBar(
                  const SnackBar(content: Text('Obaveštenja nisu dozvoljena. Uključi ih u podešavanjima telefona.')),
                );
              }
              setState(() {});
            },
          ),
          if (Obavestenja.i.ukljuceno)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final v in Obavestenja.i.vremena)
                  InputChip(
                    label: Text(v, style: t.tekstStil(velicina: 15)),
                    onPressed: () => _promeniVreme(v),
                    onDeleted: Obavestenja.i.vremena.length > 1
                        ? () async {
                            await Obavestenja.i.postaviVremena([...Obavestenja.i.vremena]..remove(v));
                            setState(() {});
                          }
                        : null,
                  ),
                if (Obavestenja.i.vremena.length < Obavestenja.najvise)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('Dodaj'),
                    onPressed: () => _promeniVreme(null),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          _Naslov('PRIJATELJI'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Obaveštenja o pozivima'),
            subtitle: const Text('Kad te prijatelj zove u sobu ili neko uđe u tvoju sobu dok nisi u njoj'),
            value: Push.i.pozivi,
            onChanged: (v) async {
              await Push.i.postaviPozive(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kad prijatelj otvori Kviz'),
            subtitle: const Text(
              'Javi mi kad neko od prijatelja uđe u aplikaciju (najviše jednom u 3 sata po prijatelju)',
            ),
            value: Push.i.pozivi && Push.i.ulazak,
            onChanged: Push.i.pozivi
                ? (v) async {
                    await Push.i.postaviUlazak(v);
                    setState(() {});
                  }
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Dostupan za brzu igru'),
            subtitle: const Text(
              'Dok si na početnom ekranu, nepoznati te vide pod nadimkom i možeš da uskočiš kad neko traži partiju. '
              'Vide tvoj avatar i ime, a prijatelji postajete tek kad oboje prihvatite zahtev.',
            ),
            value: Nepoznati.i.ukljuceno,
            onChanged: (v) async {
              await Nepoznati.i.postavi(v);
              setState(() {});
            },
          ),
          ListTile(
            key: const Key('podesavanja-ime'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.badge_outlined),
            title: const Text('Tvoje ime'),
            subtitle: Text('${emojiAvatara(Api.i.nalog?.avatar ?? '')} ${mojNadimak()}. Ovo ime vide svi igrači.'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilEkran()));
              if (mounted) setState(() {});
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.block),
            title: const Text('Uklonjeni i blokirani'),
            subtitle: const Text('Vrati nekog u krug prijatelja ili ga odblokiraj'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RaskidiEkran())),
          ),
          if (Api.i.admin)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Prijave igrača'),
              subtitle: const Text('Moderator: prihvati ili odbij prijave'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AdminPrijaveEkran())),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Moje prijave'),
            subtitle: const Text('Šta si prijavio i šta je odlučeno'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MojePrijaveEkran())),
          ),
          const SizedBox(height: 20),
          Text('TEMA', style: t.naslov(velicina: 13, tezina: FontWeight.w800).copyWith(letterSpacing: 1.5)),
          const SizedBox(height: 10),
          if (_teme.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: _ucitava
                    ? const CircularProgressIndicator()
                    : const Text('Teme nisu stigle. Proveri internet.', textAlign: TextAlign.center),
              ),
            ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              for (final o in _teme)
                _Kartica(o: o, izabrana: o.id == t.id, preuzima: _preuzima == o.id, onTap: () => _izaberi(o)),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Izabrana tema se čuva na telefonu. Kad je izmenimo, telefon preuzme novu verziju.',
            textAlign: TextAlign.center,
            style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .75)),
          ),
          const SizedBox(height: 28),
          FutureBuilder(
            future: PackageInfo.fromPlatform(),
            builder: (context, snap) => Text(
              snap.hasData ? 'Verzija ${snap.data!.version} (build ${snap.data!.buildNumber})' : ' ',
              textAlign: TextAlign.center,
              style: t.tekstStil(velicina: 12.5, tezina: FontWeight.w500, boja: t.tekst.withValues(alpha: .6)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Kartica extends StatelessWidget {
  const _Kartica({required this.o, required this.izabrana, required this.preuzima, required this.onTap});
  final OpisTeme o;
  final bool izabrana, preuzima;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final u = o.uzorak.length >= 3 ? o.uzorak : [Colors.grey, Colors.white, Colors.black];
    return Material(
      color: t.povrsina2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: izabrana ? BorderSide(color: t.istaknut, width: 2.5) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [u[0], u[0], u[1], u[1], u[2]], stops: const [0, .5, .5, .8, .8]),
                ),
                alignment: Alignment.center,
                child: preuzima
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : izabrana
                    ? const CircleAvatar(
                        radius: 13,
                        backgroundColor: Colors.white,
                        child: Icon(Icons.check, size: 18, color: Colors.black),
                      )
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Text(
                o.naziv,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.tekstStil(velicina: 14, boja: t.tekst),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Naslov extends StatelessWidget {
  const _Naslov(this.tekst);
  final String tekst;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      tekst,
      style: temaOd(context).naslov(velicina: 13, tezina: FontWeight.w800).copyWith(letterSpacing: 1.5),
    ),
  );
}
