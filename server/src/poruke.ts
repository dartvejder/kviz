// Obaveštenja u aplikaciji (zvonce): svaki push o događaju (poziv u sobu, neko je u mojoj sobi,
// zahtev za prijateljstvo, novi prijatelj, odgovor na prijavu, prijava za admina) sačuva se i ovde,
// pa ga igrač vidi i ako je push propustio ili ga isključio. Jutarnji rezultat izazova se ne čuva
// (to je podsetnik, a bio bi upis za svakog igrača svaki dan).
// Isti tag zamenjuje staru poruku (kao na telefonu): isti poziv ili ista soba je jedan red.
// Poruka je nepročitana dok je igrač ne dodirne (u listi ili push na telefonu, push nosi tag).

export const ZIVOT_PORUKE = 30 * 24 * 60 * 60 * 1000;
export const NAJVISE_PORUKA = 50;

/** Tipovi koje aplikacija ume da otvori dodirom (ostali se samo prikažu). */
export const TIPOVI = ["poziv", "soba", "zahtev", "prijatelj", "prijava", "admin", "duel", "dueli"] as const;

export interface UlazPoruke {
  naslov: string;
  tekst: string;
  podaci?: Record<string, string>;
  tag?: string;
}

export interface RedPoruke {
  tag: string;
  naslov: string;
  tekst: string;
  podaci: string;
  vreme: number;
  procitano: number;
}

/** Da li poruka ide u listu (ima tip događaja). */
export const zaListu = (p: UlazPoruke) => !!p.podaci?.tip && (TIPOVI as readonly string[]).includes(p.podaci.tip);

/** Upisi za listu: jedan red po primaocu, ili ništa ako poruka nema tip koji pripada listi. */
export function upisiPoruke(db: D1Database, ids: string[], p: UlazPoruke, sad: number): D1PreparedStatement[] {
  if (!zaListu(p)) return [];
  const tag = tagPoruke(p);
  const podaci = JSON.stringify(p.podaci ?? {});
  return ids.map((id) =>
    db
      .prepare(
        `INSERT INTO poruke (igrac_id, tag, naslov, tekst, podaci, vreme) VALUES (?, ?, ?, ?, ?, ?)
         ON CONFLICT (igrac_id, tag) DO UPDATE SET naslov = excluded.naslov, tekst = excluded.tekst,
           podaci = excluded.podaci, vreme = excluded.vreme, procitano = 0`,
      )
      .bind(id, tag, p.naslov.slice(0, 200), p.tekst.slice(0, 600), podaci, sad),
  );
}

export const tagPoruke = (p: UlazPoruke) => (p.tag ?? p.podaci?.tip ?? "").slice(0, 100);

/** Red iz baze u oblik za aplikaciju; pokvaren JSON podataka postaje prazan. */
export function zaAplikaciju(r: RedPoruke) {
  let podaci: Record<string, string> = {};
  try {
    const x = JSON.parse(r.podaci);
    if (x && typeof x === "object" && !Array.isArray(x)) podaci = x;
  } catch {}
  return { tag: r.tag, naslov: r.naslov, tekst: r.tekst, podaci, vreme: r.vreme, novo: !r.procitano };
}

/** Broj nepročitanih poruka igrača (za zvonce na početnom ekranu). */
export const SQL_NEPROCITANO = "SELECT COUNT(*) AS n FROM poruke WHERE igrac_id = ? AND vreme > ? AND procitano = 0";
