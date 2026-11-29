// Jutarnji push (FCM) sa jučerašnjim rezultatom dnevnog izazova.
// Šalje ga Cron okidač u 8:00 po beogradskom vremenu. Ključ servisnog naloga Firebase-a je
// tajna FCM_SERVIS u Cloudflare-u; bez nje se ništa ne šalje.
import { ligaPoruke, type ZbirNedelje } from "./liga";
import { danas, pocetakPerioda } from "./period";
import { KRUG, tekstJutarnje } from "./krug";
import { tagPoruke, upisiPoruke, zaListu } from "./poruke";

export interface PushEnv {
  DB: D1Database;
  /** JSON servisnog naloga iz Firebase-a (Project settings > Service accounts). */
  FCM_SERVIS?: string;
}

export const PLATFORME = ["android", "ios"] as const;
const MAX_TOKEN = 4096;

export function ispravanPushToken(x: unknown): string | null {
  if (typeof x !== "string") return null;
  const t = x.trim();
  return t.length >= 20 && t.length <= MAX_TOKEN && /^[\w:.\-]+$/.test(t) ? t : null;
}

/** Sat po beogradskom vremenu (0–23). */
export function satUBeogradu(sad = Date.now()): number {
  return +new Intl.DateTimeFormat("en-GB", { timeZone: "Europe/Belgrade", hour: "2-digit", hourCycle: "h23" }).format(new Date(sad));
}

/** Jučerašnji dan po beogradskom vremenu (pozvano ujutru, pa je razmak od 24 h siguran i oko pomeranja sata). */
export function juce(sad = Date.now()): string {
  return danas(sad - 24 * 60 * 60 * 1000);
}

export interface RedIzazova {
  igrac_id: string;
  ime: string;
  poeni: number;
  kraj: number;
}

/** Mesto svakog igrača, kao na top listi: više poena, pa ranije završeno. Isti rezultat = isto mesto. */
export function mesta(redovi: RedIzazova[]): Map<string, number> {
  const s = [...redovi].sort((a, b) => b.poeni - a.poeni || a.kraj - b.kraj);
  const m = new Map<string, number>();
  s.forEach((r, i) => {
    const p = s[i - 1];
    m.set(r.igrac_id, p && p.poeni === r.poeni && p.kraj === r.kraj ? m.get(p.igrac_id)! : i + 1);
  });
  return m;
}

export function poena(n: number): string {
  const a = Math.abs(n);
  return `${n} ${a % 10 === 1 && a % 100 !== 11 ? "poen" : "poena"}`;
}

// --- FCM HTTP v1 ---

interface Servis {
  project_id: string;
  client_email: string;
  private_key: string;
}

const b64url = (b: ArrayBuffer | Uint8Array | string) => {
  const bajtovi = typeof b === "string" ? new TextEncoder().encode(b) : new Uint8Array(b);
  let s = "";
  for (const x of bajtovi) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

// Pristupni token važi sat vremena: čuva se u izolatu, da svaki push ne traži novi.
let tokenKes: { email: string; do: number; token: string } | null = null;

async function pristupniToken(sv: Servis, f: typeof fetch): Promise<string> {
  if (tokenKes && tokenKes.email === sv.client_email && Date.now() < tokenKes.do) return tokenKes.token;
  const sad = Math.floor(Date.now() / 1000);
  const zaglavlje = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const telo = b64url(
    JSON.stringify({
      iss: sv.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: sad,
      exp: sad + 3600,
    }),
  );
  const pem = sv.private_key.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const kljuc = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const potpis = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", kljuc, new TextEncoder().encode(`${zaglavlje}.${telo}`));
  const r = await f("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${zaglavlje}.${telo}.${b64url(potpis)}`,
    }),
  });
  if (!r.ok) throw new Error(`Google token: ${r.status} ${await r.text()}`);
  const token = ((await r.json()) as { access_token: string }).access_token;
  tokenKes = { email: sv.client_email, do: Date.now() + 50 * 60 * 1000, token };
  return token;
}

