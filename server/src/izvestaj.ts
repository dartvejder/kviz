// Statistika Kviza mejlom vlasniku: dnevna (svako jutro), nedeljna (ponedeljkom) i mesečna (1. u mesecu).
// Šalje se besplatno preko Cloudflare Email Routing-a (binding MEJL) na potvrđenu adresu IZVESTAJ_ZA,
// koja je tajna u Cloudflare-u (ne u repou).
// Svi upiti idu preko indeksa (rezultati_kraj, izazov po danu) ili po malim tabelama, da se štede D1 čitanja.
import { danas, pocetakPerioda } from "./period";

export interface IzvestajEnv {
  DB: D1Database;
  /** Slanje mejla (Cloudflare Email Routing). Ide samo na adrese potvrđene u Email Routing-u. */
  MEJL?: SendEmail;
  /** Kome ide izveštaj (tajna, mejl vlasnika; više adresa zarezom). Bez nje se izveštaj ne šalje. */
  IZVESTAJ_ZA?: string;
  /** Opciono: Cloudflare API token sa "Account Analytics: Read", za potrošnju D1 i Worker-a. */
  CF_ANALITIKA?: string;
}

export type Vrsta = "dnevni" | "nedeljni" | "mesecni";

const DAN = 24 * 60 * 60 * 1000;
const NALOG = "1787c5e5402c2c9bb99cfc08b5d52df7";
const D1_BAZA = "65ecc81b-b948-4470-aaf7-529bebf0a11e";

/** Dan "YYYY-MM-DD" pomeren za n dana. */
export function pomeriDan(dan: string, n: number): string {
  const [g, m, d] = dan.split("-").map(Number);
  return new Date(Date.UTC(g, m - 1, d + n)).toISOString().slice(0, 10);
}

/** Ponoć datog beogradskog dana, u ms. */
export function ponoc(dan: string): number {
  const [g, m, d] = dan.split("-").map(Number);
  return pocetakPerioda("dan", Date.UTC(g, m - 1, d, 12));
}

export interface Period {
  /** Prvi dan (uključen) i dan posle poslednjeg (isključen), po beogradskom vremenu. */
  od: string;
  do: string;
}

/** Period o kome se izveštava i prethodni period (za poređenje), računato u trenutku slanja. */
export function periodi(vrsta: Vrsta, sad = Date.now()): { sada: Period; pre: Period } {
  const dan = danas(sad);
  if (vrsta === "dnevni") {
    const od = pomeriDan(dan, -1);
    return { sada: { od, do: dan }, pre: { od: pomeriDan(od, -1), do: od } };
  }
  if (vrsta === "nedeljni") {
    const [g, m, d] = dan.split("-").map(Number);
    const ponedeljak = pomeriDan(dan, -((new Date(Date.UTC(g, m - 1, d)).getUTCDay() + 6) % 7));
    const od = pomeriDan(ponedeljak, -7);
    return { sada: { od, do: ponedeljak }, pre: { od: pomeriDan(od, -7), do: od } };
  }
  const prviOvog = dan.slice(0, 8) + "01";
  const prviProslog = (d: string) => {
    const [g, m] = d.split("-").map(Number);
    return new Date(Date.UTC(g, m - 2, 1)).toISOString().slice(0, 10);
  };
  const od = prviProslog(prviOvog);
  return { sada: { od, do: prviOvog }, pre: { od: prviProslog(od), do: od } };
}

/** Da li je danas (u 8:00) dan za ovu vrstu izveštaja. */
export function vrsteZaDanas(sad = Date.now()): Vrsta[] {
  const dan = danas(sad);
  const [g, m, d] = dan.split("-").map(Number);
  const v: Vrsta[] = ["dnevni"];
  if (new Date(Date.UTC(g, m - 1, d)).getUTCDay() === 1) v.push("nedeljni");
  if (d === 1) v.push("mesecni");
  return v;
}

/** Osnovni brojevi za period (računaju se i za prethodni period, radi poređenja). */
export interface Osnovno {
  aktivnih: number;
  novih: number;
  novihIgralo: number;
  partija: number;
  zajedno: number;
  solo: number;
  nasumicnih: number;
  ucesca: number;
  pitanja: number;
  izazovUcesca: number;
}

const BEZ_ROBOTA = "igrac_id NOT IN (SELECT igrac_id FROM roboti)";

async function osnovno(db: D1Database, p: Period): Promise<Osnovno> {
  const od = ponoc(p.od);
  const doo = ponoc(p.do);
  const poslednji = pomeriDan(p.do, -1);
  const [aktivni, novi, partije, izazov] = await db.batch([
    db
      .prepare(
        `SELECT COUNT(*) AS n FROM (
           SELECT igrac_id FROM rezultati WHERE kraj >= ?1 AND kraj < ?2 AND ${BEZ_ROBOTA}
           UNION SELECT igrac_id FROM izazov WHERE dan >= ?3 AND dan <= ?4 AND ${BEZ_ROBOTA})`,
      )
      .bind(od, doo, p.od, poslednji),
    db
      .prepare(
        `SELECT COUNT(*) AS n,
                COALESCE(SUM(EXISTS (SELECT 1 FROM rezultati r WHERE r.igrac_id = i.id)
                          OR EXISTS (SELECT 1 FROM izazov z WHERE z.igrac_id = i.id)), 0) AS igralo
         FROM igraci i WHERE napravljen >= ?1 AND napravljen < ?2 AND id NOT IN (SELECT igrac_id FROM roboti)`,
      )
      .bind(od, doo),
    db
      .prepare(
        `SELECT COUNT(*) AS partija, COALESCE(SUM(r.igraca >= 2), 0) AS zajedno, COALESCE(SUM(r.igraca = 1), 0) AS solo,
                COALESCE(SUM(n.igra_id IS NOT NULL), 0) AS nasumicnih, COALESCE(SUM(r.igraca), 0) AS ucesca,
                COALESCE(SUM(r.igraca * g.broj_pitanja), 0) AS pitanja
         FROM (SELECT igra_id, COUNT(*) AS igraca FROM rezultati WHERE kraj >= ?1 AND kraj < ?2 AND ${BEZ_ROBOTA} GROUP BY igra_id) r
         LEFT JOIN nasumicne_igre n ON n.igra_id = r.igra_id
         LEFT JOIN igre g ON g.id = r.igra_id`,
      )
      .bind(od, doo),
    db.prepare(`SELECT COUNT(*) AS n FROM izazov WHERE dan >= ?1 AND dan <= ?2 AND ${BEZ_ROBOTA}`).bind(p.od, poslednji),
  ]);
  const red = <T>(r: D1Result) => (r.results[0] ?? {}) as T;
  const a = red<{ n: number }>(aktivni);
  const nv = red<{ n: number; igralo: number }>(novi);
  const pr = red<Omit<Osnovno, "aktivnih" | "novih" | "novihIgralo" | "izazovUcesca">>(partije);
  return {
    aktivnih: a.n ?? 0,
    novih: nv.n ?? 0,
    novihIgralo: nv.igralo ?? 0,
    partija: pr.partija ?? 0,
    zajedno: pr.zajedno ?? 0,
    solo: pr.solo ?? 0,
    nasumicnih: pr.nasumicnih ?? 0,
    ucesca: pr.ucesca ?? 0,
    pitanja: pr.pitanja ?? 0,
    izazovUcesca: red<{ n: number }>(izazov).n ?? 0,
  };
}

