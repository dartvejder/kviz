/// Ikonica za oblast pitanja (čip iznad pitanja, opcije igre).
const _ikone = {
  'Film': '🎬',
  'Geografija': '🌍',
  'Hrana i piće': '🍲',
  'Istorija': '🏛️',
  'Jezik i reči': '🔤',
  'Književnost': '📚',
  'Kultura': '🎭',
  'Lokalna pitanja': '🇷🇸',
  'Mitologija i religija': '⚡',
  'Muzika': '🎵',
  'Nauka': '🔬',
  'Priroda': '🌿',
  'Razno': '🎲',
  'Serije i TV': '📺',
  'Sport': '⚽',
  'Tehnologija': '💻',
  'Telo i zdravlje': '🩺',
  'Umetnost': '🎨',
};

String ikonaOblasti(String oblast) => _ikone[oblast] ?? '❓';