export interface Poruka {
  naslov: string;
  tekst: string;
  /** Podaci za aplikaciju (tip: izazov | poziv | soba, kod sobe...). */
  podaci?: Record<string, string>;
  /** Android kanal obaveštenja (izazov | pozivi). */
  kanal?: string;
  /** Nova poruka sa istim tagom zamenjuje staru (npr. ista soba). */
  tag?: string;
}

/** Šalje jednu poruku; vraća "ok", "nevazeci" (token treba obrisati) ili "greska". */
async function posalji(
  sv: Servis,
  pristup: string,
  token: string,
  p: Poruka,
  f: typeof fetch,
): Promise<"ok" | "nevazeci" | "greska"> {
  const kanal = p.kanal ?? "izazov";
  const tag = p.tag ?? kanal;
  const r = await f(`https://fcm.googleapis.com/v1/projects/${sv.project_id}/messages:send`, {
    method: "POST",
    headers: { authorization: `Bearer ${pristup}`, "content-type": "application/json" },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: p.naslov, body: p.tekst },
        data: { tip: "izazov", ...p.podaci },
        android: { priority: "high", notification: { channel_id: kanal, tag } },
        apns: { payload: { aps: { sound: "default", "thread-id": tag } } },
      },
    }),
  });
  if (r.ok) return "ok";
  const t = await r.text();
  if (r.status === 404 || /UNREGISTERED|INVALID_ARGUMENT.*registration/i.test(t)) return "nevazeci";
  console.log("FCM", r.status, t.slice(0, 300));
  return "greska";
}

/** Šalje ključeve u delovima po 20; vraća broj poslatih i briše nevažeće ključeve. */
async function posaljiSvima(
  env: PushEnv,
  sv: Servis,
  tokeni: { token: string; igrac_id: string }[],
  poruka: (igracId: string) => Poruka,
  f: typeof fetch,
): Promise<{ poslato: number; nevazecih: number }> {
  const pristup = await pristupniToken(sv, f);
  let poslato = 0;
  const nevazeci: string[] = [];
  for (let i = 0; i < tokeni.length; i += 20) {
    const deo = tokeni.slice(i, i + 20);
    const ishodi = await Promise.all(deo.map((k) => posalji(sv, pristup, k.token, poruka(k.igrac_id), f)));
    ishodi.forEach((x, j) => {
      if (x === "ok") poslato++;
      if (x === "nevazeci") nevazeci.push(deo[j].token);
    });
  }
  if (nevazeci.length) {
    await env.DB.batch(nevazeci.map((t) => env.DB.prepare("DELETE FROM push_kljucevi WHERE token = ?").bind(t)));
  }
  return { poslato, nevazecih: nevazeci.length };
}

/**
 * Push određenim igračima (poziv u sobu, neko je ušao u moju sobu). Preskače one koji su
 * isključili tu vrstu obaveštenja. Greška se samo zapiše: push nije bitan za igru.
 * Poruka sa tipom događaja (poziv, soba, zahtev, prijatelj, prijava, admin) ide i u listu
 * obaveštenja u aplikaciji (vidi poruke.ts).
 */
export async function pushIgracima(
  env: PushEnv,
  ids: string[],
  vrsta: "pozivi" | "admin" | "prijave",
  poruka: Poruka,
  f: typeof fetch = fetch,
): Promise<number> {
  ids = [...new Set(ids)].slice(0, 50);
  if (!ids.length) return 0;
  // Lista obaveštenja u aplikaciji: čuva se i kad push nije podešen ili ga je igrač isključio.
  // Push nosi tag poruke, pa dodir na njega označi poruku pročitanom.
  if (zaListu(poruka)) {
    poruka = { ...poruka, podaci: { ...poruka.podaci, poruka: tagPoruke(poruka) } };
    await env.DB.batch(upisiPoruke(env.DB, ids, poruka, Date.now())).catch((e) => console.log("Poruke:", e));
  }
  if (!env.FCM_SERVIS) return 0;
  try {
    const sv = JSON.parse(env.FCM_SERVIS) as Servis;
    const r = await env.DB.prepare(
      `SELECT token, igrac_id FROM push_kljucevi WHERE igrac_id IN (${ids.map((_, i) => `?${i + 2}`).join(",")})
       AND igrac_id NOT IN (SELECT igrac_id FROM push_iskljuceno WHERE vrsta = ?1)`,
    )
      .bind(vrsta, ...ids)
      .all<{ token: string; igrac_id: string }>();
    if (!r.results.length) return 0;
    return (await posaljiSvima(env, sv, r.results, () => ({ kanal: "pozivi", ...poruka }), f)).poslato;
  } catch (e) {
    console.log("Push:", e);
    return 0;
  }
}

