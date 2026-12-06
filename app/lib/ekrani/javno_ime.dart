import 'package:flutter/material.dart';

import '../api.dart';
import '../avatari.dart';
import '../ime.dart';
import '../tema.dart';

/// Jednom za postojeće igrače (jedno ime za sve, decembar 2026): do sada su prijatelji videli ime, a nepoznati
/// nadimak sa liste. Igrač bira koje ime odsad vide svi: sadašnje, stari nadimak ili novo. Dok ne izabere,
/// nepoznati i dalje vide stari nadimak (server), pa se ništa ne otkriva bez pitanja.
Future<bool> potvrdiJavnoIme(BuildContext context) async {
  if (Api.i.nalog == null || Api.i.nalog!.javno) return true;
  final da = await Navigator.of(context).push<bool>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => const JavnoImeEkran()),
  );
  return da == true;
}

enum _Izbor { ime, nadimak, novo }

class JavnoImeEkran extends StatefulWidget {
  const JavnoImeEkran({super.key});
  @override
  State<JavnoImeEkran> createState() => _JavnoImeEkranState();
}

class _JavnoImeEkranState extends State<JavnoImeEkran> {
  final _novo = TextEditingController();
  late _Izbor _izbor = _Izbor.ime;
  bool _pravila = false;
  bool _radim = false;
  String? _greska;

  String get _ime => Api.i.nalog!.ime;
  String? get _nadimak => Api.i.nalog!.nadimak;

  @override
  void initState() {
    super.initState();
    ucitajImena();
    Api.i.predlogImena().then((ime) {
      if (mounted && _novo.text.isEmpty) setState(() => _novo.text = ime);
    });
  }

  Future<void> _sacuvaj() async {
    final ime = switch (_izbor) {
      _Izbor.ime => _ime,
      _Izbor.nadimak => _nadimak!,
      _Izbor.novo => ocistiIme(_novo.text),
    };
    if (_izbor == _Izbor.novo && greskaImena(ime) != null) {
      setState(() => _greska = greskaImena(ime));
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
      await Api.i.postaviIgraca(ime, Api.i.nalog!.avatar);
      if (mounted) Navigator.of(context).pop(true);
    } on GreskaServera catch (e) {
      // Npr. staro ime ne prolazi filter: igrač bira drugo.
      if (mounted) {
        setState(() {
          _greska = e.poruka;
          if (_izbor != _Izbor.novo) _izbor = _Izbor.novo;
        });
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ime nije sačuvano. Proveri internet i probaj ponovo.')),
        );
      }
    } finally {
      if (mounted) setState(() => _radim = false);
    }
  }

  Widget _opcija(_Izbor izbor, String naslov, String? podnaslov) {
    return RadioListTile<_Izbor>(
      key: Key('javno-${izbor.name}'),
      value: izbor,
      // ignore: deprecated_member_use
      groupValue: _izbor,
      // ignore: deprecated_member_use
      onChanged: (v) => setState(() {
        _izbor = v!;
        _greska = null;
      }),
      contentPadding: EdgeInsets.zero,
      title: Text(naslov, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: podnaslov == null ? null : Text(podnaslov),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final avatar = emojiAvatara(Api.i.nalog!.avatar);
    return KvizEkran(
      tema: t,
      naslov: 'Tvoje ime',
      nazad: false,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('Odsad imaš jedno ime', style: t.naslov(velicina: 22)),
              const SizedBox(height: 8),
              const Text(
                'Do sada su prijatelji videli tvoje ime, a igrači iz brze igre nadimak. '
                'Odsad svi vide isto ime. Izaberi koje:',
              ),
              const SizedBox(height: 12),
              _opcija(_Izbor.ime, '$avatar $_ime', 'Ime koje sada vide prijatelji'),
              if (_nadimak != null && _nadimak != _ime)
                _opcija(_Izbor.nadimak, '$avatar $_nadimak', 'Tvoj nadimak iz brze igre'),
              _opcija(_Izbor.novo, 'Novo ime', null),
              if (_izbor == _Izbor.novo) ...[
                const SizedBox(height: 8),
                PoljeImena(
                  kontroler: _novo,
                  predlog: Api.i.predlogImena,
                  greska: _greska,
                  promena: () => setState(() => _greska = null),
                ),
              ] else if (_greska != null)
                Text(_greska!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 12),
              PrihvatamPravila(prihvaceno: _pravila, promena: (v) => setState(() => _pravila = v)),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('javno-sacuvaj'),
                onPressed: _radim ? null : _sacuvaj,
                child: const Text('Sačuvaj'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Ime možeš da promeniš u Profilu, jednom dnevno.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
