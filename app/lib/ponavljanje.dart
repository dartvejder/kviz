import 'package:shared_preferences/shared_preferences.dart';

/// "Ponovi šta nisi znao": pitanja na koja sam pogrešio ili nisam odgovorio, na ovom telefonu
/// (bez upisa na server). Kad posle tačno odgovorim, pitanje ispada sa spiska.
class Greske {
  static const _kljuc = 'nisam_znao';
  static const najvise = 60;
  static const uPartiji = 10;

  /// Posle partije: iz pregleda (id, tacan, odgovori) dopunjava spisak.
  static Future<void> zapamti(List<Map<String, dynamic>> pregled, String ja) async {
    final p = await SharedPreferences.getInstance();
    final lista = novaLista(p.getStringList(_kljuc) ?? const [], pregled, ja);
    await p.setStringList(_kljuc, lista);
  }

  /// Čista funkcija (za test): najnovije greške napred, bez duplikata, tačni odgovori skinuti.
  static List<String> novaLista(List<String> staro, List<Map<String, dynamic>> pregled, String ja) {
    final tacno = <String>{};
    final pogresno = <String>[];
    for (final q in pregled) {
      final odgovori = (q['odgovori'] as Map?) ?? const {};
      if (!odgovori.containsKey(ja) || q['id'] is! int) continue;
      final id = '${q['id']}';
      if (odgovori[ja] == q['tacan']) {
        tacno.add(id);
      } else {
        pogresno.add(id);
      }
    }
    final lista = [...pogresno, ...staro.where((x) => !tacno.contains(x) && !pogresno.contains(x))];
    return lista.take(najvise).toList();
  }

  static Future<List<int>> lista() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_kljuc) ?? const []).map(int.tryParse).whereType<int>().toList();
  }
}

/// Tema nedelje: ista oblast za sve tokom jedne nedelje (ponedeljak–nedelja), redom kroz sve oblasti.
String temaNedelje(List<String> oblasti, DateTime sad) {
  final sortirano = [...oblasti]..sort();
  // Broj nedelje od ponedeljka 5. 1. 1970.
  final dan = DateTime.utc(sad.year, sad.month, sad.day).difference(DateTime.utc(1970, 1, 5)).inDays;
  return sortirano[(dan ~/ 7) % sortirano.length];
}

/// Rezultat dnevnog izazova za deljenje, kao kvadratići (bez otkrivanja pitanja).
String tekstIzazova(List<Map<String, dynamic>> pregled, String ja, int poeni, DateTime dan, {String? link}) {
  final kvadrati = [
    for (final q in pregled)
      switch ((q['odgovori'] as Map?)?[ja]) {
        null => '⬜',
        final o when o == q['tacan'] => '🟩',
        _ => '🟥',
      },
  ].join();
  final tacnih = kvadrati.runes.where((r) => r == '🟩'.runes.first).length;
  return 'Kviz opšte kulture · dnevni izazov ${dan.day}. ${dan.month}.\n'
      '$kvadrati\n'
      '$tacnih/${pregled.length} tačnih · $poeni poena\n'
      '${link ?? 'Možeš li bolje?'}';
}