/**
 * Jutarnja poruka svima koji su juče završili izazov i imaju push ključ: mesto među svima
 * i mesto među prijateljima (ime pobednika samo iz kruga prijatelja).
 * Samo čita bazu; briše jedino ključeve koje FCM proglasi nevažećim.
 */
export async function jutarnjiPush(env: PushEnv, sad = Date.now(), f: typeof fetch = fetch): Promise<{ poslato: number; nevazecih: number }> {
  if (!env.FCM_SERVIS) {
    console.log("FCM_SERVIS nije podešen, push se ne šalje.");
    return { poslato: 0, nevazecih: 0 };
  }
  const sv = JSON.parse(env.FCM_SERVIS) as Servis;
  const dan = juce(sad);
  const [igraci, kljucevi] = await env.DB.batch([
    env.DB.prepare(
      "SELECT z.igrac_id, i.ime, z.poeni, z.kraj FROM izazov z JOIN igraci i ON i.id = z.igrac_id WHERE z.dan = ? AND z.kraj > 0",
    ).bind(dan),
    env.DB.prepare(
      `SELECT p.token, p.igrac_id FROM push_kljucevi p WHERE p.igrac_id IN (SELECT igrac_id FROM izazov WHERE dan = ? AND kraj > 0)
       AND p.igrac_id NOT IN (SELECT igrac_id FROM push_iskljuceno WHERE vrsta = 'izazov')`,
    ).bind(dan),
  ]);
  const redovi = igraci.results as unknown as RedIzazova[];
  const tokeni = kljucevi.results as unknown as { token: string; igrac_id: string }[];
  if (!redovi.length || !tokeni.length) return { poslato: 0, nevazecih: 0 };

  const m = mesta(redovi);
  const poId = new Map(redovi.map((r) => [r.igrac_id, r]));

  // Za svakog ko dobija poruku: koji su njegovi prijatelji juče igrali izazov.
  const primaoci = [...new Set(tokeni.map((t) => t.igrac_id))].filter((id) => poId.has(id));
  const krug = new Map<string, string[]>();
  for (let i = 0; i < primaoci.length; i += 50) {
    const deo = primaoci.slice(i, i + 50);
    const r = await env.DB.batch(
      deo.map((id) =>
        env.DB.prepare(`SELECT id FROM (${KRUG}) WHERE id IN (SELECT igrac_id FROM izazov WHERE dan = ?2 AND kraj > 0)`).bind(id, dan),
      ),
    );
    deo.forEach((id, j) => krug.set(id, (r[j].results as { id: string }[]).map((x) => x.id)));
  }

  const poruke = new Map<string, Poruka>();
  for (const id of primaoci) {
    const ja = poId.get(id)!;
    const prijatelji = (krug.get(id) ?? []).filter((x) => x !== id && poId.has(x));
    let uKrugu = null;
    if (prijatelji.length) {
      const grupa = [ja, ...prijatelji.map((x) => poId.get(x)!)];
      const mk = mesta(grupa);
      uKrugu = { mesto: mk.get(id)!, od: grupa.length, pobednik: grupa.find((r) => mk.get(r.igrac_id) === 1)!.ime };
    }
    poruke.set(id, tekstJutarnje({ mesto: m.get(id)!, od: redovi.length }, poena(ja.poeni), uKrugu));
  }

  const ishod = await posaljiSvima(
    env,
    sv,
    tokeni.filter((t) => poruke.has(t.igrac_id)),
    (id) => poruke.get(id)!,
    f,
  );
  console.log(`Jutarnji push za ${dan}: poslato ${ishod.poslato}, nevažećih ključeva ${ishod.nevazecih}.`);
  return ishod;
}

