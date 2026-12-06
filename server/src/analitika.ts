// Analitika za praćenje rasta: dnevni zbirovi događaja (bez podataka po osobi) i dani kad je igrač
// otvorio aplikaciju (za zadržavanje igrača D1/D7/D30). Isti događaji idu i u Firebase Analytics
// iz aplikacije; ovde su da bi ih jutarnji izveštaj mejlom imao i bez Firebase-a.
import { danas } from "./period";

/** Događaji koje aplikacija sme da prijavi (sve ostalo se ignoriše). */
export const DOGADJAJI_APLIKACIJE = [
  "prvo_pokretanje", // prvo otvaranje posle instalacije (novi telefon)
  "uvod_prikazan",
  "uvod_zavrsen", // došao do poslednjeg ekrana uvoda
  "uvod_preskocen",
  "uvod_prijava", // sa poslednjeg ekrana uvoda otišao na prijavu
  "profil_napravljen", // izabrao ime i avatar
  "prva_partija", // prva završena partija na ovom telefonu
  "otvoreno_linkom", // aplikacija otvorena linkom pozivnice ili duela
  "deljenje_soba",
  "deljenje_duel",
  "deljenje_izazov",
  "deljenje_licni",
  "prijava_nalogom", // Google/Apple prijava
] as const;

/** Događaji koje beleži sam server. */
export type DogadjajServera =
  | "poseta_i" // otvorena stranica pozivnice u sobu u pregledaču
  | "poseta_p" // otvoren lični link "Dodaj me u Kviz"
  | "poseta_d" // otvoren link duela
  | "instalacija_preko_poziva"; // posle instalacije aplikacija je našla poziv otvoren u pregledaču

export const PLATFORME_ANALITIKE = ["android", "ios", "web"] as const;

const platformaIli = (p: unknown) =>
  typeof p === "string" && (PLATFORME_ANALITIKE as readonly string[]).includes(p) ? p : "";

/** Upis +1 u dnevni zbir događaja. */
export function zabeleziUpit(db: D1Database, ime: string, platforma: string, sad = Date.now()) {
  return db
    .prepare(
      "INSERT INTO dogadjaji (dan, ime, platforma, broj) VALUES (?, ?, ?, 1) ON CONFLICT (dan, ime, platforma) DO UPDATE SET broj = broj + 1",
    )
    .bind(danas(sad), ime, platforma);
}

export async function zabelezi(db: D1Database, ime: DogadjajServera, platforma = "", sad = Date.now()) {
  await zabeleziUpit(db, ime, platforma, sad).run();
}

export interface TeloAnalitike {
  platforma?: unknown;
  /** Imena događaja (najviše 10 u jednom slanju). */
  dogadjaji?: unknown;
  /** Prvo otvaranje aplikacije danas na ovom telefonu: upisuje dan aktivnosti igrača. */
  dnevno?: unknown;
}

/** POST /api/analitika: upisi za jedno slanje iz aplikacije. igracId je null ako nalog još ne postoji. */
export function upisiAnalitike(
  db: D1Database,
  telo: TeloAnalitike,
  igracId: string | null,
  sad = Date.now(),
  zemlja: string | null = null,
): D1PreparedStatement[] {
  const platforma = platformaIli(telo.platforma);
  const imena = Array.isArray(telo.dogadjaji) ? telo.dogadjaji.slice(0, 10) : [];
  const upiti = imena
    .filter((x): x is string => typeof x === "string" && (DOGADJAJI_APLIKACIJE as readonly string[]).includes(x))
    .map((ime) => zabeleziUpit(db, ime, platforma, sad));
  if (telo.dnevno === true && igracId) {
    upiti.push(
      db
        .prepare("INSERT OR IGNORE INTO aktivnost (igrac_id, dan, platforma, zemlja) VALUES (?, ?, ?, ?)")
        .bind(igracId, danas(sad), platforma, zemlja),
    );
  }
  return upiti;
}

/** Zemlja iz koje dolazi zahtev (Cloudflare je određuje po IP adresi; adresa se ne čuva), npr. "RS". */
export function zemljaZahteva(req: Request): string | null {
  const z = (req as Request & { cf?: { country?: unknown } }).cf?.country;
  return typeof z === "string" && /^[A-Z]{2}$/.test(z) && z !== "XX" && z !== "T1" ? z : null;
}
