import 'package:flutter/material.dart';

import 'tema.dart';
import 'avatari.dart';

/// Obaveštenje koje je stiglo dok traje partija: ne iskače preko pitanja, nego čeka
/// u zvoncetu (gore desno) i na ekranu "Partija završena" ("Dok si igrao").
class Propusteno {
  const Propusteno({required this.tekst, this.avatar, this.kod});
  final String tekst;
  final String? avatar;

  /// Poziv u sobu: kod sobe za dugme "Uđi".
  final String? kod;
}

class TokomIgre {
  TokomIgre._();
  static final TokomIgre i = TokomIgre._();

  /// true dok se igra pitanje ili gleda otkriveni odgovor (ne u čekaonici i ne na kraju).
  bool uPartiji = false;

  /// Koliko je ekrana igre otvoreno (brojač, jer "Igraj ponovo" otvori novi pre nego što se stari zatvori).
  /// Dok je ekran igre otvoren (i u čekaonici i na kraju), pozivi ne idu u traku na dnu ekrana,
  /// jer bi prekrili odgovore kad partija krene.
  int _ekraniIgre = 0;
  bool get uIgri => _ekraniIgre > 0;
  void otvorenEkranIgre() => _ekraniIgre++;
  void zatvorenEkranIgre() => _ekraniIgre = _ekraniIgre > 0 ? _ekraniIgre - 1 : 0;

  final lista = ValueNotifier<List<Propusteno>>(const []);

  void dodaj(Propusteno p) {
    // Novi poziv u istu sobu zamenjuje stari.
    lista.value = [p, ...lista.value.where((x) => p.kod == null || x.kod != p.kod)].take(10).toList();
  }

  void skloni(Propusteno p) => lista.value = lista.value.where((x) => x != p).toList();
}

/// Spisak propuštenih obaveštenja: na kraju partije kao kartica, a tokom partije u donjem listu.
class DokSiIgrao extends StatelessWidget {
  const DokSiIgrao({super.key, required this.onUdji, this.okvir = true});

  /// Poziv u sobu: igrač želi da pređe u tu sobu.
  final void Function(String kod) onUdji;
  final bool okvir;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return ValueListenableBuilder(
      valueListenable: TokomIgre.i.lista,
      builder: (context, lista, _) {
        if (lista.isEmpty) return const SizedBox.shrink();
        final sadrzaj = Column(
          key: const Key('dok-si-igrao'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.notifications, size: 18, color: t.istaknut),
                const SizedBox(width: 6),
                Text('Dok si igrao', style: t.naslov(velicina: 15, tezina: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 4),
            for (final p in lista)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    AvatarSlika(p.avatar ?? '🔔', velicina: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(p.tekst, style: t.tekstStil(velicina: 14, tezina: FontWeight.w600)),
                    ),
                    if (p.kod != null)
                      FilledButton(
                        onPressed: () {
                          TokomIgre.i.skloni(p);
                          onUdji(p.kod!);
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                        ),
                        child: const Text('Uđi'),
                      ),
                    IconButton(
                      tooltip: 'Skloni',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close, size: 18, color: t.tekst.withValues(alpha: .6)),
                      onPressed: () => TokomIgre.i.skloni(p),
                    ),
                  ],
                ),
              ),
          ],
        );
        if (!okvir) return sadrzaj;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 8),
          decoration: BoxDecoration(
            color: t.panel,
            borderRadius: BorderRadius.circular(t.zaobljenje),
            border: Border.all(color: t.primarna, width: 1.5),
          ),
          child: sadrzaj,
        );
      },
    );
  }
}

/// Zvonce u zaglavlju partije sa brojem propuštenih obaveštenja (nevidljivo kad ih nema).
class ZvonceIgre extends StatelessWidget {
  const ZvonceIgre({super.key, required this.onUdji});
  final void Function(String kod) onUdji;

  @override
  Widget build(BuildContext context) {
    final t = temaOd(context);
    return ValueListenableBuilder(
      valueListenable: TokomIgre.i.lista,
      builder: (context, lista, _) {
        if (lista.isEmpty) return const SizedBox.shrink();
        return IconButton(
          key: const Key('zvonce-igre'),
          tooltip: 'Obaveštenja',
          icon: Badge(
            label: Text('${lista.length}'),
            backgroundColor: t.netacno,
            child: const Icon(Icons.notifications),
          ),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (c) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                child: DokSiIgrao(
                  okvir: false,
                  onUdji: (kod) {
                    Navigator.pop(c);
                    onUdji(kod);
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