export interface Detalji {
  ukupnoIgraca: number;
  izazov: { igraca: number; prosek: number | null; najbolji: { ime: string; poeni: number } | null };
  top: { ime: string; poeni: number; partija: number }[];
  prijave: { provajder: string; novih: number; ukupno: number }[];
  drustvo: { prijateljstva: number; zahtevi: number; prihvaceno: number };
  moderacija: { igraci: number; pitanja: number; imena: number; zabrane: number };
  znacke: number;
  platforme: { platforma: string; aktivnih: number; uredjaja: number }[];
  /** Dnevni: partije po satu; nedeljni/mesečni: aktivni i partije po danu. */
  raspored: { kljuc: string; partija: number; aktivnih: number }[];
  /** Koliko aktivnih iz prethodnog perioda je igralo i u ovom. */
  vratilo: { bilo: number; vratilo: number };
  /** Samo mesečni: najigranije oblasti od početka. */
  oblasti: { oblast: string; ukupno: number; tacnih: number }[];
}

async function detalji(db: D1Database, vrsta: Vrsta, p: Period, pre: Period): Promise<Detalji> {
  const od = ponoc(p.od);
  const doo = ponoc(p.do);
  const poslednji = pomeriDan(p.do, -1);
  // Razlika Beograd − UTC na početku perioda (za grupisanje po satu/danu u SQL-u).
  const [g, m, dd] = p.od.split("-").map(Number);
  const pomakSati = Math.round((Date.UTC(g, m - 1, dd) - od) / 3600000);
  const aktivniU = (a: string, b: string, d1: string, d2: string) =>
    `SELECT igrac_id FROM rezultati WHERE kraj >= ${a} AND kraj < ${b} AND ${BEZ_ROBOTA}
     UNION SELECT igrac_id FROM izazov WHERE dan >= ${d1} AND dan <= ${d2} AND ${BEZ_ROBOTA}`;
  const rasporedSql =
    vrsta === "dnevni"
      ? `SELECT strftime('%H', kraj / 1000, 'unixepoch', '${pomakSati >= 0 ? "+" : ""}${pomakSati} hours') AS kljuc,
                COUNT(DISTINCT igra_id) AS partija, COUNT(DISTINCT igrac_id) AS aktivnih
         FROM rezultati WHERE kraj >= ?1 AND kraj < ?2 AND ${BEZ_ROBOTA} GROUP BY kljuc ORDER BY kljuc`
      : `SELECT kljuc, SUM(partija) AS partija, COUNT(DISTINCT igrac_id) AS aktivnih FROM (
           SELECT strftime('%Y-%m-%d', kraj / 1000, 'unixepoch', '${pomakSati >= 0 ? "+" : ""}${pomakSati} hours') AS kljuc,
                  igrac_id, 0 AS partija FROM rezultati WHERE kraj >= ?1 AND kraj < ?2 AND ${BEZ_ROBOTA}
           UNION ALL SELECT dan, igrac_id, 0 FROM izazov WHERE dan >= ?3 AND dan <= ?4 AND ${BEZ_ROBOTA}
           UNION ALL SELECT strftime('%Y-%m-%d', MIN(kraj) / 1000, 'unixepoch', '${pomakSati >= 0 ? "+" : ""}${pomakSati} hours'),
                  NULL, 1 FROM rezultati WHERE kraj >= ?1 AND kraj < ?2 AND ${BEZ_ROBOTA} GROUP BY igra_id
         ) GROUP BY kljuc ORDER BY kljuc`;
  const upiti = [
    db.prepare(`SELECT COUNT(*) AS n FROM igraci WHERE id NOT IN (SELECT igrac_id FROM roboti)`),
    db
      .prepare(
        `SELECT COUNT(DISTINCT igrac_id) AS igraca, AVG(poeni) AS prosek FROM izazov WHERE dan >= ?1 AND dan <= ?2 AND ${BEZ_ROBOTA}`,
      )
      .bind(p.od, poslednji),
    db
      .prepare(
        `SELECT i.ime, z.poeni FROM izazov z JOIN igraci i ON i.id = z.igrac_id
         WHERE z.dan >= ?1 AND z.dan <= ?2 AND z.${BEZ_ROBOTA} ORDER BY z.poeni DESC, z.kraj LIMIT 1`,
      )
      .bind(p.od, poslednji),
    db
      .prepare(
        `SELECT i.ime, SUM(r.poeni) AS poeni, COUNT(*) AS partija FROM rezultati r JOIN igraci i ON i.id = r.igrac_id
         WHERE r.kraj >= ?1 AND r.kraj < ?2 AND r.${BEZ_ROBOTA} GROUP BY r.igrac_id ORDER BY poeni DESC LIMIT 5`,
      )
      .bind(od, doo),
    db
      .prepare(
        `SELECT provajder, COALESCE(SUM(povezan >= ?1 AND povezan < ?2), 0) AS novih, COUNT(*) AS ukupno FROM veze_naloga GROUP BY provajder`,
      )
      .bind(od, doo),
    db
      .prepare(
        `SELECT (SELECT COUNT(*) FROM prijateljstva WHERE vreme >= ?1 AND vreme < ?2) AS prijateljstva,
                (SELECT COUNT(*) FROM zahtevi WHERE vreme >= ?1 AND vreme < ?2) AS zahtevi,
                (SELECT COUNT(*) FROM zahtevi WHERE vreme >= ?1 AND vreme < ?2 AND stanje = 1) AS prihvaceno,
                (SELECT COUNT(*) FROM prijave_igraca WHERE vreme >= ?1 AND vreme < ?2) AS igraci,
                (SELECT COUNT(*) FROM prijave WHERE vreme >= ?1 AND vreme < ?2) AS pitanja,
                (SELECT COUNT(*) FROM preimenovanja WHERE vreme >= ?1 AND vreme < ?2) AS imena,
                (SELECT COUNT(*) FROM zabrane WHERE vreme >= ?1 AND vreme < ?2) AS zabrane,
                (SELECT COUNT(*) FROM znacke WHERE vreme >= ?1 AND vreme < ?2) AS znacke`,
      )
      .bind(od, doo),
    db
      .prepare(
        `SELECT k.platforma, COUNT(DISTINCT CASE WHEN a.igrac_id IS NOT NULL THEN k.igrac_id END) AS aktivnih, COUNT(*) AS uredjaja
         FROM push_kljucevi k LEFT JOIN (${aktivniU("?1", "?2", "?3", "?4")}) a ON a.igrac_id = k.igrac_id
         GROUP BY k.platforma ORDER BY uredjaja DESC, k.platforma`,
      )
      .bind(od, doo, p.od, poslednji),
    vrsta === "dnevni" ? db.prepare(rasporedSql).bind(od, doo) : db.prepare(rasporedSql).bind(od, doo, p.od, poslednji),
    db
      .prepare(
        `SELECT COUNT(*) AS bilo, COALESCE(SUM(igrac_id IN (${aktivniU("?1", "?2", "?3", "?4")})), 0) AS vratilo
         FROM (${aktivniU("?5", "?6", "?7", "?8")})`,
      )
      .bind(od, doo, p.od, poslednji, ponoc(pre.od), ponoc(pre.do), pre.od, pomeriDan(pre.do, -1)),
  ];
  if (vrsta === "mesecni") {
    upiti.push(
      db.prepare(
        `SELECT oblast, SUM(ukupno) AS ukupno, SUM(tacnih) AS tacnih FROM statistika GROUP BY oblast ORDER BY ukupno DESC LIMIT 10`,
      ),
    );
  }
  const r = await db.batch(upiti);
  const svi = <T>(i: number) => (r[i]?.results ?? []) as T[];
  const prvi = <T>(i: number) => (svi<T>(i)[0] ?? {}) as T;
  const izazov = prvi<{ igraca: number; prosek: number | null }>(1);
  const naj = svi<{ ime: string; poeni: number }>(2)[0] ?? null;
  const d = prvi<Record<string, number>>(5);
  return {
    ukupnoIgraca: prvi<{ n: number }>(0).n ?? 0,
    izazov: { igraca: izazov.igraca ?? 0, prosek: izazov.prosek ?? null, najbolji: naj },
    top: svi(3),
    prijave: svi(4),
    drustvo: { prijateljstva: d.prijateljstva ?? 0, zahtevi: d.zahtevi ?? 0, prihvaceno: d.prihvaceno ?? 0 },
    moderacija: { igraci: d.igraci ?? 0, pitanja: d.pitanja ?? 0, imena: d.imena ?? 0, zabrane: d.zabrane ?? 0 },
    znacke: d.znacke ?? 0,
    platforme: svi(6),
    raspored: svi(7),
    vratilo: prvi<{ bilo: number; vratilo: number }>(8),
    oblasti: vrsta === "mesecni" ? svi(9) : [],
  };
}

