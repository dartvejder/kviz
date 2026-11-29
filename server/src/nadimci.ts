/**
 * Nadimci za brzu igru sa nepoznatima. Igrač ih ne kuca: biraju se iz ove proverene liste
 * (pridev + životinja, oba u muškom rodu da se slažu), pa nema šta da se moderiše.
 * Nadimak zavisi od id-ja igrača, pa je isti u svakoj brzoj igri (i u zahtevu za prijateljstvo),
 * a u jednoj partiji nikad nisu dva ista.
 */
export const PRIDEVI = [
  "Brzi", "Hrabri", "Mudri", "Veseli", "Snažni", "Lukavi", "Vešti", "Smeli", "Plavi", "Zlatni",
  "Srebrni", "Crveni", "Zeleni", "Tihi", "Vredni", "Odvažni", "Nasmejani", "Razigrani", "Pametni", "Okretni",
  "Budni", "Ponosni", "Sjajni", "Hitri", "Vatreni", "Ledeni", "Noćni", "Planinski", "Šumski", "Mali",
  "Veliki", "Čupavi", "Pegavi", "Prugasti", "Mirni", "Strpljivi", "Srećni", "Dobri", "Gromki", "Snalažljivi",
];

export const ZIVOTINJE = [
  "Soko", "Vuk", "Medved", "Lav", "Tigar", "Ris", "Jež", "Zec", "Orao", "Delfin",
  "Pingvin", "Jazavac", "Dabar", "Galeb", "Gavran", "Slavuj", "Labud", "Jelen", "Bizon", "Gepard",
  "Leopard", "Kengur", "Papagaj", "Pelikan", "Krokodil", "Kit", "Hrčak", "Leptir", "Kameleon", "Rakun",
  "Tukan", "Ovan", "Konj", "Som", "Detlić", "Vrabac", "Ždral", "Fazan", "Paun", "Mungos",
];

const UKUPNO = PRIDEVI.length * ZIVOTINJE.length;

function nadimakBroj(n: number): string {
  // Pridev i životinja se menjaju nezavisno, pa susedni brojevi ne daju istu životinju.
  return `${PRIDEVI[n % PRIDEVI.length]} ${ZIVOTINJE[Math.floor(n / PRIDEVI.length) % ZIVOTINJE.length]}`;
}

function hes(tekst: string): number {
  // FNV-1a, 32 bita: stabilno, bez zavisnosti.
  let h = 0x811c9dc5;
  for (let i = 0; i < tekst.length; i++) {
    h ^= tekst.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h;
}

/** Nadimak igrača; ako je u partiji već zauzet, uzima se sledeći slobodan sa liste. */
export function nadimak(id: string, zauzeti: Iterable<string> = []): string {
  const z = new Set(zauzeti);
  const start = hes(id) % UKUPNO;
  for (let k = 0; k < UKUPNO; k++) {
    const n = nadimakBroj((start + k) % UKUPNO);
    if (!z.has(n)) return n;
  }
  return nadimakBroj(start);
}
