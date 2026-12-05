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

export interface Izvestaj {
  vrsta: Vrsta;
  period: Period;
  sada: Osnovno;
  pre: Osnovno;
  detalji: Detalji;
  potrosnja: Potrosnja | null;
}

export async function napraviIzvestaj(env: IzvestajEnv, vrsta: Vrsta, sad = Date.now()): Promise<Izvestaj> {
  const { sada, pre } = periodi(vrsta, sad);
  const [o1, o2, det, pot] = await Promise.all([
    osnovno(env.DB, sada),
    osnovno(env.DB, pre),
    detalji(env.DB, vrsta, sada, pre),
    potrosnja(env, sada),
  ]);
  return { vrsta, period: sada, sada: o1, pre: o2, detalji: det, potrosnja: pot };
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
      ["Novih prijateljstava (link)", broj(d.drustvo.prijateljstva)],
      ["Zahteva za prijateljstvo", `${broj(d.drustvo.zahtevi)} (prihvaćeno ${broj(d.drustvo.prihvaceno)})`],
      ["Osvojenih znački", broj(d.znacke)],
      ...d.prijave.map((x): Red => [`Prijava preko ${x.provajder === "google" ? "Google" : x.provajder === "apple" ? "Apple" : x.provajder}`, `+${broj(x.novih)} (ukupno ${broj(x.ukupno)})`]),
    ],
  });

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
    napomena: m.igraci + m.pitanja + m.imena ? "Napiši Claude-u „izveštaj“ za detalje." : undefined,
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
    const pct = (n: number, limit: number) => `${((n / dana / limit) * 100).toFixed(1).replace(".", ",")}% limita`;
    sekcije.push({
      naslov: "Cloudflare potrošnja (besplatan plan, dani po UTC)",
      redovi: [
        ["D1 čitanja (redova)", broj(pot.d1Citanja), `ø ${pct(pot.d1Citanja, 5_000_000)}`],
        ["D1 upisi (redova)", broj(pot.d1Upisa), `ø ${pct(pot.d1Upisa, 100_000)}`],
        ["D1 upita", broj(pot.d1Upita)],
        ["Zahteva ka serveru", broj(pot.zahteva), `ø ${pct(pot.zahteva, 100_000)}`],
        ...(dana > 1 && pot.najviseCitanja
          ? ([["Max čitanja/dan", `${broj(pot.najviseCitanja.n)} (${kratko(pot.najviseCitanja.dan)})`, pct(pot.najviseCitanja.n * dana, 5_000_000)]] as Red[])
          : []),
        ...(dana > 1 && pot.najviseUpisa
          ? ([["Max upisa/dan", `${broj(pot.najviseUpisa.n)} (${kratko(pot.najviseUpisa.dan)})`, pct(pot.najviseUpisa.n * dana, 100_000)]] as Red[])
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

const POSILJALAC = "kviz@dartchat.trade";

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
    `Message-ID: <${crypto.randomUUID()}@dartchat.trade>`,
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