export interface Potrosnja {
  dana: number;
  d1Citanja: number;
  d1Upisa: number;
  d1Upita: number;
  zahteva: number;
  najviseCitanja: { dan: string; n: number } | null;
  najviseUpisa: { dan: string; n: number } | null;
}

/** Potrošnja D1 i Worker-a iz Cloudflare analitike (samo ako postoji CF_ANALITIKA token). */
async function potrosnja(env: IzvestajEnv, p: Period): Promise<Potrosnja | null> {
  if (!env.CF_ANALITIKA) return null;
  const poslednji = pomeriDan(p.do, -1);
  const upit = `query($nalog: string!, $od: Date!, $do: Date!, $baza: string!) {
    viewer { accounts(filter: { accountTag: $nalog }) {
      d1: d1AnalyticsAdaptiveGroups(limit: 100, filter: { date_geq: $od, date_leq: $do, databaseId: $baza }) {
        sum { readQueries writeQueries rowsRead rowsWritten } dimensions { date }
      }
      w: workersInvocationsAdaptive(limit: 100, filter: { date_geq: $od, date_leq: $do, scriptName: "kviz-server" }) {
        sum { requests } dimensions { date }
      }
    } }
  }`;
  try {
    const odg = await fetch("https://api.cloudflare.com/client/v4/graphql", {
      method: "POST",
      headers: { authorization: `Bearer ${env.CF_ANALITIKA}`, "content-type": "application/json" },
      body: JSON.stringify({ query: upit, variables: { nalog: NALOG, od: p.od, do: poslednji, baza: D1_BAZA } }),
    });
    const j = (await odg.json()) as {
      data?: { viewer: { accounts: { d1: { sum: Record<string, number>; dimensions: { date: string } }[]; w: { sum: { requests: number } }[] }[] } };
    };
    const n = j.data?.viewer.accounts[0];
    if (!n) return null;
    const poDanu = new Map<string, { c: number; u: number }>();
    let citanja = 0, upisa = 0, upita = 0;
    for (const g of n.d1) {
      citanja += g.sum.rowsRead;
      upisa += g.sum.rowsWritten;
      upita += g.sum.readQueries + g.sum.writeQueries;
      const x = poDanu.get(g.dimensions.date) ?? { c: 0, u: 0 };
      x.c += g.sum.rowsRead;
      x.u += g.sum.rowsWritten;
      poDanu.set(g.dimensions.date, x);
    }
    const dani = [...poDanu.entries()];
    const max = (k: "c" | "u") =>
      dani.length ? dani.reduce((a, b) => (b[1][k] > a[1][k] ? b : a)) : null;
    const mc = max("c"), mu = max("u");
    return {
      dana: Math.max(1, Math.round((ponoc(p.do) - ponoc(p.od)) / DAN)),
      d1Citanja: citanja,
      d1Upisa: upisa,
      d1Upita: upita,
      zahteva: n.w.reduce((a, g) => a + g.sum.requests, 0),
      najviseCitanja: mc ? { dan: mc[0], n: mc[1].c } : null,
      najviseUpisa: mu ? { dan: mu[0], n: mu[1].u } : null,
    };
  } catch {
    return null;
  }
}

