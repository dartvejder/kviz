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

/// Prisustvo na početnom ekranu: dok je igrač na početnom ekranu, a aplikacija u prvom planu,
/// drži jednu vezu sa serverom. Server javlja koliko je drugih ljudi u Kvizu i, ako je igrač
/// dostupan za brzu igru, ko upravo traži partiju. Na drugim ekranima i u igri veze nema, pa
/// niko ne može da ga uznemirava.
class Prisustvo {
  Prisustvo._();
  static final Prisustvo i = Prisustvo._();

  /// Koliko je drugih ljudi u Kvizu; null dok veza ne proradi.
  final broj = ValueNotifier<int?>(null);

  /// Ko trenutno traži partiju (najnoviji na kraju).
  final traze = ValueNotifier<List<Trazenje>>(const []);

  WebSocketChannel? _kanal;
  Timer? _ping;
  Timer? _ponovo;
  bool _zeli = false;
  bool _dostupan = false;
  int _pokusaj = 0;

  @visibleForTesting
  static WebSocketChannel Function(Uri)? napraviKanal;

  /// Početni ekran je vidljiv: poveži se (ili samo javi promenu "Dostupan").
  void ukljuci({required bool dostupan}) {
    final promena = dostupan != _dostupan;
    _dostupan = dostupan;
    if (!dostupan) traze.value = const [];
    if (_zeli && _kanal != null) {
      if (promena) _posalji({'t': 'dostupan', 'da': dostupan});
      return;
    }
    _zeli = true;
    _povezi();
  }

  /// Igrač je otišao sa početnog ekrana ili aplikacija ide u pozadinu.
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
    final uri = Uri.parse('$ws/ws/prisustvo?id=${ja.id}&token=${ja.token}&dostupan=${_dostupan ? 1 : 0}');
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
      case 'trazi':
        if (!_dostupan) return;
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
