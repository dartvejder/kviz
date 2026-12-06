/**
 * Nasumični predlozi imena (kockica): pridev + imenica, pridev u rodu imenice („Brzi Soko“, „Mudra Sova“,
 * „Tiho Jezero“). Spisak reči je zajednički fajl svih aplikacija (`predlozi_imena.json`, ista kopija u
 * aplikaciji; test proverava). ~35.000 kombinacija; preduga (preko 20 znakova) se preskaču.
 */
import reci from "./predlozi_imena.json";
import { NAJVISE } from "./ime";

type Rod = "m" | "z" | "s";
const R = reci as { pridevi: [string, string, string][]; imenice: Record<Rod, string[]> };
const RODOVI: Rod[] = ["m", "z", "s"];
const SVE_IMENICE = RODOVI.flatMap((rod) => R.imenice[rod].map((im) => [rod, im] as const));

/** Broj svih kombinacija (pre odbacivanja predugih). */
export const BROJ_KOMBINACIJA = R.pridevi.length * SVE_IMENICE.length;

/** Predlog broj k (0 ≤ k < BROJ_KOMBINACIJA), ili null ako je predug. */
export function predlogBroj(k: number): string | null {
  const [rod, imenica] = SVE_IMENICE[Math.floor(k / R.pridevi.length) % SVE_IMENICE.length];
  const pridev = R.pridevi[k % R.pridevi.length][RODOVI.indexOf(rod)];
  const ime = `${pridev} ${imenica}`;
  return [...ime].length <= NAJVISE ? ime : null;
}

/** Nasumičan predlog (bez provere da li ga neko već ima). */
export function nasumicanPredlog(slucajno: () => number = Math.random): string {
  for (;;) {
    const ime = predlogBroj(Math.floor(slucajno() * BROJ_KOMBINACIJA));
    if (ime) return ime;
  }
}

/** Koliko kandidata se proverava jednim upitom. */
const KANDIDATA = 8;

/**
 * Predlog koji niko još nema. Jedan upit nad indeksom igraci(ime) za 8 kandidata: čita samo redove koji se
 * poklope (obično 0), ne celu tabelu. Ako su svi zauzeti (skoro nemoguće), dobija broj na kraju.
 */
export async function slobodanPredlog(db: D1Database, slucajno: () => number = Math.random): Promise<string> {
  const kandidati = new Set<string>();
  while (kandidati.size < KANDIDATA) kandidati.add(nasumicanPredlog(slucajno));
  const lista = [...kandidati];
  const r = await db
    .prepare(`SELECT ime FROM igraci WHERE ime IN (${lista.map(() => "?").join(", ")})`)
    .bind(...lista)
    .all<{ ime: string }>();
  const zauzeti = new Set(r.results.map((x) => x.ime));
  const slobodan = lista.find((x) => !zauzeti.has(x));
  if (slobodan) return slobodan;
  const osnova = lista.find((x) => [...x].length <= NAJVISE - 3) ?? lista[0].split(" ").pop()!;
  return `${osnova} ${10 + Math.floor(slucajno() * 90)}`;
}