/** Rast: događaji iz aplikacije i servera (dnevni zbirovi) i zadržavanje novih igrača. */
export interface Rast {
  /** Igrača koji su otvorili aplikaciju bar jednom u periodu (verzije sa analitikom). */
  otvorili: number;
  dogadjaji: Record<string, number>;
  /** Od igrača napravljenih k dana pre nekog dana perioda, koliko je bilo aktivno tog dana. */
  zadrzavanje: { k: number; novih: number; vratilo: number }[];
  /** Novi nalozi i aktivni igrači po zemlji (najviše 10 zemalja; "" = nepoznato). */
  zemlje: { zemlja: string; novih: number; aktivnih: number }[];
}

export const DANI_ZADRZAVANJA = [1, 7, 30];

async function rast(db: D1Database, p: Period): Promise<Rast> {
  const poslednji = pomeriDan(p.do, -1);
  const upiti: D1PreparedStatement[] = [
    db
      .prepare(`SELECT COUNT(DISTINCT igrac_id) AS n FROM aktivnost WHERE dan >= ?1 AND dan < ?2 AND ${BEZ_ROBOTA}`)
      .bind(p.od, p.do),
    db.prepare("SELECT ime, SUM(broj) AS n FROM dogadjaji WHERE dan >= ?1 AND dan < ?2 GROUP BY ime").bind(p.od, p.do),
  ];
  for (const k of DANI_ZADRZAVANJA) {
    const a = ponoc(pomeriDan(p.od, -k));
    const b = ponoc(pomeriDan(p.do, -k));
    const kohorta = "SELECT id FROM igraci WHERE napravljen >= ?1 AND napravljen < ?2 AND id NOT IN (SELECT igrac_id FROM roboti)";
    upiti.push(db.prepare(`SELECT id, napravljen FROM igraci WHERE id IN (${kohorta})`).bind(a, b));
    upiti.push(
      db
        .prepare(
          `SELECT igrac_id, dan, NULL AS kraj FROM aktivnost WHERE dan >= ?3 AND dan < ?4 AND igrac_id IN (${kohorta})
           UNION ALL SELECT igrac_id, dan, NULL FROM izazov WHERE dan >= ?3 AND dan <= ?5 AND igrac_id IN (${kohorta})
           UNION ALL SELECT igrac_id, NULL, kraj FROM rezultati WHERE kraj >= ?6 AND kraj < ?7 AND igrac_id IN (${kohorta})`,
        )
        .bind(a, b, p.od, p.do, poslednji, ponoc(p.od), ponoc(p.do)),
    );
  }
  const nZ = upiti.length;
  upiti.push(
    db
      .prepare(
        `SELECT COALESCE(zemlja, '') AS zemlja, COUNT(*) AS n FROM igraci
         WHERE napravljen >= ?1 AND napravljen < ?2 AND id NOT IN (SELECT igrac_id FROM roboti) GROUP BY 1`,
      )
      .bind(ponoc(p.od), ponoc(p.do)),
    db
      .prepare(
        `SELECT zemlja, COUNT(*) AS n FROM (
           SELECT igrac_id, COALESCE(MAX(zemlja), '') AS zemlja FROM aktivnost
           WHERE dan >= ?1 AND dan < ?2 AND ${BEZ_ROBOTA} GROUP BY igrac_id
         ) GROUP BY zemlja`,
      )
      .bind(p.od, p.do),
  );
  const r = await db.batch(upiti);
  const svi = <T>(i: number) => (r[i]?.results ?? []) as T[];
  const poZemlji = new Map<string, { zemlja: string; novih: number; aktivnih: number }>();
  const z = (k: string) => poZemlji.get(k) ?? poZemlji.set(k, { zemlja: k, novih: 0, aktivnih: 0 }).get(k)!;
  for (const x of svi<{ zemlja: string; n: number }>(nZ)) z(x.zemlja).novih += x.n;
  for (const x of svi<{ zemlja: string; n: number }>(nZ + 1)) z(x.zemlja).aktivnih += x.n;
  const zemlje = [...poZemlji.values()]
    .sort((a, b) => b.aktivnih + b.novih - (a.aktivnih + a.novih) || a.zemlja.localeCompare(b.zemlja))
    .slice(0, 10);
  const dogadjaji: Record<string, number> = {};
  for (const x of svi<{ ime: string; n: number }>(1)) dogadjaji[x.ime] = x.n;
  const zadrzavanje = DANI_ZADRZAVANJA.map((k, j) => {
    const novi = svi<{ id: string; napravljen: number }>(2 + 2 * j);
    const aktivni = new Set(
      svi<{ igrac_id: string; dan: string | null; kraj: number | null }>(3 + 2 * j).map(
        (x) => `${x.igrac_id}|${x.dan ?? danas(x.kraj ?? 0)}`,
      ),
    );
    const vratilo = novi.filter((n) => aktivni.has(`${n.id}|${pomeriDan(danas(n.napravljen), k)}`)).length;
    return { k, novih: novi.length, vratilo };
  });
  return { otvorili: (svi<{ n: number }>(0)[0]?.n as number) ?? 0, dogadjaji, zadrzavanje, zemlje };
}

/** Jedno javno ime (PR #107) i nacrtani avatari (PR #108): ko je već prešao na novu aplikaciju. */
export interface ImenaIAvatari {
  ukupno: number;
  imena: number;
  slika: number;
  /** Ko je potvrdio javno ime u periodu (najviše 50). */
  lista: { ime: string; avatar: string; potvrdjeno: number; napravljen: number; verzija: string | null; zemlja: string | null }[];
}

