// Banka pitanja ugrađena u Worker (build/pitanja.json, pravi scripts/pitanja.mjs iz questions.js).
// Ranije su pitanja bila u D1 i svaka partija je čitala celu tabelu (~9.500 redova); sada se
// iz baze čita samo ono što zavisi od igrača: šta je već video i uspeh po pitanju (težina).
import type { Tezina } from "./igra";

/** [id, oblast, tekst, tačan, netačan, netačan, netačan] */
export type Zapis = [number, string, string, string, string, string, string];

export interface Red {
  id: number;
  oblast: string;
  tekst: string;
  tacan: string;
  netacan1: string;
  netacan2: string;
  netacan3: string;
}

/** Uspeh svih igrača po pitanju: [tačnih, ukupno]. */
export type Uspeh = Map<number, [number, number]>;

export const uRed = (z: Zapis): Red => ({
  id: z[0],
  oblast: z[1],
  tekst: z[2],
  tacan: z[3],
  netacan1: z[4],
  netacan2: z[5],
  netacan3: z[6],
});

export class Banka {
  readonly zapisi: Zapis[];
  readonly poId = new Map<number, Zapis>();
  /** Oblasti po azbučnom redu, sa brojem pitanja. */
  readonly oblasti: { oblast: string; broj: number }[];

  constructor(zapisi: Zapis[]) {
    this.zapisi = [...zapisi].sort((a, b) => a[0] - b[0]);
    const broj = new Map<string, number>();
    for (const z of this.zapisi) {
      this.poId.set(z[0], z);
      broj.set(z[1], (broj.get(z[1]) ?? 0) + 1);
    }
    // Isti redosled kao ranije ORDER BY oblast u SQLite-u (poređenje po kodu znaka).
    this.oblasti = [...broj.keys()].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0)).map((oblast) => ({ oblast, broj: broj.get(oblast)! }));
  }

  nazivi(): string[] {
    return this.oblasti.map((o) => o.oblast);
  }

  /**
   * Dnevni izazov: ista pitanja za sve tog dana. Isti redosled kao raniji SQL
   * ORDER BY ((id * 2654435761 + k) % 1000003), id, da se izazov ne promeni posle postavljanja.
   */
  izazov(k: number, broj: number, izbegni: Set<number> = new Set()): Red[] {
    const kljuc = (id: number) => (id * 2654435761 + k) % 1000003;
    return this.zapisi
      .filter((z) => !izbegni.has(z[0]))
      .map((z) => [kljuc(z[0]), z] as const)
      .sort((a, b) => a[0] - b[0] || a[1][0] - b[1][0])
      .slice(0, broj)
      .map(([, z]) => uRed(z));
  }

  /**
   * Nasumična pitanja iz izabranih oblasti (prazno = sve). Redom: neviđena te težine, pa
   * neviđena bilo koje težine, pa bilo koja (ponavljanje je bolje od prekida). Sumnjiva pitanja
   * ([izbegni]: prijavljena ili skoro niko ne zna) dolaze samo kad drugih nema.
   */
  izaberi(
    oblasti: string[],
    broj: number,
    tezina: Tezina,
    vidjeno: Set<number>,
    uspeh: Uspeh,
    rnd = Math.random,
    izbegni: Set<number> = new Set(),
  ): Red[] {
    const dozvoljene = new Set(oblasti);
    const kandidati = oblasti.length ? this.zapisi.filter((z) => dozvoljene.has(z[1])) : this.zapisi;
    const pokusaji: ((z: Zapis) => boolean)[] = [
      ...(tezina !== "sve"
        ? [(z: Zapis) => !vidjeno.has(z[0]) && !izbegni.has(z[0]) && jeTezine(uspeh.get(z[0]), tezina)]
        : []),
      (z: Zapis) => !vidjeno.has(z[0]) && !izbegni.has(z[0]),
      (z: Zapis) => !vidjeno.has(z[0]),
      (z: Zapis) => !izbegni.has(z[0]),
      () => true,
    ];
    const izabrana: Red[] = [];
    const vec = new Set<number>();
    for (const uslov of pokusaji) {
      for (const z of uzorak(kandidati.filter((z) => !vec.has(z[0]) && uslov(z)), broj - izabrana.length, rnd)) {
        vec.add(z[0]);
        izabrana.push(uRed(z));
      }
      if (izabrana.length >= broj) break;
    }
    return izabrana;
  }
}

/**
 * Težina po uspehu svih igrača. Dok pitanje nema bar 5 odgovora, smatra se srednjim
 * (isto pravilo kao ranije uslovTezine u SQL-u).
 */
export function jeTezine(u: [number, number] | undefined, t: Tezina): boolean {
  if (t === "sve") return true;
  const poznato = !!u && u[1] >= 5;
  const uspeh = poznato ? u![0] / u![1] : 0;
  if (t === "lako") return poznato && uspeh >= 0.7;
  if (t === "tesko") return poznato && uspeh < 0.4;
  return !(poznato && (uspeh >= 0.7 || uspeh < 0.4));
}

/** n nasumičnih elemenata bez ponavljanja (delimično Fisher–Yates mešanje). */
export function uzorak<T>(niz: T[], n: number, rnd = Math.random): T[] {
  const a = niz.slice();
  const m = Math.min(Math.max(n, 0), a.length);
  for (let i = 0; i < m; i++) {
    const j = i + Math.floor(rnd() * (a.length - i));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a.slice(0, m);
}