/**
 * "Kviz veče" u 20:00: poziv u brzu igru da se igrači nađu u isto vreme dok ih je malo.
 * Ide onima koji su igrali u poslednje dve nedelje i nisu isključili ovu vrstu (vrsta 'vece').
 */
export async function vecernjiPush(env: PushEnv, sad = Date.now(), f: typeof fetch = fetch): Promise<{ poslato: number; nevazecih: number }> {
  if (!env.FCM_SERVIS) return { poslato: 0, nevazecih: 0 };
  const sv = JSON.parse(env.FCM_SERVIS) as Servis;
  const r = await env.DB.prepare(
    `SELECT token, igrac_id FROM push_kljucevi
     WHERE igrac_id IN (SELECT igrac_id FROM rezultati WHERE kraj > ?)
       AND igrac_id NOT IN (SELECT igrac_id FROM push_iskljuceno WHERE vrsta = 'vece')
       AND igrac_id NOT IN (SELECT igrac_id FROM zabrane)`,
  )
    .bind(sad - 14 * 24 * 60 * 60 * 1000)
    .all<{ token: string; igrac_id: string }>();
  if (!r.results.length) return { poslato: 0, nevazecih: 0 };
  // Ponedeljkom: ishod nedeljne lige prijatelja umesto opšteg teksta (jedan push, ne dva).
  const liga = danUNedelji(sad) === 1 ? await ligaProsleNedelje(env, sad) : new Map<string, string>();
  const ishod = await posaljiSvima(
    env,
    sv,
    r.results,
    (id) => ({
      naslov: liga.has(id) ? "Liga prijatelja 🏆" : "Kviz veče počinje 🎯",
      tekst: liga.get(id) ?? "Sad su svi na brzoj igri. Uđi i odmeri znanje sa drugima!",
      podaci: { tip: "vece" },
      kanal: "izazov",
      tag: "vece",
    }),
    f,
  );
  console.log(`Kviz veče: poslato ${ishod.poslato}, nevažećih ključeva ${ishod.nevazecih}.`);
  return ishod;
}

/** Dan u nedelji po beogradskom vremenu (1 = ponedeljak, 7 = nedelja). */
export function danUNedelji(sad: number): number {
  const d = new Intl.DateTimeFormat("en-GB", { timeZone: "Europe/Belgrade", weekday: "short" }).format(new Date(sad));
  return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].indexOf(d) + 1;
}

/** Poruke lige za prošlu nedelju (ponedeljak 00:00 – ponedeljak 00:00 po Beogradu). */
async function ligaProsleNedelje(env: PushEnv, sad: number): Promise<Map<string, string>> {
  const doKraja = pocetakPerioda("nedelja", sad);
  const od = pocetakPerioda("nedelja", doKraja - 3600_000);
  const [zbir, parovi] = await env.DB.batch([
    env.DB.prepare(
      `SELECT r.igrac_id AS id, i.ime, i.avatar, SUM(r.poeni) AS ukupno FROM rezultati r JOIN igraci i ON i.id = r.igrac_id
       WHERE r.kraj >= ? AND r.kraj < ? AND r.igrac_id NOT IN (SELECT igrac_id FROM roboti) GROUP BY r.igrac_id`,
    ).bind(od, doKraja),
    env.DB.prepare(
      `SELECT a, b FROM prijateljstva
       UNION SELECT m.igrac_id, o.igrac_id FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id > m.igrac_id
       WHERE m.kraj >= ? AND m.kraj < ? AND m.igra_id NOT IN (SELECT igra_id FROM nasumicne_igre)`,
    ).bind(od, doKraja),
  ]);
  const p = (parovi.results as { a: string; b: string }[]).map((x) => [x.a, x.b] as [string, string]);
  return ligaPoruke(zbir.results as ZbirNedelje[], p);
}
