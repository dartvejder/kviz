// Jeftino brojanje zaštite (odbijeni zahtevi, App Check potvrde) za mejl sa statistikom: brojevi se
// skupljaju u memoriji instance Workera i upisuju u dnevne zbirove (tabela dogadjaji) najviše jednom u
// minuti po instanci. Tako ni napad sa milion zahteva ne pravi milion upisa u bazu.
import { danas } from "./period";

export type DogadjajZastite =
  | "zastita_429_sve"
  | "zastita_429_skupo"
  | "zastita_429_nalozi"
  | "zastita_429_bez_potvrde"
  | "potvrda_ok"
  | "potvrda_nema"
  | "potvrda_lose";

const RAZMAK = 60_000;
let brojevi = new Map<string, number>();
let poslednjiUpis = 0;

export function izbroj(ime: DogadjajZastite, platforma = "") {
  const k = `${ime}|${platforma}`;
  brojevi.set(k, (brojevi.get(k) ?? 0) + 1);
}

/** Upis skupljenih brojeva ako je prošao minut od prethodnog (poziva se kroz ctx.waitUntil). */
export async function upisiAkoTreba(db: D1Database, sad = Date.now(), odmah = false): Promise<void> {
  if (!brojevi.size || (!odmah && sad - poslednjiUpis < RAZMAK)) return;
  const zaUpis = brojevi;
  brojevi = new Map();
  poslednjiUpis = sad;
  const dan = danas(sad);
  try {
    await db.batch(
      [...zaUpis].map(([k, n]) => {
        const [ime, platforma] = k.split("|");
        return db
          .prepare(
            "INSERT INTO dogadjaji (dan, ime, platforma, broj) VALUES (?, ?, ?, ?) ON CONFLICT (dan, ime, platforma) DO UPDATE SET broj = broj + excluded.broj",
          )
          .bind(dan, ime, platforma, n);
      }),
    );
  } catch {
    // Brojevi nisu presudni: ako upis ne uspe, ne pokušava se ponovo.
  }
}

/** Samo za testove. */
export function stanjeZaTest() {
  return { brojevi, poslednjiUpis, reset: () => ((brojevi = new Map()), (poslednjiUpis = 0)) };
}
