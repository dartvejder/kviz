import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// Neko upravo traži partiju (brza igra): vidi se samo avatar i nadimak.
class Trazenje {
  Trazenje({required this.k, required this.avatar, required this.nadimak, required this.istice});
  final String k;
  final String avatar;
  final String nadimak;
  final DateTime istice;

  Duration get preostalo => istice.difference(DateTime.now());
}

/// Prijatelj zove u sobu (stiglo preko veze prisustva, dok je aplikacija otvorena).
class PozivUzivo {
  const PozivUzivo({required this.kod, required this.ime, required this.avatar, required this.kasnije});
  final String kod;
  final String ime;
  final String avatar;

  /// Poziv je stigao dok je igrač bio usred partije, pa je čekao kraj.
  final bool kasnije;
}

/// Prisustvo: dok je aplikacija u prvom planu, drži jednu vezu sa serverom i javlja gde je igrač
/// (početni ekran, partija ili drugi ekran). Server javlja koliko je drugih ljudi u Kvizu, ko upravo
/// traži partiju (samo dok je igrač na početnom ekranu i dostupan za brzu igru) i pozive prijatelja
/// (usred partije poziv čeka na serveru, pa stiže kad partija završi).
class Prisustvo {
  Prisustvo._();
  static final Prisustvo i = Prisustvo._();

  /// Koliko je drugih ljudi u Kvizu; null dok veza ne proradi.
  final broj = ValueNotifier<int?>(null);

  /// Ko trenutno traži partiju (najnoviji na kraju).
  final traze = ValueNotifier<List<Trazenje>>(const []);

  final _pozivi = StreamController<PozivUzivo>.broadcast();

  /// Pozivi prijatelja u sobu.
  Stream<PozivUzivo> get pozivi => _pozivi.stream;

  bool _pocetna = true;
  bool _uPartiji = false;

  /// Gde je igrač, za server: pocetna, igra ili drugo.
  String get stanje => _uPartiji ? 'igra' : (_pocetna ? 'pocetna' : 'drugo');

  /// Igra pitanje ili gleda otkriven odgovor (poziv tada čeka na serveru).
  set uPartiji(bool da) {
    if (da == _uPartiji) return;
    final pre = stanje;
    _uPartiji = da;
    if (stanje != pre) _posalji({'t': 'stanje', 's': stanje});
  }

  WebSocketChannel? _kanal;
  Timer? _ping;
  Timer? _ponovo;
  bool _zeli = false;
  bool _dostupan = false;
  int _pokusaj = 0;

  @visibleForTesting
  static WebSocketChannel Function(Uri)? napraviKanal;

  /// Aplikacija je u prvom planu: poveži se (ili samo javi promenu "Dostupan" i ekrana).
  /// [pocetna]: početni ekran je na vrhu.
  void ukljuci({required bool dostupan, bool pocetna = true}) {
    final promena = dostupan != _dostupan;
    final pre = stanje;
    _dostupan = dostupan;
    _pocetna = pocetna;
    if (!dostupan || !pocetna) traze.value = const [];
    if (_zeli && _kanal != null) {
      if (promena) _posalji({'t': 'dostupan', 'da': dostupan});
      if (stanje != pre) _posalji({'t': 'stanje', 's': stanje});
      return;
    }
    _zeli = true;
    _povezi();
  }

  /// Aplikacija ide u pozadinu (ili igrač nije prijavljen).
  void iskljuci() {
    _zeli = false;
    _ponovo?.cancel();
    _ping?.cancel();
    final k = _kanal;
    _kanal = null;
    try {
      k?.sink.close();
    } catch (_) {}
    broj.value = null;
    traze.value = const [];
  }

  void _posalji(Object m) {
    try {
      _kanal?.sink.add(m is String ? m : jsonEncode(m));
    } catch (_) {}
  }

  void _povezi() {
    final ja = Api.i.nalog;
    if (ja == null || !_zeli) return;
    final ws = server.replaceFirst('http', 'ws');
    final uri = Uri.parse('$ws/ws/prisustvo?id=${ja.id}&token=${ja.token}&dostupan=${_dostupan ? 1 : 0}&s=$stanje');
    final WebSocketChannel k;
    try {
      k = (napraviKanal ?? WebSocketChannel.connect)(uri);
    } catch (_) {
      _zakaziPonovo();
      return;
    }
    _kanal = k;
    _ping?.cancel();
    // Mobilna mreža gasi tihe veze; server odgovara bez buđenja (ne košta).
    _ping = Timer.periodic(const Duration(seconds: 30), (_) => _posalji('ping'));
    var kraj = false;
    void gotovo() {
      if (kraj) return;
      kraj = true;
      if (!identical(_kanal, k)) return;
      _kanal = null;
      _ping?.cancel();
      _zakaziPonovo();
    }

    k.stream.listen(
      (poruka) {
        if (!identical(_kanal, k) || poruka == 'pong') return;
        _pokusaj = 0;
        try {
          primi(jsonDecode(poruka as String) as Map<String, dynamic>);
        } catch (_) {}
      },
      onDone: gotovo,
      onError: (_) => gotovo(),
      cancelOnError: true,
    );
  }

  void _zakaziPonovo() {
    if (!_zeli) return;
    _pokusaj++;
    _ponovo?.cancel();
    _ponovo = Timer(Duration(seconds: (2 * _pokusaj).clamp(2, 30)), () {
      if (_zeli && _kanal == null) _povezi();
    });
  }

  /// Poruka sa servera (javno zbog testova).
  @visibleForTesting
  void primi(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'broj':
        broj.value = (m['n'] as num).toInt();
      case 'poziv':
        _pozivi.add(
          PozivUzivo(
            kod: m['kod'] as String,
            ime: m['ime'] as String? ?? '',
            avatar: m['avatar'] as String? ?? '🙂',
            kasnije: m['kasnije'] == true,
          ),
        );
      case 'trazi':
        if (!_dostupan || stanje != 'pocetna') return;
        final t = Trazenje(
          k: m['k'] as String,
          avatar: m['avatar'] as String? ?? '🙂',
          nadimak: m['nadimak'] as String? ?? '',
          istice: DateTime.now().add(Duration(milliseconds: (m['za'] as num).toInt())),
        );
        if (t.preostalo < const Duration(seconds: 2)) return;
        traze.value = [...traze.value.where((x) => x.k != t.k), t];
      case 'trazi-kraj':
        traze.value = traze.value.where((x) => x.k != m['k']).toList();
    }
  }
}
