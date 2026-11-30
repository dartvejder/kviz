import 'dart:math';

import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../nepoznati.dart';
import '../tema.dart';
import '../prijava.dart';
import 'sacuvaj.dart';
import 'statistika.dart';

/// Ime, avatar i nadimak za brzu igru; prvi put pravi nalog. Ovde je i "Obriši nalog".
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

  /// Nadimak za brzu igru (nepoznati vide samo njega); novi igrač dobija nasumičan predlog.
  late String _nadimak = Api.i.nalog == null
      ? '${pridevi[Random().nextInt(pridevi.length)]} ${zivotinje[Random().nextInt(zivotinje.length)]}'
      : mojNadimak();
  late final Future<bool> _prijava = Prijava.dostupna();

  /// Novo ime mora da ima bar jedno slovo ili cifru (samo emoji se ne prepoznaje na listama).
  /// Postojeće ime ostaje kakvo jeste, pa se avatar može menjati i bez novog imena.
  String? get _greskaImena {
    final ime = _ime.text.trim();
    if (ime.isEmpty || ime == Api.i.nalog?.ime) return null;
    return imaSlovo(ime) ? null : 'Ime mora da ima bar jedno slovo.';
  }

  Future<void> _sacuvaj() async {
    if (_ime.text.trim().isEmpty || _greskaImena != null) {
      setState(() {});
      return;
    }
    setState(() => _radim = true);
    try {
      await Api.i.postaviIgraca(_ime.text.trim(), _avatar);
      // Nadimak se bira tek pri prvoj brzoj igri; ovde samo kad se menja na profilu.
      if (!widget.prvi && Api.i.nalog!.nadimak != null && Api.i.nalog!.nadimak != _nadimak) {
        await Api.i.postaviNadimak(_nadimak);
      }
      if (!mounted) return;
      if (widget.prvi) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PocetnaEkran()));
      } else {
        Navigator.of(context).pop();
      }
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
              TextField(
                controller: _ime,
                maxLength: 20,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Tvoje ime',
                  border: const OutlineInputBorder(),
                  errorText: _greskaImena,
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
              // Nadimak za brzu igru: bira se pri prvoj brzoj igri, posle se menja ovde.
              if (!widget.prvi && Api.i.nalog?.nadimak != null) ...[
                const SizedBox(height: 24),
                Text('Nadimak za igru sa nepoznatima', style: t.tekstStil(velicina: 16)),
                const SizedBox(height: 4),
                Text(objasnjenjeNadimka, style: t.tekstStil(velicina: 13, tezina: FontWeight.w500)),
                const SizedBox(height: 12),
                BiracNadimka(
                  key: const Key('profil-nadimak'),
                  pocetni: _nadimak,
                  avatar: _avatar,
                  promena: (n) => setState(() => _nadimak = n),
                ),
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

/// Ima li ime bar jedno slovo ili cifru (a ne samo emoji i znakove).
bool imaSlovo(String ime) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(ime);