async function imenaIAvatari(db: D1Database, p: Period): Promise<ImenaIAvatari> {
  const [zbir, lista] = await db.batch([
    db.prepare(
      `SELECT (SELECT COUNT(*) FROM igraci WHERE id NOT IN (SELECT igrac_id FROM roboti)) AS ukupno,
              (SELECT COUNT(*) FROM imena WHERE ${BEZ_ROBOTA}) AS imena,
              (SELECT COUNT(*) FROM igraci WHERE avatar LIKE '%.%' AND id NOT IN (SELECT igrac_id FROM roboti)) AS slika`,
    ),
    db
      .prepare(
        `SELECT i.ime, i.avatar, m.potvrdjeno, i.napravljen, i.zemlja,
                (SELECT r.platforma || ' ' || r.build FROM rezultati r
                 WHERE r.igrac_id = i.id AND r.build IS NOT NULL ORDER BY r.kraj DESC LIMIT 1) AS verzija
         FROM imena m JOIN igraci i ON i.id = m.igrac_id
         WHERE m.potvrdjeno >= ?1 AND m.potvrdjeno < ?2 AND m.${BEZ_ROBOTA}
         ORDER BY m.potvrdjeno LIMIT 50`,
      )
      .bind(ponoc(p.od), ponoc(p.do)),
  ]);
  const z = (zbir.results[0] ?? {}) as { ukupno?: number; imena?: number; slika?: number };
  return { ukupno: z.ukupno ?? 0, imena: z.imena ?? 0, slika: z.slika ?? 0, lista: (lista.results ?? []) as ImenaIAvatari["lista"] };
}

/** "dinosaurus.6" -> "dinosaurus", stari emoji -> "stari emoji". */
export function opisAvatara(a: string): string {
  return a.includes(".") ? a.split(".")[0] : "stari emoji";
}

// ---------- Mejl ----------

const NASLOV: Record<Vrsta, string> = { dnevni: "Dnevna", nedeljni: "Nedeljna", mesecni: "Mesečna" };
const MESECI = ["januar", "februar", "mart", "april", "maj", "jun", "jul", "avgust", "septembar", "oktobar", "novembar", "decembar"];
const DANI = ["ned", "pon", "uto", "sre", "čet", "pet", "sub"];

const lep = (dan: string) => {
  const [g, m, d] = dan.split("-").map(Number);
  return `${d}. ${m}. ${g}.`;
};

const kratko = (dan: string) => {
  const [, m, d] = dan.split("-").map(Number);
  return `${d}. ${m}.`;
};

export function opisPerioda(vrsta: Vrsta, p: Period): string {
  if (vrsta === "dnevni") {
    const [g, m, d] = p.od.split("-").map(Number);
    return `${DANI[new Date(Date.UTC(g, m - 1, d)).getUTCDay()]}, ${lep(p.od)}`;
  }
  if (vrsta === "nedeljni") return `${lep(p.od)} – ${lep(pomeriDan(p.do, -1))}`;
  const [g, m] = p.od.split("-").map(Number);
  return `${MESECI[m - 1]} ${g}.`;
}

/** "1 partija", "3 partije", "5 partija". */
export function partijaRec(n: number): string {
  const d = n % 10, s = n % 100;
  return `${n} ${d >= 2 && d <= 4 && (s < 12 || s > 14) ? "partije" : "partija"}`;
}

const broj = (n: number) => Math.round(n).toLocaleString("sr-Latn-RS");
const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);

/** Promena u odnosu na prethodni period, npr. "+3 (+25%)". */
export function promena(sada: number, pre: number): string {
  const r = sada - pre;
  if (r === 0) return "isto";
  const znak = r > 0 ? "+" : "−";
  const pct = pre > 0 ? ` (${znak}${Math.round((Math.abs(r) / pre) * 100)}%)` : "";
  return `${znak}${broj(Math.abs(r))}${pct}`;
}

/** "RS" -> "Srbija" (ako runtime zna imena zemalja), "" -> "Nepoznato". */
export function imeZemlje(kod: string): string {
  if (!kod) return "Nepoznato";
  try {
    const ime = new Intl.DisplayNames(["sr-Latn"], { type: "region" }).of(kod);
    return ime && ime !== kod ? `${ime} (${kod})` : kod;
  } catch {
    return kod;
  }
}

export interface Izvestaj {
  vrsta: Vrsta;
  period: Period;
  sada: Osnovno;
  pre: Osnovno;
  detalji: Detalji;
  potrosnja: Potrosnja | null;
  rast: Rast;
  rastPre: Rast;
  imena: ImenaIAvatari;
}

export async function napraviIzvestaj(env: IzvestajEnv, vrsta: Vrsta, sad = Date.now()): Promise<Izvestaj> {
  const { sada, pre } = periodi(vrsta, sad);
  const [o1, o2, det, pot, r1, r2, im] = await Promise.all([
    osnovno(env.DB, sada),
    osnovno(env.DB, pre),
    detalji(env.DB, vrsta, sada, pre),
    potrosnja(env, sada),
    rast(env.DB, sada),
    rast(env.DB, pre),
    imenaIAvatari(env.DB, sada),
  ]);
  return { vrsta, period: sada, sada: o1, pre: o2, detalji: det, potrosnja: pot, rast: r1, rastPre: r2, imena: im };
}

