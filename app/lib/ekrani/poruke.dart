import 'package:flutter/material.dart';

import '../analitika.dart';
import '../api.dart';
import '../tema.dart';

/// "Pre 5 min", "pre 3 h", "juče", "12. 11."
String kadaPoruka(int ms, [DateTime? sad]) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final razlika = (sad ?? DateTime.now()).difference(d);
  if (razlika.inMinutes < 1) return 'upravo';
  if (razlika.inMinutes < 60) return 'pre ${razlika.inMinutes} min';
  if (razlika.inHours < 24) return 'pre ${razlika.inHours} h';
  if (razlika.inDays < 2) return 'juče';
  return '${d.day}. ${d.month}.';
}

IconData ikonaPoruke(String? tip) => switch (tip) {
  'poziv' => Icons.mail_outline,
  'soba' => Icons.meeting_room_outlined,
  'zahtev' => Icons.person_add_alt,
  'prijatelj' => Icons.people_outline,
  'prijava' => Icons.flag_outlined,
  'admin' => Icons.shield_outlined,
  'duel' || 'dueli' => Icons.sports_kabaddi,
  _ => Icons.notifications_none,
};

/// Lista obaveštenja (zvonce na početnom ekranu): sve što je stiglo kao push o događaju,
/// i kad je push propušten. Nepročitano je podebljano dok se ne dodirne. Dodir vraća poruku
/// početnom ekranu, koji otvara sobu, prijatelje ili prijave.
class PorukeEkran extends StatefulWidget {
  const PorukeEkran({super.key});
  @override
  State<PorukeEkran> createState() => _PorukeEkranState();
}

class _PorukeEkranState extends State<PorukeEkran> {
  /// Lista na ekranu: odmah poslednja poznata (sa telefona), pa sveža sa servera.
  List<Map<String, dynamic>>? _lista;
  bool _greska = false;

  @override
  void initState() {
    super.initState();
    Analitika.i.ekran('obavestenja');
    Api.i.sacuvanePoruke().then((s) {
      if (mounted && _lista == null && s != null) setState(() => _lista = s);
    });
    _osvezi();
  }

  Future<void> _osvezi() async {
    try {
      final l = await Api.i.poruke();
      if (mounted) {
        setState(() {
          _lista = l;
          _greska = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _greska = true);
    }
  }

  Future<void> _sveProcitano(List<Map<String, dynamic>> lista) async {
    setState(() {
      for (final p in lista) {
        p['novo'] = false;
      }
    });
    Api.i.neprocitano.value = 0;
    try {
      await Api.i.procitano();
    } catch (_) {}
  }

  void _otvori(Map<String, dynamic> p) {
    if (p['novo'] == true) {
      p['novo'] = false;
      if (Api.i.neprocitano.value > 0) Api.i.neprocitano.value--;
      Api.i.procitano(p['tag'] as String).catchError((_) {});
    }
    Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    final lista = _lista;
    final imaNovih = lista?.any((p) => p['novo'] == true) ?? false;
    return KvizEkran(
      tema: t,
      naslov: 'Obaveštenja',
      akcije: [
        if (imaNovih)
          IconButton(
            tooltip: 'Označi sve kao pročitano',
            icon: const Icon(Icons.done_all),
            onPressed: () => _sveProcitano(lista!),
          ),
      ],
      body: Builder(
        builder: (context) {
          if (_greska && lista == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Obaveštenja nisu stigla. Proveri internet.', textAlign: TextAlign.center),
                    TextButton(onPressed: _osvezi, child: const Text('Pokušaj ponovo')),
                  ],
                ),
              ),
            );
          }
          if (lista == null) return const Center(child: CircularProgressIndicator());
          return RefreshIndicator(
            onRefresh: _osvezi,
            child: lista.isEmpty
                ? ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Nema obaveštenja. Ovde stižu pozivi u sobu, zahtevi za prijateljstvo, '
                          'novi prijatelji i odgovori na tvoje prijave, i kad propustiš push.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [for (final p in lista) KarticaPoruke(p: p, tema: t, onTap: () => _otvori(p))],
                  ),
          );
        },
      ),
    );
  }
}

class KarticaPoruke extends StatelessWidget {
  const KarticaPoruke({super.key, required this.p, required this.tema, this.onTap});
  final Map<String, dynamic> p;
  final KvizTema tema;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = tema;
    final novo = p['novo'] == true;
    final podaci = (p['podaci'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(ikonaPoruke(podaci['tip'] as String?), color: novo ? t.primarna : t.tekst.withValues(alpha: .6)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p['naslov'] ?? ''}',
                      style: TextStyle(fontSize: 15.5, fontWeight: novo ? FontWeight.w800 : FontWeight.w500),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${p['tekst'] ?? ''}',
                      style: TextStyle(color: t.tekst.withValues(alpha: novo ? .95 : .7)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      kadaPoruka(p['vreme'] as int? ?? 0),
                      style: TextStyle(fontSize: 12, color: t.tekst.withValues(alpha: .6)),
                    ),
                  ],
                ),
              ),
              if (novo)
                Padding(
                  padding: const EdgeInsets.only(left: 8, top: 4),
                  child: Container(
                    key: const ValueKey('novo'),
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: t.primarna, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
