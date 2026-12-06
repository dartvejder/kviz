import { imeUPartiji } from "./ime";

/**
 * Nadimci za brzu igru sa nepoznatima. Igrač ih ne kuca: biraju se iz ove proverene liste
 * (pridev + životinja, oba u muškom rodu da se slažu), pa nema šta da se moderiše.
 * Od decembra 2026 igrač ima jedno ime za sve (src/ime.ts); lista ostaje kao nasumičan predlog (kockica),
 * kao ime posle prijava i kao nadimak igrača koji još nisu potvrdili javno ime (stare verzije aplikacije).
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

function broj(n: string): number {
  const [p, z] = n.split(" ");
  return ZIVOTINJE.indexOf(z) * PRIDEVI.length + PRIDEVI.indexOf(p);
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

/** Da li je tekst nadimak sa liste ("Pridev Životinja"); igrač bira samo odavde. */
export function validanNadimak(tekst: unknown): tekst is string {
  if (typeof tekst !== "string") return false;
  const [p, z, visak] = tekst.split(" ");
  return visak === undefined && PRIDEVI.includes(p) && ZIVOTINJE.includes(z ?? "");
}

/**
 * Nadimak igrača u partiji: izabrani (ako ga ima i nije zauzet), inače onaj iz id-ja.
 * Ako je zauzet, uzima se sledeći slobodan sa liste.
 */
export function nadimak(id: string, zauzeti: Iterable<string> = [], izabran?: string | null): string {
  const z = new Set(zauzeti);
  // Ime koje je igrač sam upisao (jedno ime za sve): isto se ne zabranjuje, drugi u partiji dobija " 2".
  if (izabran && !validanNadimak(izabran)) return imeUPartiji(izabran, z);
  if (izabran && validanNadimak(izabran) && !z.has(izabran)) return izabran;
  const start = (izabran && validanNadimak(izabran) ? broj(izabran) : hes(id)) % UKUPNO;
  for (let k = 0; k < UKUPNO; k++) {
    const n = nadimakBroj((start + k) % UKUPNO);
    if (!z.has(n)) return n;
  }
  return nadimakBroj(start);
}