/** HTML i običan tekst mejla. */
export function sastaviMejl(iz: Izvestaj): { naslov: string; html: string; tekst: string } {
  const { vrsta, sada: s, pre: p, detalji: d, potrosnja: pot } = iz;
  const opis = opisPerioda(vrsta, iz.period);
  const naslov = `Kviz: ${NASLOV[vrsta].toLowerCase()} statistika (${opis})`;
  const prethodni = vrsta === "dnevni" ? "dan pre" : vrsta === "nedeljni" ? "nedelju pre" : "mesec pre";

  type Red = [string, string, string?];
  const sekcije: { naslov: string; redovi: Red[]; napomena?: string }[] = [];
  const r = (ime: string, sada: number, pre?: number): Red => [ime, broj(sada), pre === undefined ? undefined : promena(sada, pre)];

  sekcije.push({
    naslov: "Igrači",
    redovi: [
      r("Aktivnih igrača", s.aktivnih, p.aktivnih),
      r("Novih naloga", s.novih, p.novih),
      ["Od novih je odigralo bar nešto", `${broj(s.novihIgralo)} od ${broj(s.novih)}`],
      [
        `Vratilo se iz perioda pre`,
        d.vratilo.bilo ? `${broj(d.vratilo.vratilo)} od ${broj(d.vratilo.bilo)} (${Math.round((d.vratilo.vratilo / d.vratilo.bilo) * 100)}%)` : "—",
      ],
      ["Ukupno naloga", broj(d.ukupnoIgraca)],
    ],
  });

  const im = iz.imena;
  const vremeBg = (ms: number) => {
    const od = ms - ponoc(danas(ms));
    const h = Math.floor(od / 3600000), mi = Math.floor((od % 3600000) / 60000);
    return `${kratko(danas(ms))} ${String(h).padStart(2, "0")}:${String(mi).padStart(2, "0")}`;
  };
  sekcije.push({
    naslov: "Novo ime i avatar",
    redovi: [
      ["Novo ime (potvrdili javno ime)", `${broj(im.imena)} od ${broj(im.ukupno)}`],
      ["Nova slika (nacrtani avatar)", `${broj(im.slika)} od ${broj(im.ukupno)}`],
      ...im.lista.map((x): Red => [
        `${esc(x.ime)}${x.napravljen >= ponoc(iz.period.od) ? " (novi nalog)" : ""}`,
        `${esc(opisAvatara(x.avatar))}, ${vremeBg(x.potvrdjeno)}`,
        [x.verzija ? esc(x.verzija.replace("android", "Android").replace("ios", "iPhone")) : "još nije igrao", x.zemlja ? esc(x.zemlja) : ""]
          .filter(Boolean)
          .join(", "),
      ]),
    ],
    napomena: im.lista.length
      ? "Spisak: ko je potvrdio ime u ovom periodu (avatar, vreme, verzija iz poslednje partije, zemlja). Novi nalozi iz SAD bez partija su obično Google-ovi uređaji za pregled."
      : undefined,
  });

  const g = iz.rast.dogadjaji;
  const gp = iz.rastPre.dogadjaji;
  const n = (x: Record<string, number>, ...imena: string[]) => imena.reduce((a, i) => a + (x[i] ?? 0), 0);
  const odDo = (a: number, b: number) => (b ? `${broj(a)} od ${broj(b)} (${Math.round((a / b) * 100)}%)` : "—");
  const ZADRZAVANJE: Record<number, string> = { 1: "Vratilo se sutradan (D1)", 7: "Vratilo se posle 7 dana (D7)", 30: "Vratilo se posle 30 dana (D30)" };
  sekcije.push({
    naslov: "Rast i zadržavanje",
    redovi: [
      r("Otvorili aplikaciju (igrača)", iz.rast.otvorili, iz.rastPre.otvorili),
      r("Prvo pokretanje na novom telefonu", n(g, "prvo_pokretanje"), n(gp, "prvo_pokretanje")),
      ["Uvod: do kraja / preskočen", `${broj(n(g, "uvod_zavrsen"))} / ${broj(n(g, "uvod_preskocen"))}`, `prikazan ${broj(n(g, "uvod_prikazan"))}`],
      ["Prijava iz uvoda", broj(n(g, "uvod_prijava"))],
      r("Napravili profil (ime i avatar)", n(g, "profil_napravljen"), n(gp, "profil_napravljen")),
      r("Prva partija na telefonu", n(g, "prva_partija"), n(gp, "prva_partija")),
      ...iz.rast.zadrzavanje.map((z): Red => [ZADRZAVANJE[z.k] ?? `D${z.k}`, odDo(z.vratilo, z.novih)]),
    ],
    napomena:
      "Zadržavanje: od novih naloga napravljenih k dana pre nekog dana perioda, koliko je tog dana otvorilo aplikaciju ili igralo. Ekrane, trajanje sesija i uređaje vidiš u Firebase konzoli (Analytics).",
  });

  if (iz.rast.zemlje.length) {
    sekcije.push({
      naslov: "Zemlje",
      redovi: iz.rast.zemlje.map((x): Red => [esc(imeZemlje(x.zemlja)), `${broj(x.aktivnih)} aktivnih`, `${broj(x.novih)} novih`]),
      napomena: "Zemlja po IP adresi (Cloudflare). Aktivni se broje od verzije aplikacije sa analitikom; nalozi napravljeni pre 6. 12. 2026. nemaju zemlju.",
    });
  }

  sekcije.push({
    naslov: "Pozivi i deljenje",
    redovi: [
      r("Podeljenih linkova", n(g, "deljenje_soba", "deljenje_duel", "deljenje_izazov", "deljenje_licni"), n(gp, "deljenje_soba", "deljenje_duel", "deljenje_izazov", "deljenje_licni")),
      ["Od toga soba / duel / izazov / lični", [n(g, "deljenje_soba"), n(g, "deljenje_duel"), n(g, "deljenje_izazov"), n(g, "deljenje_licni")].map(broj).join(" / ")],
      r("Otvorenih linkova u pregledaču", n(g, "poseta_i", "poseta_p", "poseta_d"), n(gp, "poseta_i", "poseta_p", "poseta_d")),
      r("Instalirali preko poziva", n(g, "instalacija_preko_poziva"), n(gp, "instalacija_preko_poziva")),
      r("Aplikacija otvorena linkom", n(g, "otvoreno_linkom"), n(gp, "otvoreno_linkom")),
    ],
    napomena: "Podeljen link = otvoren meni za deljenje (ne znamo da li je poruka zaista poslata).",
  });

  sekcije.push({
    naslov: "Partije",
    redovi: [
      r("Odigranih partija", s.partija, p.partija),
      r("Sa drugim igračima", s.zajedno, p.zajedno),
      r("Od toga brza igra sa nepoznatima", s.nasumicnih, p.nasumicnih),
      r("Sam (vežba)", s.solo, p.solo),
      ["Igrača po zajedničkoj partiji", s.zajedno ? ((s.ucesca - s.solo) / s.zajedno).toFixed(1).replace(".", ",") : "—"],
      r("Odgovorenih pitanja", s.pitanja, p.pitanja),
    ],
  });

  sekcije.push({
    naslov: "Dnevni izazov",
    redovi: [
      r(vrsta === "dnevni" ? "Igrača" : "Učešća (igrač × dan)", s.izazovUcesca, p.izazovUcesca),
      ...(vrsta === "dnevni" ? [] : ([["Različitih igrača", broj(d.izazov.igraca)]] as Red[])),
      ["Prosek poena", d.izazov.prosek === null ? "—" : broj(d.izazov.prosek)],
      ["Najbolji rezultat", d.izazov.najbolji ? `${esc(d.izazov.najbolji.ime)} (${broj(d.izazov.najbolji.poeni)})` : "—"],
    ],
  });

  if (d.top.length) {
    sekcije.push({
      naslov: "Najviše poena u partijama",
      redovi: d.top.map((t, i) => [`${i + 1}. ${esc(t.ime)}`, `${broj(t.poeni)} poena`, partijaRec(t.partija)]),
    });
  }

  sekcije.push({
    naslov: "Društvo i nalozi",
    redovi: [
      ["Novih prijateljstava", broj(d.drustvo.prijateljstva)],
      ["Zahteva za prijateljstvo", `${broj(d.drustvo.zahtevi)} (prihvaćeno ${broj(d.drustvo.prihvaceno)})`],
      ["Osvojenih znački", broj(d.znacke)],
      ...d.prijave.map((x): Red => [`Prijava preko ${x.provajder === "google" ? "Google" : x.provajder === "apple" ? "Apple" : x.provajder}`, `+${broj(x.novih)} (ukupno ${broj(x.ukupno)})`]),
    ],
  });

  const odbijeno = n(g, "zastita_429_sve", "zastita_429_skupo", "zastita_429_nalozi", "zastita_429_bez_potvrde");
  const potvrda = n(g, "potvrda_ok", "potvrda_nema", "potvrda_lose");
  if (odbijeno || potvrda) {
    const deo = (a: number) => (potvrda ? `${broj(a)} (${Math.round((a / potvrda) * 100)}%)` : "—");
    sekcije.push({
      naslov: "Zaštita servera",
      redovi: [
        r(
          `${odbijeno >= 1000 ? "⚠️ " : ""}Odbijeno zbog previše zahteva`,
          odbijeno,
          n(gp, "zastita_429_sve", "zastita_429_skupo", "zastita_429_nalozi", "zastita_429_bez_potvrde"),
        ),
        [
          "Od toga sve / skupi / novi nalozi / bez potvrde",
          ["zastita_429_sve", "zastita_429_skupo", "zastita_429_nalozi", "zastita_429_bez_potvrde"].map((i) => broj(n(g, i))).join(" / "),
        ],
        ["Zahteva sa App Check potvrdom", deo(n(g, "potvrda_ok"))],
        ["Bez potvrde (starije verzije)", deo(n(g, "potvrda_nema"))],
        [`${n(g, "potvrda_lose") ? "⚠️ " : ""}Neispravna potvrda`, deo(n(g, "potvrda_lose"))],
      ],
      napomena:
        "Granica je po IP adresi u minuti (600 za sve, 120 za skupe zahteve, 20 za nove naloge). Ako broj odbijenih skoči, najaktivnije adrese vidiš u Cloudflare-u (dartbyte.app → Security → Analytics). App Check potvrda dokazuje da zahtev stiže iz prave aplikacije; neispravna potvrda znači da se neko lažno predstavlja kao aplikacija.",
    });
  }

  if (d.platforme.length) {
    sekcije.push({
      naslov: "Telefoni (sa push obaveštenjima)",
      redovi: d.platforme.map((x): Red => [
        x.platforma === "android" ? "Android" : x.platforma === "ios" ? "iPhone" : esc(x.platforma),
        `${broj(x.aktivnih)} aktivnih`,
        `${broj(x.uredjaja)} uređaja ukupno`,
      ]),
    });
  }

  const m = d.moderacija;
  sekcije.push({
    naslov: "Moderacija",
    redovi: [
      ["Prijava igrača", broj(m.igraci)],
      ["Primedbi na pitanja", broj(m.pitanja)],
      ["Automatski sakrivenih imena", broj(m.imena)],
      ["Zabranjenih naloga", broj(m.zabrane)],
    ],
    napomena: m.igraci + m.pitanja + m.imena ? "Detalji su u aplikaciji: Podešavanja → Prijave igrača." : undefined,
  });

  if (d.raspored.length) {
    const najvise = Math.max(...d.raspored.map((x) => x.partija), 1);
    const traka = (n: number) => "█".repeat(Math.max(n ? 1 : 0, Math.round((n / najvise) * 12)));
    sekcije.push({
      naslov: vrsta === "dnevni" ? "Partije po satu" : "Po danima",
      redovi: d.raspored.map((x): Red => {
        if (vrsta === "dnevni") return [`${x.kljuc}h`, `${traka(x.partija)} ${x.partija}`, `${x.aktivnih} igrača`];
        const [g, mm, dd] = x.kljuc.split("-").map(Number);
        return [`${DANI[new Date(Date.UTC(g, mm - 1, dd)).getUTCDay()]} ${dd}. ${mm}.`, `${traka(x.partija)} ${x.partija}`, `${x.aktivnih} aktivnih`];
      }),
    });
  }

  if (d.oblasti.length) {
    sekcije.push({
      naslov: "Najigranije oblasti (od početka)",
      redovi: d.oblasti.map((o): Red => [esc(o.oblast), `${broj(o.ukupno)} pitanja`, `${o.ukupno ? Math.round((o.tacnih / o.ukupno) * 100) : 0}% tačno`]),
    });
  }

  if (pot) {
    const dana = pot.dana;
    // Workers Paid: uključeno mesečno 25 milijardi čitanja i 50 miliona upisa u D1, 10 miliona zahteva.
    const pct = (n: number, mesecno: number) =>
      `${((n / ((mesecno * dana) / 30)) * 100).toFixed(2).replace(".", ",")}% uključenog`;
    sekcije.push({
      naslov: "Cloudflare potrošnja (Workers Paid, dani po UTC)",
      redovi: [
        ["D1 čitanja (redova)", broj(pot.d1Citanja), pct(pot.d1Citanja, 25_000_000_000)],
        ["D1 upisi (redova)", broj(pot.d1Upisa), pct(pot.d1Upisa, 50_000_000)],
        ["D1 upita", broj(pot.d1Upita)],
        ["Zahteva ka serveru", broj(pot.zahteva), pct(pot.zahteva, 10_000_000)],
        ...(dana > 1 && pot.najviseCitanja
          ? ([["Max čitanja/dan", `${broj(pot.najviseCitanja.n)} (${kratko(pot.najviseCitanja.dan)})`]] as Red[])
          : []),
        ...(dana > 1 && pot.najviseUpisa
          ? ([["Max upisa/dan", `${broj(pot.najviseUpisa.n)} (${kratko(pot.najviseUpisa.dan)})`]] as Red[])
          : []),
      ],
    });
  }

  const html = `<!doctype html><html><body style="margin:0;background:#f4f1ea;font-family:Arial,Helvetica,sans-serif;color:#222">
<div style="max-width:620px;margin:0 auto;padding:20px 14px">
<h1 style="font-size:20px;margin:0 0 4px">${NASLOV[vrsta]} statistika Kviza</h1>
<div style="color:#666;font-size:14px;margin-bottom:16px">${esc(opis)} · poređenje sa periodom ${prethodni}</div>
${sekcije
  .map(
    (sk) => `<div style="background:#fff;border-radius:10px;padding:12px 14px;margin-bottom:12px">
<h2 style="font-size:15px;margin:0 0 8px;color:#5b3fa0">${sk.naslov}</h2>
<table style="width:100%;border-collapse:collapse;font-size:14px">${sk.redovi
      .map(
        ([a, b, c]) =>
          `<tr><td style="padding:4px 0;border-top:1px solid #eee">${a}</td><td style="padding:4px 6px;border-top:1px solid #eee;text-align:right;font-weight:bold;white-space:nowrap">${b}</td><td style="padding:4px 0;border-top:1px solid #eee;text-align:right;color:${
            c?.startsWith("+") ? "#1b7f3b" : c?.startsWith("−") ? "#b3261e" : "#777"
          };font-size:12px;white-space:nowrap">${c ?? ""}</td></tr>`,
      )
      .join("")}</table>${sk.napomena ? `<div style="font-size:12px;color:#777;margin-top:6px">${sk.napomena}</div>` : ""}
</div>`,
  )
  .join("\n")}
<div style="font-size:11px;color:#999">Aktivan igrač = odigrao partiju ili dnevni izazov. Google Play roboti nisu uračunati. Vreme je beogradsko.${
    pot ? "" : " Potrošnja Cloudflare-a nije uključena (nema tokena CF_ANALITIKA)."
  }</div>
</div></body></html>`;

  const bezTagova = (x: string) => x.replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"');
  const tekst = [
    `${NASLOV[vrsta]} statistika Kviza, ${opis} (poređenje sa periodom ${prethodni})`,
    ...sekcije.map(
      (sk) =>
        `\n${sk.naslov.toUpperCase()}\n` +
        sk.redovi.map(([a, b, c]) => `  ${bezTagova(a)}: ${bezTagova(b)}${c ? ` (${c})` : ""}`).join("\n") +
        (sk.napomena ? `\n  ${sk.napomena}` : ""),
    ),
  ].join("\n");

  return { naslov, html, tekst };
}

