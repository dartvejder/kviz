import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../ime.dart';
import '../tema.dart';
import '../prijava.dart';
import 'sacuvaj.dart';
import 'statistika.dart';

/// Ime (jedno za sve: vide ga i prijatelji i nepoznati) i avatar; prvi put pravi nalog. Ovde je i "Obriši nalog".
class ProfilEkran extends StatefulWidget {
  const ProfilEkran({super.key, this.prvi = false});
  final bool prvi;
  @override
  State<ProfilEkran> createState() => _ProfilEkranState();
}

class _ProfilEkranState extends State<ProfilEkran> {
  late final _ime = TextEditingController(text: Api.i.nalog?.ime ?? '');
  late String _avatar = Api.i.nalog?.avatar ?? avatari.first;
  bool _radim = false;

  late final Future<bool> _prijava = Prijava.dostupna();

  /// Pravila ponašanja: prihvataju se pre prvog javnog imena (novi igrač i postojeći koji još nije potvrdio).
  late bool _pravila = Api.i.nalog?.javno == true;

  /// Poruka servera ispod polja (npr. rezervisano ime ili promena jednom dnevno).
  String? _greskaServera;

  @override
  void initState() {
    super.initState();
    // Novi igrač odmah dobija predlog sa kockice (ime koje niko nema); može da ga prepravi.
    if (Api.i.nalog == null) {
      Api.i.predlogImena().then((ime) {
        if (mounted && _ime.text.isEmpty) setState(() => _ime.text = ime);
      });
    }
  }

  /// Staro ime (od pre pravila) može da ostane i ako ne prolazi nova pravila o obliku; server proverava psovke.
  String? get _greskaImena {
    final ime = _ime.text.trim();
    if (ime.isNotEmpty && ime == Api.i.nalog?.ime) return null;
    return greskaImena(ime);
  }

  Future<void> _sacuvaj() async {
    if (_greskaImena != null) {
      setState(() => _greskaServera = _greskaImena);
      return;
    }
    if (!_pravila) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Označi da prihvataš pravila ponašanja.')),
      );
      return;
    }
    setState(() => _radim = true);
    try {
      await Api.i.postaviIgraca(ocistiIme(_ime.text), _avatar);
      if (!mounted) return;
      if (widget.prvi) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PocetnaEkran()));
      } else {
        Navigator.of(context).pop();
      }
    } on GreskaServera catch (e) {
      if (mounted) setState(() => _greskaServera = e.poruka);
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  Future<void> _obrisi() async {
    final da = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Obriši nalog?'),
        content: const Text('Brišu se tvoje ime, rezultati i spisak odigranih pitanja. Ovo ne može da se vrati.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Otkaži')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Obriši')),
        ],
      ),
    );
    if (da != true) return;
    await Api.i.obrisiNalog();
    if (!mounted) return;
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const ProfilEkran(prvi: true)), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return KvizEkran(
      tema: temaOd(context),
      naslov: widget.prvi ? 'Dobro došao' : 'Profil',
      nazad: !widget.prvi,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Center(
                child: Container(
                  width: 92,
                  height: 92,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.povrsina2,
                    shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
                    border: Border.all(color: t.primarna, width: 3),
                    boxShadow: [BoxShadow(color: t.primarna.withValues(alpha: .35), blurRadius: 24)],
                  ),
                  child: Text(_avatar, style: const TextStyle(fontSize: 50)),
                ),
              ),
              const SizedBox(height: 16),
              PoljeImena(
                kontroler: _ime,
                predlog: Api.i.predlogImena,
                greska: _greskaServera,
                promena: () => setState(() => _greskaServera = null),
              ),
              if (Api.i.imeDo case final doKad? when doKad.isAfter(DateTime.now()) && Api.i.nalog?.javno == true)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 6),
                  child: Text(
                    'Ime možeš ponovo da promeniš za ${doKad.difference(DateTime.now()).inHours + 1} h.',
                    style: t.tekstStil(velicina: 13, tezina: FontWeight.w500),
                  ),
                ),
              const SizedBox(height: 8),
              const Text('Izaberi avatar'),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 5,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (final a in avatari)
                    Semantics(
                      selected: a == _avatar,
                      button: true,
                      label: a,
                      child: InkWell(
                        customBorder: t.zaobljenje == 0 ? const RoundedRectangleBorder() : const CircleBorder(),
                        onTap: () => setState(() => _avatar = a),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: t.zaobljenje == 0 ? BoxShape.rectangle : BoxShape.circle,
                            color: a == _avatar ? t.primarna.withValues(alpha: .22) : t.povrsina2,
                            border: Border.all(color: a == _avatar ? t.primarna : Colors.transparent, width: 2.5),
                          ),
                          child: Text(a, style: const TextStyle(fontSize: 28)),
                        ),
                      ),
                    ),
                ],
              ),
              if (Api.i.nalog?.javno != true) ...[
                const SizedBox(height: 16),
                PrihvatamPravila(prihvaceno: _pravila, promena: (v) => setState(() => _pravila = v)),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: _radim ? null : _sacuvaj, child: Text(widget.prvi ? 'Kreni' : 'Sačuvaj')),
              FutureBuilder(
                future: _prijava,
                builder: (context, snap) {
                  if (snap.data != true) return const SizedBox.shrink();
                  final prijave = Api.i.nalog?.prijave ?? const <String>[];
                  if (prijave.isNotEmpty) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.cloud_done, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            'Napredak je sačuvan (${prijave.map((p) => p == 'google' ? 'Google' : 'Apple').join(', ')})',
                          ),
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => SacuvajEkran(prvi: widget.prvi)));
                        if (mounted) setState(() {});
                      },
                      icon: Icon(widget.prvi ? Icons.restore : Icons.cloud_upload),
                      label: Text(widget.prvi ? 'Već si igrao? Vrati svoj nalog' : 'Sačuvaj napredak'),
                    ),
                  );
                },
              ),
              if (!widget.prvi) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatistikaEkran())),
                  icon: const Icon(Icons.bar_chart),
                  label: const Text('Moja statistika'),
                ),
                const SizedBox(height: 36),
                TextButton.icon(
                  onPressed: _obrisi,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Obriši nalog'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ima li ime bar jedno slovo ili cifru (a ne samo emoji i znakove); stara imena mogu biti samo emoji.
bool imaSlovo(String ime) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(ime);