const POSILJALAC = "kviz@dartbyte.app";

/** UTF-8 u base64, u redovima od 76 znakova (za MIME). */
function base64(tekst: string): string {
  const bajtovi = new TextEncoder().encode(tekst);
  let bin = "";
  for (let i = 0; i < bajtovi.length; i += 0x8000) bin += String.fromCharCode(...bajtovi.subarray(i, i + 0x8000));
  return btoa(bin).replace(/.{76}/g, "$&\r\n");
}

/** Sirov MIME mejl (tekst + HTML) za Cloudflare EmailMessage. */
export function mime(od: string, kome: string, naslov: string, tekst: string, html: string, sad = Date.now()): string {
  const granica = `kviz-${crypto.randomUUID()}`;
  return [
    `From: Kviz <${od}>`,
    `To: <${kome}>`,
    `Subject: =?UTF-8?B?${btoa(String.fromCharCode(...new TextEncoder().encode(naslov)))}?=`,
    `Date: ${new Date(sad).toUTCString()}`,
    `Message-ID: <${crypto.randomUUID()}@dartbyte.app>`,
    "MIME-Version: 1.0",
    `Content-Type: multipart/alternative; boundary="${granica}"`,
    "",
    `--${granica}`,
    "Content-Type: text/plain; charset=UTF-8",
    "Content-Transfer-Encoding: base64",
    "",
    base64(tekst),
    `--${granica}`,
    "Content-Type: text/html; charset=UTF-8",
    "Content-Transfer-Encoding: base64",
    "",
    base64(html),
    `--${granica}--`,
    "",
  ].join("\r\n");
}

/** Pošalji jedan izveštaj. Vraća false ako slanje nije podešeno. */
export async function posaljiIzvestaj(env: IzvestajEnv, vrsta: Vrsta, sad = Date.now()): Promise<boolean> {
  const kome = (env.IZVESTAJ_ZA ?? "").split(",").map((x) => x.trim()).filter(Boolean);
  if (!env.MEJL || !kome.length) return false;
  const mejl = sastaviMejl(await napraviIzvestaj(env, vrsta, sad));
  const { EmailMessage } = await import("cloudflare:email");
  for (const adresa of kome) {
    await env.MEJL.send(new EmailMessage(POSILJALAC, adresa, mime(POSILJALAC, adresa, mejl.naslov, mejl.tekst, mejl.html, sad)));
  }
  return true;
}

/** Jutarnje slanje (iz cron-a u 8:00): dnevni uvek, nedeljni ponedeljkom, mesečni prvog. */
export async function jutarnjiIzvestaji(env: IzvestajEnv, sad = Date.now()) {
  for (const v of vrsteZaDanas(sad)) {
    try {
      await posaljiIzvestaj(env, v, sad);
    } catch (e) {
      console.error("izveštaj", v, e);
    }
  }
}
