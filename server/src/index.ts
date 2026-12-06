// Kviz server: HTTP API (/api) i WebSocket za sobe (/ws/KOD).
import { KOD_REGEX, RAZLOZI_PRIJAVE, ZNACKE, noviKod, poeniBezBonusa, type Senka } from "./igra";
import { minVerzija } from "./verzija";
import { danas, nizDana, pocetakPerioda } from "./period";
import { domenZa, NOVI_DOMEN, pocetna, stranicaPozivnice, upitPoziva, wellKnown, type InfoPoziva } from "./pozivnica";
import { PrijavaGreska, proveriIdToken, type PrijavaEnv, type Provajder } from "./prijava";
import { spisakTema, tema } from "./teme";
import { banka } from "./pitanja";
import { citajPodatke, mesto, pitanjaIstorije, SQL_VRSTA, STRANA_ISTORIJE, ucesnici, VRSTE, type RedRezultata, type Vrsta } from "./istorija";
import { NAJVISE_PORUKA, SQL_NEPROCITANO, ZIVOT_PORUKE, zaAplikaciju, type RedPoruke } from "./poruke";
import { ispravanPushToken, jutarnjiPush, PLATFORME, pushIgracima, satUBeogradu, type PushEnv } from "./push";
import { jutarnjiIzvestaji, posaljiIzvestaj, type IzvestajEnv, type Vrsta as VrstaIzvestaja } from "./izvestaj";
import { moderatorKljucOk, mojePrijave, type RedPrijave } from "./prijave";
import { cistaOznaka, KRUG, LICNI_DNEVNO, LICNI_REGEX, RAZLOZI_IGRACA, noviLicniKod, par } from "./krug";
import { nadimak, validanNadimak } from "./nadimci";
import { emojiAvatara, proveriAvatar } from "./avatari";
import { slobodanPredlog } from "./predlozi";
import { PAUZA_PROMENE, proveriIme, proveriStaroIme, VERZIJA_PRAVILA } from "./ime";

export { Soba } from "./soba";
import { odbijVezu } from "./soba";
export { Red } from "./red";
import { podeliPrisutne, type Ishod, type Prisutan } from "./prisustvo";
import { pushPoziva } from "./red";
import { ogranicenjaZa, prekoraceno, previseZahteva, type OgranicenjaEnv } from "./ogranicenja";
import { proveriPotvrdu } from "./provera";
import { izbroj, upisiAkoTreba } from "./brojac";
import { verzijaAplikacije } from "./verzija";
import { upisiAnalitike, zabelezi, zemljaZahteva, zabeleziUpit as zabeleziUpitServera, type TeloAnalitike } from "./analitika";

export interface Env extends PrijavaEnv, PushEnv, IzvestajEnv, OgranicenjaEnv {
  DB: D1Database;
  SOBA: DurableObjectNamespace;
  /** Red čekanja za brzu igru sa nepoznatima (jedan objekat, ime "red"). */
  RED: DurableObjectNamespace;
  /** Najmanji build aplikacije koji sme da igra (Cloudflare promenljive, menjaju se bez postavljanja). */
  MIN_ANDROID?: string;
  MIN_IOS?: string;
  /** Baner reklama u aplikaciji (Top lista, Statistika): "ne", "proba" ili "prave". */
  REKLAME?: string;
  /** "1" kad je igra javno na prodavnicama: stranica pozivnice nudi samo preuzimanje (bez koraka za testere). */
  JAVNO?: string;
  /** Id-jevi igrača koji ujutru dobijaju izveštaj o prijavama (zarezom). */
  ADMIN_IDS?: string;
  /** Nalozi koji dobijaju push kad neko iz njihovog kruga uđe u Kviz (za sada samo admin). */
  JAVI_ULAZAK?: string;
  /** "strogo": zahtevi bez ispravne App Check potvrde dobijaju nižu granicu (vidi src/provera.ts); inače se samo broje. */
  APP_CHECK?: string;
  /** Tajna za Claude-ovu dnevnu moderaciju (zaglavlje X-Moderator-Kljuc na /api/admin/prijave*). */
  MODERATOR_KLJUC?: string;
}

/** Jutarnji push adminu: koliko je novih prijava igrača i primedbi na pitanja za 24 h (samo ako ih ima). */
async function izvestajAdminu(env: Env, sad = Date.now()) {
  const kome = admini(env);
  if (!kome.length) return;
  const od = sad - 24 * 60 * 60 * 1000;
  const [igraci, pitanja, imena] = await env.DB.batch([
    env.DB.prepare("SELECT COUNT(*) AS n FROM prijave_igraca WHERE vreme > ?").bind(od),
    env.DB.prepare("SELECT COUNT(*) AS n FROM prijave WHERE vreme > ?").bind(od),
    env.DB.prepare("SELECT COUNT(*) AS n FROM preimenovanja WHERE vreme > ?").bind(od),
  ]);
  const n = (r: D1Result) => (r.results[0] as { n: number } | undefined)?.n ?? 0;
  const delovi = [
    n(igraci) && `${n(igraci)} prijava igrača`,
    n(imena) && `${n(imena)} automatski sakrivenih imena`,
    n(pitanja) && `${n(pitanja)} primedbi na pitanja`,
  ].filter(Boolean);
  if (!delovi.length) return;
  await pushIgracima(env, kome, "admin", {
    naslov: "Kviz: izveštaj o prijavama",
    tekst: `Za 24 h: ${delovi.join(", ")}. Otvori Podešavanja → Prijave igrača.`,
    podaci: { tip: "admin" },
    tag: "admin",
  });
}

/** Admin rute: nalog iz ADMIN_IDS ili ključ moderatora (Claude-ova dnevna provera). null = sme. */
async function adminPristup(req: Request, env: Env): Promise<Response | null> {
  if (moderatorKljucOk(req.headers.get("x-moderator-kljuc"), env.MODERATOR_KLJUC)) return null;
  const ja = await prijavljen(req, env);
  if (!ja) return greska("Nisi prijavljen.", 401);
  if (!admini(env).includes(ja.id)) return greska("Nemaš pristup.", 403);
  return null;
}

const admini = (env: Env) => (env.ADMIN_IDS ?? "").split(",").map((x) => x.trim()).filter(Boolean);

/** Push adminu odmah kad stigne nova prijava (pitanja ili igrača). */
function javiAdminu(env: Env, ctx: ExecutionContext, ja: IgracRed, sta: string) {
  const kome = admini(env).filter((x) => x !== ja.id);
  if (!kome.length) return;
  ctx.waitUntil(
    pushIgracima(env, kome, "admin", {
      naslov: "Kviz: nova prijava",
      tekst: `${ja.ime}: ${sta}. Otvori Podešavanja → Prijave igrača.`,
      podaci: { tip: "admin" },
      tag: "admin",
    }),
  );
}

/** Push (i obaveštenje u aplikaciji) igraču [kome] da smo [ja] i on sada prijatelji. */
function javiNovogPrijatelja(env: Env, kome: string, ja: IgracRed) {
  return pushIgracima(env, [kome], "pozivi", {
    naslov: "Novi prijatelj u Kvizu",
    tekst: `${emojiAvatara(ja.avatar)} ${ja.ime} je prihvatio tvoj zahtev: sada ste prijatelji.`,
    podaci: { tip: "prijatelj", id: ja.id },
    tag: `prijatelj-${ja.id}`,
  });
}

/** Za stranicu /i/KOD/S: ko zove (S = ko je podelio, inače moderator), ko čeka i da li soba još čeka. */
async function infoPoziva(env: Env, put: string): Promise<InfoPoziva> {
  const m = put.match(/^\/i\/([A-Za-z0-9]{6})(?:\/([A-Za-z0-9]))?\/?$/);
  if (!m) return {};
  const kod = m[1].toUpperCase();
  if (!KOD_REGEX.test(kod)) return {};
  try {
    const slot = m[2]?.toUpperCase() ?? "";
    const r = await env.SOBA.get(env.SOBA.idFromName(kod)).fetch(`https://soba/pregled?s=${encodeURIComponent(slot)}`);
    if (r.status === 404) return { faza: null };
    if (!r.ok) return {};
    const p = (await r.json()) as {
      faza: "cekaonica" | "igra" | "kraj";
      nasumicna: boolean;
      moderatorId: string | null;
      odSlota: string | null;
      ceka: { ime: string; avatar: string; s: string | null }[];
    };
    if (p.nasumicna) return { faza: p.faza };
    const odId = p.odSlota ?? p.moderatorId;
    const od = (slot && p.ceka.find((c) => c.s === slot)) || null;
    let ime = od ? { ime: od.ime, avatar: od.avatar } : null;
    if (!ime && odId) {
      const i = await env.DB.prepare("SELECT ime, avatar FROM igraci WHERE id = ?").bind(odId).first<{ ime: string; avatar: string }>();
      if (i) ime = i;
    }
    let licniOd: string | null = null;
    if (p.faza !== "cekaonica" && odId) {
      const l = await env.DB.prepare("SELECT kod FROM licni_linkovi WHERE igrac_id = ?").bind(odId).first<{ kod: string }>();
      licniOd = l?.kod ?? null;
    }
    return { od: ime, ceka: p.ceka.map((c) => ({ ime: c.ime, avatar: c.avatar })), faza: p.faza, licniOd };
  } catch {
    return {};
  }
}

/** Poziv otvoren u pregledaču važi za aplikaciju sa iste adrese 2 sata. */
const ODLOZENI_ROK = 2 * 3600_000;

/** Otisak IP adrese (adresa se ne čuva). */
async function otisakAdrese(req: Request): Promise<string | null> {
  const ip = req.headers.get("cf-connecting-ip");
  if (!ip) return null;
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`kviz-odlozeni:${ip}`));
  return [...new Uint8Array(h)].slice(0, 16).map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function zapamtiPosetu(env: Env, req: Request, put: string, upit: string) {
  const m = put.match(/^\/(i|p|d)\/([A-Za-z0-9]{1,12})(\/[A-Za-z0-9])?\/?$/);
  if (!m || /bot|crawl|spider|preview|facebookexternalhit|whatsapp|telegram|viber|slack|discord/i.test(req.headers.get("user-agent") ?? "")) return;
  await zabelezi(env.DB, `poseta_${m[1] as "i" | "p" | "d"}`);
  const kljuc = await otisakAdrese(req);
  if (!kljuc) return;
  const slot = m[1] === "i" && m[3] ? m[3].toUpperCase() : "";
  const link = `/${m[1]}/${m[2].toUpperCase()}${slot}${m[1] === "p" ? "" : upitPoziva(upit)}`;
  await env.DB.prepare(
    "INSERT INTO odlozeni (ip, put, vreme) VALUES (?, ?, ?) ON CONFLICT (ip) DO UPDATE SET put = excluded.put, vreme = excluded.vreme",
  )
    .bind(kljuc, link, Date.now())
    .run();
}

/**
 * Ime igrača se zamenjuje nasumičnim sa liste (staro ostaje u preimenovanja), igrač pri sledećem otvaranju
 * bira novo. To je privremena mera, ne kazna.
 */
async function sakrijIme(env: Env, id: string) {
  const [staro, otvoreno] = await env.DB.batch<{ ime?: string; da?: number }>([
    env.DB.prepare("SELECT ime FROM igraci WHERE id = ?").bind(id),
    env.DB.prepare("SELECT 1 AS da FROM preimenovanja WHERE igrac_id = ? AND reseno = 0").bind(id),
  ]);
  const ime = staro.results[0]?.ime;
  if (ime === undefined || otvoreno.results.length) return;
  await env.DB.batch([
    env.DB.prepare("UPDATE igraci SET ime = ? WHERE id = ?").bind(await slobodanPredlog(env.DB), id),
    env.DB.prepare("INSERT INTO preimenovanja (igrac_id, staro_ime, vreme, reseno) VALUES (?, ?, ?, 0)").bind(
      id,
      ime,
      Date.now(),
    ),
  ]);
}

const ZIVOT_SOBE = 24 * 60 * 60 * 1000;
/** Snimci za igru protiv senke važe 30 dana. */
const ZIVOT_SENKE = 30 * 24 * 60 * 60 * 1000;
/** Izazov prijatelju se nudi 7 dana (link "Pobedi moj rezultat" radi dok traje snimak). */
const ROK_DUELA = 7 * 24 * 60 * 60 * 1000;

/** "Nedavni igrači" iz brze igre: poslednjih 7 dana. */
// Nedavni igrači (iz bilo koje partije): koliko unazad i koliko najviše.
const NEDAVNO = 30 * 24 * 60 * 60 * 1000;
// Najviše zahteva za prijateljstvo koje jedan igrač pošalje za sat ("Dodaj sve" u sobi od 30 je 29).
const ZAHTEVA_NA_SAT = 40;
/** Koliko različitih prijava za ime sakriva ime igrača. */
const PRIJAVA_ZA_IME = 3;
/** Prijava imena se broji samo od naloga starijih od dan, sa bar ovoliko odigranih partija. */
const PRIJAVA_PARTIJA = 3;
const DAN_MS = 24 * 3600_000;

/** Avatar novog naloga kad aplikacija ne pošalje ispravan (ili pošalje zaključan, a značaka još nema). */
const PRVI_AVATAR = "lisica.0";

const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": "*" },
  });

const greska = (poruka: string, status: number) => json({ greska: poruka }, status);

async function sha256(tekst: string): Promise<string> {
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(tekst));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

interface IgracRed {
  id: string;
  ime: string;
  avatar: string;
  /** Stari nadimak sa liste za brzu igru (null dok ga ne izabere); važi dok javno nije potvrđeno. */
  nadimak: string | null;
  /** Igrač je potvrdio da njegovo ime vide svi (jedno ime za sve, src/ime.ts). */
  javno: boolean;
}

/** Ime koje vide nepoznati, ako ga je igrač izabrao: potvrđeno javno ime ili stari nadimak sa liste. */
const izabranoIme = (ja: Pick<IgracRed, "ime" | "nadimak" | "javno">) => (ja.javno ? ja.ime : ja.nadimak);
/** Ime koje vide nepoznati (brza igra, zahtevi, nedavni igrači). */
const javnoIme = (ja: IgracRed) => izabranoIme(ja) ?? nadimak(ja.id);
/** Isto u SQL-u (i = igraci, n = nadimci, im = imena). */
const SQL_JAVNO_IME = "CASE WHEN im.igrac_id IS NOT NULL THEN i.ime ELSE n.nadimak END";

/**
 * Igrač iz "Authorization: Bearer ID.TOKEN" ili iz ?id=&token= (za WebSocket).
 * Zabranjen nalog baca [Zabranjen] (403), osim kad je [zaBrisanje] (brisanje naloga mora uvek da radi).
 */
/** Id i token iz zaglavlja "Bearer id.token" (ili ?id=&token=); još nisu provereni. */
function nalogIzZahteva(req: Request): { id: string | null; token: string | null } {
  const url = new URL(req.url);
  let id = url.searchParams.get("id");
  let token = url.searchParams.get("token");
  const auth = req.headers.get("authorization");
  if (auth?.startsWith("Bearer ")) [id, token] = auth.slice(7).split(".");
  return { id: id || null, token: token || null };
}

/** Id igrača iz zahteva, pre provere tokena (samo za upite koji idu uporedo sa [prijavljen]). */
const idIzZahteva = (req: Request) => nalogIzZahteva(req).id;

async function prijavljen(req: Request, env: Env, zaBrisanje = false): Promise<IgracRed | null> {
  const { id, token } = nalogIzZahteva(req);
  if (!id || !token) return null;
  const red = await env.DB.prepare(
    "SELECT id, ime, avatar, token_hash, EXISTS (SELECT 1 FROM zabrane WHERE igrac_id = igraci.id) AS zabranjen, (SELECT nadimak FROM nadimci WHERE igrac_id = igraci.id) AS nadimak, EXISTS (SELECT 1 FROM imena WHERE igrac_id = igraci.id) AS javno FROM igraci WHERE id = ?",
  )
    .bind(id)
    .first<Omit<IgracRed, "javno"> & { token_hash: string; zabranjen: number; javno: number }>();
  if (!red) return null;
  const hash = await sha256(token);
  if (red.token_hash !== hash) {
    // Drugi uređaj istog igrača (posle prijave preko Google/Apple naloga) ima svoj token.
    const drugi = await env.DB.prepare("SELECT 1 AS da FROM tokeni WHERE hash = ? AND igrac_id = ?").bind(hash, id).first();
    if (!drugi) return null;
  }
  if (red.zabranjen && !zaBrisanje) throw new Zabranjen();
  return { id: red.id, ime: red.ime, avatar: red.avatar, nadimak: red.nadimak ?? null, javno: !!red.javno };
}

function noviToken(): string {
  return [...crypto.getRandomValues(new Uint8Array(24))].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Novi Kviz nalog; robot = Google-ov test uređaj (ne vidi se na listama). */
async function napraviIgraca(env: Env, ime: string, avatar: string, robot = false, zemlja: string | null = null) {
  const id = crypto.randomUUID();
  const token = noviToken();
  const upisi = [
    env.DB.prepare("INSERT INTO igraci (id, token_hash, ime, avatar, napravljen, zemlja) VALUES (?, ?, ?, ?, ?, ?)").bind(
      id,
      await sha256(token),
      ime,
      avatar,
      Date.now(),
      zemlja,
    ),
  ];
  if (robot) upisi.push(env.DB.prepare("INSERT OR IGNORE INTO roboti (igrac_id, vreme) VALUES (?, ?)").bind(id, Date.now()));
  await env.DB.batch(upisi);
  return { id, token };
}

async function novaSoba(
  env: Env,
  init: { moderatorId: string; izazov?: string; opcije?: unknown; senka?: Senka; ponovi?: number[]; sam?: boolean },
): Promise<string | null> {
  for (let pokusaj = 0; pokusaj < 5; pokusaj++) {
    const kod = noviKod();
    const soba = env.SOBA.get(env.SOBA.idFromName(kod));
    const r = await soba.fetch("https://soba/init", { method: "POST", body: JSON.stringify({ kod, ...init }) });
    if (r.ok) return kod;
  }
  return null;
}

/** Zabranjen nalog (posle prijava): sve osim brisanja naloga vraća 403. */
class Zabranjen extends Error {}

async function obradi(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const url = new URL(req.url);
  const put = url.pathname;
  const domen = domenZa(url.hostname);
  const nov = url.hostname === NOVI_DOMEN;
  // kviz.dartbyte.app ceo ide na Worker: početna i politika privatnosti (ostaje na GitHub Pages).
  if (nov && req.method === "GET" && (put === "/" || put === "/index.html")) return pocetna(env.JAVNO === "1");
  if (nov && (put === "/privacy" || put === "/privacy.html")) {
    return Response.redirect("https://dartvejder.github.io/kviz/privacy.html", 302);
  }
  const staticno =
    wellKnown(put) ??
    (req.method === "GET" && /^\/[ipd]\//.test(put)
      ? stranicaPozivnice(put, url.search, await infoPoziva(env, put), env.JAVNO === "1", nov)
      : null);
  if (staticno) {
    // Ko otvori pozivnicu u pregledaču verovatno tek instalira igru: posle instalacije
    // aplikacija po istoj IP adresi (samo otisak) nalazi poziv (vidi /api/odlozeni).
    if (staticno.headers.get("content-type")?.startsWith("text/html")) ctx.waitUntil(zapamtiPosetu(env, req, put, url.search));
    return staticno;
  }

  // Prvo otvaranje posle instalacije: poziv koji je otvoren u pregledaču sa iste adrese (do 2 sata).
  if (put === "/api/odlozeni" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const kljuc = await otisakAdrese(req);
    if (!kljuc) return json({ link: null });
    const r = await env.DB.prepare("SELECT put, vreme FROM odlozeni WHERE ip = ?").bind(kljuc).first<{ put: string; vreme: number }>();
    if (!r || Date.now() - r.vreme > ODLOZENI_ROK) return json({ link: null });
    await env.DB.batch([
      env.DB.prepare("DELETE FROM odlozeni WHERE ip = ?").bind(kljuc),
      zabeleziUpitServera(env.DB, "instalacija_preko_poziva", ""),
    ]);
    return json({ link: `https://${domen}${r.put}` });
  }

  // Analitika iz aplikacije: dnevni zbirovi događaja i dan aktivnosti igrača (vidi src/analitika.ts).
  if (put === "/api/analitika" && req.method === "POST") {
    let telo: TeloAnalitike;
    try {
      telo = (await req.json()) as TeloAnalitike;
    } catch {
      return greska("Neispravan zahtev.", 400);
    }
    const ja = telo.dnevno === true ? await prijavljen(req, env) : null;
    const upiti = upisiAnalitike(env.DB, telo, ja?.id ?? null, Date.now(), zemljaZahteva(req));
    if (upiti.length) await env.DB.batch(upiti);
    return json({ ok: true });
  }

  if (req.method === "OPTIONS") {
    return new Response(null, {
      headers: {
        "access-control-allow-origin": "*",
        "access-control-allow-methods": "GET, POST, PUT, DELETE",
        "access-control-allow-headers": "authorization, content-type",
      },
    });
  }

  // Novi igrač: vraća id i token koje aplikacija čuva.
  if (put === "/api/igraci" && req.method === "POST") {
    const telo = (await req.json().catch(() => ({}))) as {
      ime?: unknown;
      avatar?: unknown;
      robot?: unknown;
      pravila?: unknown;
    };
    // Nova aplikacija šalje i prihvaćena pravila ponašanja: ime je odmah javno (vide ga i nepoznati) i
    // proverava se po punim pravilima. Stara aplikacija: blaža provera, a nepoznati vide nadimak sa liste.
    const javno = telo.pravila === VERZIJA_PRAVILA;
    const provera = javno ? proveriIme(telo.ime) : proveriStaroIme(telo.ime);
    if ("greska" in provera) return greska(provera.greska, 400);
    const ime = provera.ime;
    const avatar = (await proveriAvatar(telo.avatar, async () => [])) === "ok" ? (telo.avatar as string) : PRVI_AVATAR;
    // Aplikacija javlja kad radi na Google-ovom test uređaju (Firebase Test Lab): takav nalog se ne vidi na listama.
    const { id, token } = await napraviIgraca(env, ime, avatar, telo.robot === true, zemljaZahteva(req));
    if (javno) {
      await env.DB.prepare("INSERT OR REPLACE INTO imena (igrac_id, pravila, potvrdjeno, promena) VALUES (?, ?, ?, 0)")
        .bind(id, VERZIJA_PRAVILA, Date.now())
        .run();
    }
    return json({ id, token, ime, avatar, javno }, 201);
  }

  // Kockica „Nasumično“: predlog imena koji niko još nema (bez prijave, jer ga traži i novi igrač).
  if (put === "/api/ime/predlog" && req.method === "GET") {
    return json({ ime: await slobodanPredlog(env.DB) });
  }

  // Nadimak za brzu igru: samo sa liste (pridev + životinja), pa nema šta da se moderiše.
  if (put === "/api/igraci/ja/nadimak" && req.method === "PUT") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { nadimak?: unknown };
    if (!validanNadimak(telo.nadimak)) return greska("Nadimak mora biti sa liste.", 400);
    await env.DB.prepare("INSERT OR REPLACE INTO nadimci (igrac_id, nadimak) VALUES (?, ?)").bind(ja.id, telo.nadimak).run();
    return json({ nadimak: telo.nadimak });
  }
  if (put === "/api/igraci/ja") {
    const ja = await prijavljen(req, env, req.method === "DELETE");
    if (!ja) return greska("Nisi prijavljen.", 401);
    if (req.method === "GET") {
      const [veze, ime, promena] = await env.DB.batch([
        env.DB.prepare("SELECT provajder FROM veze_naloga WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("SELECT 1 AS da FROM preimenovanja WHERE igrac_id = ? AND reseno = 0").bind(ja.id),
        env.DB.prepare("SELECT promena FROM imena WHERE igrac_id = ?").bind(ja.id),
      ]);
      const poslednja = (promena.results[0] as { promena?: number } | undefined)?.promena ?? 0;
      // promeniIme: ime je sakriveno posle prijava, aplikacija traži novo.
      return json({
        ...ja,
        prijave: (veze.results as { provajder: string }[]).map((v) => v.provajder),
        promeniIme: ime.results.length > 0,
        // Do kada ime ne može ponovo da se promeni (jednom u 24 h); 0 = može odmah.
        imeDo: poslednja && poslednja + PAUZA_PROMENE > Date.now() ? poslednja + PAUZA_PROMENE : 0,
        ...(admini(env).includes(ja.id) ? { admin: true } : {}),
      });
    }
    if (req.method === "PUT") {
      const telo = (await req.json().catch(() => ({}))) as { ime?: unknown; avatar?: unknown; pravila?: unknown };
      // pravila = nova aplikacija: ime postaje javno (prvi put: igrač je prihvatio pravila ponašanja).
      const potvrdi = telo.pravila === VERZIJA_PRAVILA;
      const strogo = potvrdi || ja.javno;
      let ime = ja.ime;
      if (telo.ime !== undefined) {
        const provera = strogo ? proveriIme(telo.ime) : proveriStaroIme(telo.ime);
        // Staro ime (od pre pravila) koje igrač samo potvrđuje ne mora da prođe nova pravila o dužini i znakovima,
        // ali mora filter psovki.
        if ("greska" in provera) {
          const isto = typeof telo.ime === "string" && telo.ime.trim() === ja.ime;
          const blago = isto ? proveriStaroIme(telo.ime) : provera;
          if ("greska" in blago) return greska(blago.greska, 400);
        } else ime = provera.ime;
      }
      let avatar = ja.avatar;
      if (telo.avatar !== undefined && telo.avatar !== ja.avatar) {
        const p = await proveriAvatar(telo.avatar, () => znackeIgraca(env, ja.id));
        if (p === "zakljucan") return greska("Ovaj avatar se osvaja značkom.", 403);
        if (p === "ok") avatar = telo.avatar as string;
      }
      const sad = Date.now();
      const red = await env.DB.batch([
        env.DB.prepare("SELECT promena FROM imena WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("SELECT 1 AS da FROM preimenovanja WHERE igrac_id = ? AND reseno = 0").bind(ja.id),
      ]);
      const poslednja = (red[0].results[0] as { promena?: number } | undefined)?.promena ?? 0;
      const posleprijava = red[1].results.length > 0;
      const promenjeno = ime !== ja.ime;
      // Dobrovoljna promena javnog imena: najviše jednom u 24 h (ne važi kad je ime sakriveno posle prijava).
      if (promenjeno && ja.javno && !posleprijava && poslednja && sad - poslednja < PAUZA_PROMENE) {
        const sati = Math.ceil((poslednja + PAUZA_PROMENE - sad) / 3600_000);
        return json({ greska: `Ime možeš ponovo da promeniš za ${sati} h.`, imeDo: poslednja + PAUZA_PROMENE }, 429);
      }
      const upisi = [
        env.DB.prepare("UPDATE igraci SET ime = ?, avatar = ? WHERE id = ?").bind(ime, avatar, ja.id),
        env.DB.prepare("UPDATE preimenovanja SET reseno = 1 WHERE igrac_id = ? AND reseno = 0").bind(ja.id),
      ];
      if (potvrdi && !ja.javno) {
        upisi.push(
          env.DB.prepare("INSERT OR REPLACE INTO imena (igrac_id, pravila, potvrdjeno, promena) VALUES (?, ?, ?, ?)").bind(
            ja.id,
            VERZIJA_PRAVILA,
            sad,
            0,
          ),
        );
      } else if (ja.javno && promenjeno) {
        upisi.push(env.DB.prepare("UPDATE imena SET promena = ? WHERE igrac_id = ?").bind(posleprijava ? 0 : sad, ja.id));
      }
      await env.DB.batch(upisi);
      return json({ ...ja, ime, avatar, javno: ja.javno || potvrdi });
    }
    // "Obriši nalog" (traže Google Play i App Store).
    if (req.method === "DELETE") {
      await env.DB.batch([
        env.DB.prepare("DELETE FROM rezultati WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM odigrano WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM nadimci WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM imena WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM statistika WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM izazov WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM prijave WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM roboti WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM znacke WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM veze_naloga WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM tokeni WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM pozivi WHERE kome = ? OR od = ?").bind(ja.id, ja.id),
        env.DB.prepare("DELETE FROM push_kljucevi WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM push_iskljuceno WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM push_ukljuceno WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM oznake WHERE ko = ? OR sa = ?").bind(ja.id, ja.id),
        env.DB.prepare("DELETE FROM prijateljstva WHERE a = ? OR b = ?").bind(ja.id, ja.id),
        env.DB.prepare("DELETE FROM raskidi WHERE ko = ? OR sa = ?").bind(ja.id, ja.id),
        env.DB.prepare("DELETE FROM licni_linkovi WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM prijave_igraca WHERE prijavio = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM odluke_prijava WHERE prijavio = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM zahtevi WHERE od = ? OR kome = ?").bind(ja.id, ja.id),
        env.DB.prepare("DELETE FROM preimenovanja WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM zabrane WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM poruke WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM aktivnost WHERE igrac_id = ?").bind(ja.id),
        env.DB.prepare("DELETE FROM igraci WHERE id = ?").bind(ja.id),
      ]);
      return json({ obrisan: true });
    }
  }

  // Prijava preko Google/Apple naloga (opciona): čuva Kviz nalog ili ga vraća na novom telefonu.
  // Vraća stanje: "povezan" (ovaj nalog je sada sačuvan), "vec" (već je bio), "vracen" (Google/Apple
  // nalog već čuva drugi Kviz nalog: novi token za njega), "nov" (bez naloga na telefonu: napravljen nov).
  if (put === "/api/prijava" && req.method === "POST") {
    const telo = (await req.json().catch(() => ({}))) as { provajder?: unknown; id_token?: unknown; ime?: unknown; avatar?: unknown };
    const provajder = telo.provajder === "google" || telo.provajder === "apple" ? (telo.provajder as Provajder) : null;
    if (!provajder || typeof telo.id_token !== "string" || telo.id_token.length > 8192) return greska("Neispravna prijava.", 400);
    let identitet;
    try {
      identitet = await proveriIdToken(provajder, telo.id_token, env);
    } catch (e) {
      if (e instanceof PrijavaGreska) return greska(e.message, e.status);
      throw e;
    }
    const ja = await prijavljen(req, env);
    const veza = await env.DB.prepare(
      "SELECT v.igrac_id, i.ime, i.avatar FROM veze_naloga v JOIN igraci i ON i.id = v.igrac_id WHERE v.provajder = ? AND v.sub = ?",
    )
      .bind(provajder, identitet.sub)
      .first<{ igrac_id: string; ime: string; avatar: string }>();
    if (veza && ja?.id === veza.igrac_id) return json({ stanje: "vec", ...ja });
    if (veza) {
      const token = noviToken();
      await env.DB.prepare("INSERT INTO tokeni (hash, igrac_id, napravljen) VALUES (?, ?, ?)")
        .bind(await sha256(token), veza.igrac_id, Date.now())
        .run();
      return json({ stanje: "vracen", id: veza.igrac_id, token, ime: veza.ime, avatar: veza.avatar });
    }
    let nalog: { id: string; token?: string; ime: string; avatar: string };
    let stanje: string;
    if (ja) {
      nalog = ja;
      stanje = "povezan";
    } else {
      // Ime sa Google/Apple naloga nije javno: nepoznati ga ne vide dok ga igrač sam ne potvrdi.
      const provera = proveriStaroIme(telo.ime ?? identitet.ime);
      const ime = "ime" in provera ? provera.ime : "Igrač";
      const avatar = (await proveriAvatar(telo.avatar, async () => [])) === "ok" ? (telo.avatar as string) : PRVI_AVATAR;
      nalog = { ...(await napraviIgraca(env, ime, avatar, false, zemljaZahteva(req))), ime, avatar };
      stanje = "nov";
    }
    await env.DB.batch([
      // Jedan Kviz nalog ima najviše jedan nalog istog provajdera; obrisana veza (nalog obrisan) se zamenjuje.
      env.DB.prepare("DELETE FROM veze_naloga WHERE (igrac_id = ? AND provajder = ?) OR (provajder = ? AND sub = ?)").bind(
        nalog.id,
        provajder,
        provajder,
        identitet.sub,
      ),
      env.DB.prepare("INSERT INTO veze_naloga (provajder, sub, igrac_id, povezan) VALUES (?, ?, ?, ?)").bind(
        provajder,
        identitet.sub,
        nalog.id,
        Date.now(),
      ),
    ]);
    return json({ stanje, ...nalog }, stanje === "nov" ? 201 : 200);
  }

  // Push ključ telefona (FCM): POST ga prijavljuje, DELETE odjavljuje (isključen push ili odjava).
  if (put === "/api/push" && (req.method === "POST" || req.method === "DELETE")) {
    const telo = (await req.json().catch(() => ({}))) as {
      token?: unknown;
      platforma?: unknown;
      izazov?: unknown;
      pozivi?: unknown;
      vece?: unknown;
      ulazak?: unknown;
    };
    const token = ispravanPushToken(telo.token);
    if (!token) return greska("Neispravan push ključ.", 400);
    if (req.method === "DELETE") {
      await env.DB.prepare("DELETE FROM push_kljucevi WHERE token = ?").bind(token).run();
      return json({ ok: true });
    }
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const platforma = PLATFORME.includes(telo.platforma as (typeof PLATFORME)[number]) ? (telo.platforma as string) : "android";
    const sad = Date.now();
    // Upis samo kad je ključ nov, prešao na drugi nalog, ili nije osvežen nedelju dana.
    await env.DB.prepare(
      `INSERT INTO push_kljucevi (token, igrac_id, platforma, azuriran) VALUES (?, ?, ?, ?)
       ON CONFLICT(token) DO UPDATE SET igrac_id = excluded.igrac_id, platforma = excluded.platforma, azuriran = excluded.azuriran
       WHERE push_kljucevi.igrac_id != excluded.igrac_id OR push_kljucevi.azuriran < ?`,
    )
      .bind(token, ja.id, platforma, sad, sad - 7 * 24 * 60 * 60 * 1000)
      .run();
    // Koje vrste pusha je igrač isključio (novija aplikacija šalje oba izbora; starija samo ključ,
    // i to samo dok je jutarnji push uključen, pa tada ništa nije isključeno).
    const izbori = (["izazov", "pozivi", "vece"] as const).filter((v) => typeof telo[v] === "boolean");
    if (izbori.length) {
      await env.DB.batch(
        izbori.map((v) =>
          telo[v]
            ? env.DB.prepare("DELETE FROM push_iskljuceno WHERE igrac_id = ? AND vrsta = ?").bind(ja.id, v)
            : env.DB.prepare("INSERT OR IGNORE INTO push_iskljuceno (igrac_id, vrsta) VALUES (?, ?)").bind(ja.id, v),
        ),
      );
    }
    // "Prijatelj je otvorio Kviz" je podrazumevano isključeno: pamti se ko ga je uključio.
    if (typeof telo.ulazak === "boolean") {
      await env.DB.prepare(
        telo.ulazak
          ? "INSERT OR IGNORE INTO push_ukljuceno (igrac_id, vrsta) VALUES (?, 'ulazak')"
          : "DELETE FROM push_ukljuceno WHERE igrac_id = ? AND vrsta = 'ulazak'",
      )
        .bind(ja.id)
        .run();
    }
    return json({ ok: true });
  }

  // Moja statistika: ukupno i po oblastima.
  if (put === "/api/igraci/ja/statistika" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const [ukupno, oblasti] = await env.DB.batch([
      env.DB.prepare(
        "SELECT COUNT(*) AS partija, COALESCE(SUM(poeni), 0) AS poena, COALESCE(MAX(poeni), 0) AS najvise FROM rezultati WHERE igrac_id = ?",
      ).bind(ja.id),
      env.DB.prepare("SELECT oblast, tacnih, ukupno FROM statistika WHERE igrac_id = ? ORDER BY ukupno DESC").bind(ja.id),
    ]);
    return json({ ...(ukupno.results[0] as object), oblasti: oblasti.results });
  }

  // Moje značke i spisak svih.
  if (put === "/api/igraci/ja/znacke" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare("SELECT znacka, vreme FROM znacke WHERE igrac_id = ?").bind(ja.id).all();
    return json({ sve: ZNACKE, moje: r.results });
  }

  // Krug prijatelja (tabela prijateljstva), poslednji prvi, uz moj privatni nadimak (oznaka) za svakog.
  if (put === "/api/prijatelji" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const [krug, zajedno] = await env.DB.batch([
      env.DB.prepare(
        `SELECT i.id, i.ime, i.avatar, COALESCE(p.vreme, 0) AS dodat, o.tekst AS oznaka FROM (${KRUG}) k JOIN igraci i ON i.id = k.id
         LEFT JOIN prijateljstva p ON (p.a = ?1 AND p.b = i.id) OR (p.b = ?1 AND p.a = i.id)
         LEFT JOIN oznake o ON o.ko = ?1 AND o.sa = i.id`,
      ).bind(ja.id),
      env.DB.prepare(
        `SELECT o.igrac_id AS id, COUNT(*) AS partija, MAX(o.kraj) AS poslednja
         FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id != m.igrac_id
         WHERE m.igrac_id = ? AND m.igra_id NOT IN (SELECT igra_id FROM nasumicne_igre) GROUP BY o.igrac_id`,
      ).bind(ja.id),
    ]);
    const igrali = new Map((zajedno.results as { id: string; partija: number; poslednja: number }[]).map((r) => [r.id, r]));
    const lista = (krug.results as { id: string; ime: string; avatar: string; dodat: number; oznaka: string | null }[])
      .map((r) => ({
        id: r.id,
        ime: r.ime,
        avatar: r.avatar,
        ...(r.oznaka ? { oznaka: r.oznaka } : {}),
        partija: igrali.get(r.id)?.partija ?? 0,
        poslednja: Math.max(igrali.get(r.id)?.poslednja ?? 0, r.dodat),
      }))
      .sort((a, b) => b.poslednja - a.poslednja)
      .slice(0, 200);
    return json({ lista });
  }

  // Lični link ili kod "Dodaj me u Kviz": { licni } = otvorio sam nečiji lični link (ili ukucao kod) i
  // dodirnuo "Dodaj". Vlasnik ga je svesno podelio, pa nema čekanja na prihvatanje, ali najviše
  // LICNI_DNEVNO novih prijatelja dnevno preko njegovog koda. { kod, od } (ulazak u sobu preko linka)
  // od 2026-12-06 više ne pravi prijatelja: starije aplikacije ga i dalje šalju, odgovor je dodat: false.
  if (put === "/api/prijatelji" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { licni?: unknown };
    if (typeof telo.licni !== "string") return json({ dodat: false });
    const kod = telo.licni.toUpperCase().replace(/[\s-]/g, "");
    if (!LICNI_REGEX.test(kod)) return greska("Pogrešan kod.", 400);
    const r = await env.DB.prepare("SELECT igrac_id FROM licni_linkovi WHERE kod = ?").bind(kod).first<{ igrac_id: string }>();
    if (!r) return greska("Kod ne postoji ili više ne važi.", 404);
    const drugi = r.igrac_id;
    if (drugi === ja.id) return json({ dodat: false, poruka: "To je tvoj kod." });
    const [a, b] = par(ja.id, drugi);
    const [blok, ime, vec, danas] = await env.DB.batch([
      env.DB.prepare("SELECT blok FROM raskidi WHERE ko = ? AND sa = ?").bind(drugi, ja.id),
      env.DB.prepare("SELECT id, ime, avatar FROM igraci WHERE id = ?").bind(drugi),
      env.DB.prepare("SELECT 1 AS da FROM prijateljstva WHERE a = ? AND b = ?").bind(a, b),
      env.DB.prepare(
        "SELECT COUNT(*) AS n FROM prijateljstva WHERE (a = ?1 OR b = ?1) AND izvor = 'licni' AND vreme > ?2",
      ).bind(drugi, Date.now() - DAN_MS),
    ]);
    const on = ime.results[0] as IgracRed | undefined;
    if (!on) return greska("Igrač više ne postoji.", 404);
    // Ako me je on uklonio, njegov izbor ostaje (link ne vraća vidljivost bez njegove volje).
    if (blok.results.length) return json({ dodat: false });
    if (!vec.results.length && ((danas.results[0] as { n: number } | undefined)?.n ?? 0) >= LICNI_DNEVNO) {
      return greska("Ovaj kod je danas već iskorišćen previše puta. Probaj sutra ili zamoli prijatelja za novi.", 429);
    }
    const [novo] = await env.DB.batch([
      env.DB.prepare("INSERT OR IGNORE INTO prijateljstva (a, b, vreme, izvor) VALUES (?, ?, ?, 'licni')").bind(a, b, Date.now()),
      // Dodao sam ga svesno: moje ranije uklanjanje te osobe više ne važi.
      env.DB.prepare("DELETE FROM raskidi WHERE ko = ? AND sa = ?").bind(ja.id, drugi),
    ]);
    // Vlasnik koda saznaje da ga je neko dodao (i kad je on odavno izašao iz igre).
    if (novo.meta.changes) {
      ctx.waitUntil(
        pushIgracima(env, [drugi], "pozivi", {
          naslov: "Novi prijatelj 🎉",
          tekst: `${emojiAvatara(ja.avatar)} ${ja.ime} te je dodao za prijatelja. Pozovi ga u igru!`,
          podaci: { tip: "prijatelj", id: ja.id },
          tag: `prijatelj-${ja.id}`,
        }).then(() => undefined),
      );
    }
    return json({ dodat: true, novo: !!novo.meta.changes, prijatelj: on });
  }

  // Ko je vlasnik ličnog koda (pre dodira "Dodaj"): ime, avatar i da li smo već prijatelji.
  const licniPregled = put.match(/^\/api\/licni\/([A-Za-z0-9-]{8,9})$/);
  if (licniPregled && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const kod = licniPregled[1].toUpperCase().replace("-", "");
    if (!LICNI_REGEX.test(kod)) return greska("Pogrešan kod.", 400);
    const r = await env.DB.prepare(
      `SELECT i.id, i.ime, i.avatar, (SELECT 1 FROM (${KRUG}) WHERE id = i.id) AS prijatelj
       FROM licni_linkovi l JOIN igraci i ON i.id = l.igrac_id WHERE l.kod = ?2`,
    )
      .bind(ja.id, kod)
      .first<{ id: string; ime: string; avatar: string; prijatelj: number | null }>();
    if (!r) return greska("Kod ne postoji ili više ne važi.", 404);
    return json({ id: r.id, ime: r.ime, avatar: r.avatar, prijatelj: !!r.prijatelj, ja: r.id === ja.id });
  }

  // Privatni nadimak prijatelja ("Ana sestra"); prazan tekst ga briše.
  const oznaka = put.match(/^\/api\/prijatelji\/([\w-]{1,64})\/oznaka$/);
  if (oznaka && req.method === "PUT") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const tekst = cistaOznaka(((await req.json().catch(() => ({}))) as { tekst?: unknown }).tekst);
    if (tekst === null) return greska("Pogrešan nadimak.", 400);
    await (tekst
      ? env.DB.prepare(
          "INSERT INTO oznake (ko, sa, tekst) VALUES (?, ?, ?) ON CONFLICT (ko, sa) DO UPDATE SET tekst = excluded.tekst",
        ).bind(ja.id, oznaka[1], tekst)
      : env.DB.prepare("DELETE FROM oznake WHERE ko = ? AND sa = ?").bind(ja.id, oznaka[1])
    ).run();
    return json({ ok: true, oznaka: tekst || null });
  }

  // Brza igra sa nepoznatima: POST čeka u redu (do 12 s) i vraća kod sobe ili null; DELETE odustaje.
  if (put === "/api/brza" && (req.method === "POST" || req.method === "DELETE")) {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const red = env.RED.get(env.RED.idFromName("red"));
    const upit = new URLSearchParams({ id: ja.id, avatar: ja.avatar, nadimak: javnoIme(ja) });
    const r = await red.fetch(`https://red/${req.method === "POST" ? "udji" : "odustani"}?${upit}`);
    return json(await r.json());
  }

  // Ko je sada u Kvizu (na početnom ekranu): prijatelji sa imenom, ostali samo avatar i nadimak, i to
  // samo ako su uključili "Dostupan za brzu igru". Blokirani se ne vide ni u jednom smeru.
  if (put === "/api/prisutni" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const red = env.RED.get(env.RED.idFromName("red"));
    const { lista } = (await (await red.fetch("https://red/prisutni")).json()) as { lista: Prisutan[] };
    const drugi = lista.filter((p) => p.id !== ja.id);
    if (!drugi.length) return json(podeliPrisutne([], new Set(), new Set()));
    const [krug, blok] = await env.DB.batch([
      env.DB.prepare(`SELECT id FROM (${KRUG})`).bind(ja.id),
      env.DB.prepare(
        "SELECT sa AS id FROM raskidi WHERE ko = ?1 AND blok = 1 UNION SELECT ko FROM raskidi WHERE sa = ?1 AND blok = 1",
      ).bind(ja.id),
    ]);
    const ids = (r: D1Result) => new Set((r.results as { id: string }[]).map((x) => x.id));
    return json(podeliPrisutne(drugi, ids(krug), ids(blok)));
  }

  // Igra protiv senke (kad brza igra ne nađe protivnika): nasumičan snimak drugog igrača iz poslednjih
  // 30 dana (ne nekoga koga sam blokirao ili ko je blokirao mene). Vraća kod nove sobe i ko je senka.
  if (put === "/api/senka" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    // { id }: duel, tačno taj snimak (poslao ga je prijatelj linkom "Pobedi moj rezultat").
    const telo = (await req.json().catch(() => ({}))) as { id?: unknown };
    const duelId = typeof telo.id === "number" && Number.isInteger(telo.id) ? telo.id : null;
    if (duelId !== null) {
      const vec = await env.DB.prepare("SELECT 1 AS da FROM dueli WHERE snimak = ? AND igrac_id = ? AND odigran IS NOT NULL")
        .bind(duelId, ja.id)
        .first();
      if (vec) return greska("Ovaj duel si već odigrao.", 409);
    }
    const r = await env.DB.prepare(
      `SELECT s.id, s.igrac_id, s.nadimak, s.avatar, s.pitanja, s.odgovori, s.vreme, s.poeni, i.ime, i.avatar AS pravi_avatar
       FROM senke s JOIN igraci i ON i.id = s.igrac_id
       WHERE s.igrac_id != ?1 AND s.kraj > ?2 ${duelId !== null ? "AND s.id = ?3" : "AND ?3 IS NULL"}
         AND s.igrac_id NOT IN (SELECT sa FROM raskidi WHERE ko = ?1 AND blok = 1)
         AND s.igrac_id NOT IN (SELECT ko FROM raskidi WHERE sa = ?1 AND blok = 1)
         AND s.igrac_id NOT IN (SELECT igrac_id FROM zabrane)
       ORDER BY RANDOM() LIMIT 1`,
    )
      .bind(ja.id, Date.now() - ZIVOT_SENKE, duelId)
      .first<{
        id: number;
        igrac_id: string;
        nadimak: string;
        avatar: string;
        pitanja: string;
        odgovori: string;
        vreme: number;
        poeni: number;
        ime: string;
        pravi_avatar: string;
      }>();
    if (!r && duelId !== null) return greska("Ovaj duel je istekao (važi 30 dana) ili je tvoj.", 404);
    if (!r) return greska("Još nema snimljenih partija za igru protiv senke.", 404);
    const senka: Senka = {
      id: r.id,
      nadimak: duelId !== null ? r.ime : r.nadimak,
      avatar: duelId !== null ? r.pravi_avatar : r.avatar,
      pitanja: JSON.parse(r.pitanja),
      odgovori: JSON.parse(r.odgovori),
      vreme: r.vreme,
      ...(duelId !== null ? { duel: { igracId: r.igrac_id, ime: r.ime, poeni: poeniBezBonusa(r.odgovori) } } : {}),
    };
    const kod = await novaSoba(env, { moderatorId: ja.id, senka });
    if (!kod) return greska("Pokušaj ponovo.", 503);
    return json({ kod, senka: { ime: senka.nadimak, avatar: senka.avatar } }, 201);
  }

  // Međusobni skor sa prijateljem: partije u kojima smo oboje igrali i ko je imao više poena.
  const medju = put.match(/^\/api\/medjusobno\/([\w-]{1,64})$/);
  if (medju && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare(
      `SELECT COUNT(*) AS partija, COALESCE(SUM(m.poeni > o.poeni), 0) AS ja, COALESCE(SUM(o.poeni > m.poeni), 0) AS on_
       FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id = ?2 WHERE m.igrac_id = ?1`,
    )
      .bind(ja.id, medju[1])
      .first<{ partija: number; ja: number; on_: number }>();
    return json({ partija: r?.partija ?? 0, ja: r?.ja ?? 0, on: r?.on_ ?? 0 });
  }

  // Nedavni igrači (iz bilo koje partije u poslednjih 30 dana) koji mi još nisu prijatelji: avatar i
  // ime, i da li sam im već poslao zahtev (zahtev) ili oni meni (meni). Odatle se šalje zahtev.
  if (put === "/api/nedavni" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare(
      `SELECT o.igrac_id AS id, i.avatar, ${SQL_JAVNO_IME} AS nadimak, MAX(o.kraj) AS poslednja, COUNT(*) AS partija,
              (SELECT stanje FROM zahtevi WHERE od = ?1 AND kome = o.igrac_id) AS zahtev,
              (SELECT stanje FROM zahtevi WHERE od = o.igrac_id AND kome = ?1) AS meni
       FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id != m.igrac_id
       JOIN igraci i ON i.id = o.igrac_id LEFT JOIN nadimci n ON n.igrac_id = o.igrac_id
       LEFT JOIN imena im ON im.igrac_id = o.igrac_id
       WHERE m.igrac_id = ?1 AND m.kraj > ?2
         AND o.igrac_id NOT IN (${KRUG})
         AND o.igrac_id NOT IN (SELECT igrac_id FROM roboti)
         AND o.igrac_id NOT IN (SELECT sa FROM raskidi WHERE ko = ?1)
         AND o.igrac_id NOT IN (SELECT ko FROM raskidi WHERE sa = ?1 AND blok = 1)
       GROUP BY o.igrac_id ORDER BY poslednja DESC LIMIT 30`,
    )
      .bind(ja.id, Date.now() - NEDAVNO)
      .all<{
        id: string;
        avatar: string;
        nadimak: string | null;
        poslednja: number;
        partija: number;
        zahtev: number | null;
        meni: number | null;
      }>();
    return json({
      lista: r.results.map(({ nadimak: n, ...x }) => ({ ...x, ime: n ?? nadimak(x.id) })),
    });
  }

  // Zahtevi za prijateljstvo (dugme "+ Dodaj" na kraju partije, "Dodaj sve" domaćina, lista Nedavni):
  // jedan po paru, zauvek. Ako je i on meni već poslao zahtev, odmah smo prijatelji.
  if (put === "/api/zahtevi" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { kod?: unknown; kome?: unknown };
    const kod = typeof telo.kod === "string" ? telo.kod.toUpperCase() : "";
    const kome = typeof telo.kome === "string" && telo.kome.length <= 64 ? telo.kome : "";
    if (!kome || kome === ja.id || (kod && !KOD_REGEX.test(kod))) return greska("Pogrešan zahtev.", 400);
    if (kod) {
      // Oboje moraju da budu (ili da su bili) u istoj sobi.
      const soba = env.SOBA.get(env.SOBA.idFromName(kod));
      for (const id of [ja.id, kome]) {
        const r = await soba.fetch(`https://soba/pregled?id=${encodeURIComponent(id)}`);
        if (!r.ok) return greska("Soba je istekla.", 404);
        if (!((await r.json()) as { ja: boolean }).ja) return greska("Niste u istoj sobi.", 403);
      }
    } else {
      // Sa liste "Nedavni igrači": morali ste da igrate zajedno u poslednjih 30 dana.
      const zajedno = await env.DB.prepare(
        `SELECT 1 AS da FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id
         WHERE m.igrac_id = ? AND o.igrac_id = ? AND m.kraj > ? LIMIT 1`,
      )
        .bind(ja.id, kome, Date.now() - NEDAVNO)
        .first();
      if (!zajedno) return greska("Niste igrali zajedno u poslednjih 30 dana.", 403);
    }
    const sad = Date.now();
    const [poslato, vec] = await env.DB.batch([
      env.DB.prepare("SELECT COUNT(*) AS n FROM zahtevi WHERE od = ? AND vreme > ?").bind(ja.id, sad - 3600_000),
      env.DB.prepare(`SELECT 1 AS da FROM (${KRUG}) WHERE id = ?2`).bind(ja.id, kome),
    ]);
    if (vec.results.length) return json({ poslat: false, vec: true, poruka: "Već ste prijatelji." });
    if (((poslato.results[0] as { n: number } | undefined)?.n ?? 0) >= ZAHTEVA_NA_SAT) {
      return greska("Poslao si mnogo zahteva. Probaj ponovo za sat.", 429);
    }
    const [, , protivZahtev, blok] = await env.DB.batch([
      env.DB.prepare("INSERT OR IGNORE INTO zahtevi (od, kome, stanje, vreme) VALUES (?, ?, 0, ?)").bind(ja.id, kome, sad),
      // Svesno ga dodajem: moje ranije uklanjanje te osobe više ne važi (blokada se ne dira).
      env.DB.prepare("DELETE FROM raskidi WHERE ko = ? AND sa = ? AND blok = 0").bind(ja.id, kome),
      env.DB.prepare("SELECT stanje FROM zahtevi WHERE od = ? AND kome = ?").bind(kome, ja.id),
      env.DB.prepare("SELECT 1 AS da FROM raskidi WHERE ko = ? AND sa = ? AND blok = 1").bind(kome, ja.id),
    ]);
    const moj = await env.DB.prepare("SELECT stanje, vreme FROM zahtevi WHERE od = ? AND kome = ?")
      .bind(ja.id, kome)
      .first<{ stanje: number; vreme: number }>();
    if (moj && moj.vreme !== sad) return json({ poslat: false, poruka: "Zahtev ovom igraču je već poslat." });
    // I on je meni poslao zahtev: oboje žele, odmah ste prijatelji.
    if ((protivZahtev.results[0] as { stanje: number } | undefined)?.stanje === 0) {
      const [a, b] = par(ja.id, kome);
      await env.DB.batch([
        env.DB.prepare("UPDATE zahtevi SET stanje = 1 WHERE (od = ? AND kome = ?) OR (od = ? AND kome = ?)").bind(ja.id, kome, kome, ja.id),
        env.DB.prepare("INSERT OR IGNORE INTO prijateljstva (a, b, vreme, izvor) VALUES (?, ?, ?, 'zahtev')").bind(a, b, sad),
        env.DB.prepare("DELETE FROM raskidi WHERE ko = ? AND sa = ?").bind(ja.id, kome),
      ]);
      ctx.waitUntil(javiNovogPrijatelja(env, kome, ja));
      return json({ poslat: true, prijatelji: true }, 201);
    }
    if (!blok.results.length) {
      ctx.waitUntil(
        pushIgracima(env, [kome], "pozivi", {
          naslov: "Zahtev za prijateljstvo",
          tekst: `${emojiAvatara(ja.avatar)} ${javnoIme(ja)} želi da ti bude prijatelj.`,
          podaci: { tip: "zahtev" },
          tag: `zahtev-${ja.id}`,
        }),
      );
    }
    return json({ poslat: true }, 201);
  }
  if (put === "/api/zahtevi" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare(
      `SELECT i.id, i.avatar, ${SQL_JAVNO_IME} AS nadimak, z.vreme FROM zahtevi z JOIN igraci i ON i.id = z.od
       LEFT JOIN nadimci n ON n.igrac_id = i.id LEFT JOIN imena im ON im.igrac_id = i.id
       WHERE z.kome = ? AND z.stanje = 0 AND z.od NOT IN (SELECT sa FROM raskidi WHERE ko = ? AND blok = 1)
       ORDER BY z.vreme DESC LIMIT 20`,
    )
      .bind(ja.id, ja.id)
      .all<{ id: string; avatar: string; nadimak: string | null; vreme: number }>();
    return json({ lista: r.results.map(({ nadimak: n, ...x }) => ({ ...x, ime: n ?? nadimak(x.id) })) });
  }
  const zahtev = put.match(/^\/api\/zahtevi\/([\w-]{1,64})\/(prihvati|odbij)$/);
  if (zahtev && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const od = zahtev[1];
    const prihvati = zahtev[2] === "prihvati";
    const r = await env.DB.prepare("UPDATE zahtevi SET stanje = ? WHERE od = ? AND kome = ? AND stanje = 0")
      .bind(prihvati ? 1 : 2, od, ja.id)
      .run();
    if (!r.meta.changes) return greska("Zahtev više ne važi.", 404);
    if (!prihvati) return json({ ok: true });
    const [a, b] = par(ja.id, od);
    await env.DB.batch([
      env.DB.prepare("INSERT OR IGNORE INTO prijateljstva (a, b, vreme, izvor) VALUES (?, ?, ?, 'zahtev')").bind(a, b, Date.now()),
      env.DB.prepare("DELETE FROM raskidi WHERE ko = ? AND sa = ?").bind(ja.id, od),
    ]);
    const on = await env.DB.prepare("SELECT id, ime, avatar FROM igraci WHERE id = ?").bind(od).first<IgracRed>();
    ctx.waitUntil(javiNovogPrijatelja(env, od, ja));
    return json({ ok: true, prijatelj: on });
  }

  // Moj lični link "Dodaj me u Kviz" (pravi se prvi put kad zatražim).
  // { novi: true }: "Napravi novi kod", stari prestaje da važi (postojeći prijatelji ostaju).
  if (put === "/api/licni-link" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { novi?: unknown };
    if (telo.novi === true) await env.DB.prepare("DELETE FROM licni_linkovi WHERE igrac_id = ?").bind(ja.id).run();
    let r = await env.DB.prepare("SELECT kod FROM licni_linkovi WHERE igrac_id = ?").bind(ja.id).first<{ kod: string }>();
    for (let i = 0; !r && i < 5; i++) {
      await env.DB.prepare("INSERT OR IGNORE INTO licni_linkovi (kod, igrac_id) VALUES (?, ?)").bind(noviLicniKod(), ja.id).run();
      r = await env.DB.prepare("SELECT kod FROM licni_linkovi WHERE igrac_id = ?").bind(ja.id).first<{ kod: string }>();
    }
    if (!r) return greska("Pokušaj ponovo.", 503);
    return json({ kod: r.kod, link: `https://${domen}/p/${r.kod}` });
  }

  // Uklonjeni i blokirani: spisak, novo uklanjanje (blok = i ne ulazi u moje sobe), vraćanje.
  if (put === "/api/raskidi" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare(
      "SELECT i.id, i.ime, i.avatar, r.blok, r.vreme FROM raskidi r JOIN igraci i ON i.id = r.sa WHERE r.ko = ? ORDER BY r.vreme DESC LIMIT 200",
    )
      .bind(ja.id)
      .all();
    return json({ lista: r.results });
  }
  if (put === "/api/raskidi" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { id?: unknown; blok?: unknown };
    const id = typeof telo.id === "string" && telo.id.length <= 64 ? telo.id : "";
    if (!id || id === ja.id) return greska("Pogrešan igrač.", 400);
    const [a, b] = par(ja.id, id);
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO raskidi (ko, sa, blok, vreme) VALUES (?, ?, ?, ?)
         ON CONFLICT (ko, sa) DO UPDATE SET blok = excluded.blok, vreme = excluded.vreme`,
      ).bind(ja.id, id, telo.blok === true ? 1 : 0, Date.now()),
      env.DB.prepare("DELETE FROM prijateljstva WHERE a = ? AND b = ?").bind(a, b),
      env.DB.prepare("DELETE FROM pozivi WHERE (kome = ? AND od = ?) OR (kome = ? AND od = ?)").bind(ja.id, id, id, ja.id),
    ]);
    return json({ ok: true }, 201);
  }
  const raskid = put.match(/^\/api\/raskidi\/([\w-]{1,64})$/);
  if (raskid && req.method === "DELETE") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    await env.DB.prepare("DELETE FROM raskidi WHERE ko = ? AND sa = ?").bind(ja.id, raskid[1]).run();
    return json({ ok: true });
  }

  // Prijava igrača (uvredljivo ime, ponašanje); jedna po paru, nova zamenjuje staru.
  const prijavaIgraca = put.match(/^\/api\/igraci\/([\w-]{1,64})\/prijava$/);
  if (prijavaIgraca && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { razlog?: unknown; napomena?: unknown };
    const razlog = RAZLOZI_IGRACA.find((x) => x === telo.razlog);
    if (!razlog) return greska("Izaberi razlog.", 400);
    const napomena = typeof telo.napomena === "string" ? telo.napomena.replace(/[\u0000-\u001f]/g, " ").trim().slice(0, 300) : "";
    const id = prijavaIgraca[1];
    if (id === ja.id) return greska("Pogrešan igrač.", 400);
    await env.DB.prepare(
      `INSERT INTO prijave_igraca (igrac_id, prijavio, razlog, napomena, vreme) VALUES (?, ?, ?, ?, ?)
       ON CONFLICT (igrac_id, prijavio) DO UPDATE SET razlog = excluded.razlog, napomena = excluded.napomena, vreme = excluded.vreme`,
    )
      .bind(id, ja.id, razlog, napomena, Date.now())
      .run();
    javiAdminu(env, ctx, ja, `prijavio je igrača (${razlog})`);
    // Automatska zaštita: ime koje su prijavila 3 različita igrača (posle poslednjeg sakrivanja) odmah
    // postaje "Igrač", a igrač bira novo. Admin to vidi u jutarnjem izveštaju. Broje se samo prijave
    // od naloga starijih od dan i sa bar 3 odigrane partije, da novi nalozi ne mogu da skinu nečije ime.
    if (razlog === "ime") {
      const n = await env.DB.prepare(
        `SELECT COUNT(*) AS n FROM prijave_igraca p JOIN igraci k ON k.id = p.prijavio
         WHERE p.igrac_id = ?1 AND p.razlog = 'ime'
         AND p.vreme > COALESCE((SELECT MAX(vreme) FROM preimenovanja WHERE igrac_id = ?1), 0)
         AND p.vreme > COALESCE((SELECT MAX(promena, potvrdjeno) FROM imena WHERE igrac_id = ?1), 0)
         AND k.napravljen < ?2
         AND (SELECT COUNT(*) FROM rezultati r WHERE r.igrac_id = p.prijavio) >= ${PRIJAVA_PARTIJA}`,
      )
        .bind(id, Date.now() - DAN_MS)
        .first<{ n: number }>();
      if ((n?.n ?? 0) >= PRIJAVA_ZA_IME) await sakrijIme(env, id);
    }
    return json({ prijavljeno: true }, 201);
  }

  // "Izazovi prijatelje": prijatelji iz kruga igraju ista pitanja protiv mog snimka (senke.id), svako
  // kad stigne. Svaki dobija push; ja dobijam push kad neko završi (soba.ts). Izazov se vidi 7 dana.
  if (put === "/api/dueli" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { snimak?: unknown; kome?: unknown };
    const snimak = typeof telo.snimak === "number" && Number.isInteger(telo.snimak) ? telo.snimak : null;
    const kome = Array.isArray(telo.kome) ? [...new Set(telo.kome.filter((x): x is string => typeof x === "string"))].slice(0, 30) : [];
    if (snimak === null || !kome.length) return greska("Izaberi koga izazivaš.", 400);
    const moj = await env.DB.prepare("SELECT pitanja FROM senke WHERE id = ? AND igrac_id = ? AND kraj > ?")
      .bind(snimak, ja.id, Date.now() - ZIVOT_SENKE)
      .first<{ pitanja: string }>();
    if (!moj) return greska("Ova partija je istekla.", 404);
    const uKrugu = await env.DB.prepare(`SELECT id FROM (${KRUG}) WHERE id IN (${kome.map((_, i) => `?${i + 2}`).join(",")})`)
      .bind(ja.id, ...kome)
      .all<{ id: string }>();
    const ok = uKrugu.results.map((r) => r.id).filter((id) => id !== ja.id);
    if (!ok.length) return greska("Možeš da izazoveš samo prijatelje iz svog kruga.", 400);
    const sad = Date.now();
    const upisi = await env.DB.batch(
      ok.map((id) => env.DB.prepare("INSERT OR IGNORE INTO dueli (snimak, igrac_id, poslat) VALUES (?, ?, ?)").bind(snimak, id, sad)),
    );
    // Push samo onima koji ovaj izazov još nisu dobili.
    const novi = ok.filter((_, k) => (upisi[k]?.meta.changes ?? 0) > 0);
    const broj = (JSON.parse(moj.pitanja) as unknown[]).length;
    ctx.waitUntil(
      pushIgracima(env, novi, "pozivi", {
        naslov: `${emojiAvatara(ja.avatar)} ${ja.ime} te izaziva!`,
        tekst: `Možeš li bolje? Čeka te ${broj} pitanja, igraš kad ti odgovara.`,
        podaci: { tip: "duel", snimak: String(snimak) },
        tag: `duel-${snimak}`,
      }),
    );
    return json({ poslato: ok.length }, 201);
  }

  // Istorija partija: moje partije, najnovije prvo (strana po 30; ?pre=kraj za sledeću, ?vrsta= filter).
  if (put === "/api/istorija" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const pre = Number(url.searchParams.get("pre")) || Number.MAX_SAFE_INTEGER;
    const vrsta = VRSTE.find((v) => v === url.searchParams.get("vrsta")) ?? null;
    const redovi = (
      await env.DB.prepare(
        `SELECT * FROM (
           SELECT r.igra_id, r.poeni, r.tacnih, r.kraj, g.broj_pitanja, g.podaci, g.pitanja IS NOT NULL AS detalji,
                  ${SQL_VRSTA} AS vrsta
           FROM rezultati r JOIN igre g ON g.id = r.igra_id
           WHERE r.igrac_id = ?1 AND r.kraj < ?2 ORDER BY r.kraj DESC
         ) WHERE ?3 IS NULL OR vrsta = ?3 LIMIT ${STRANA_ISTORIJE + 1}`,
      )
        .bind(ja.id, pre, vrsta)
        .all<{ igra_id: string; poeni: number; tacnih: number; kraj: number; broj_pitanja: number; podaci: string | null; detalji: number; vrsta: Vrsta }>()
    ).results;
    const jos = redovi.length > STRANA_ISTORIJE;
    const strana = redovi.slice(0, STRANA_ISTORIJE);
    const ostali = strana.length
      ? (
          await env.DB.prepare(
            `SELECT r.igra_id, r.igrac_id, r.poeni, r.tacnih, i.ime, i.avatar FROM rezultati r LEFT JOIN igraci i ON i.id = r.igrac_id
             WHERE r.igra_id IN (${strana.map(() => "?").join(",")})`,
          )
            .bind(...strana.map((r) => r.igra_id))
            .all<RedRezultata & { igra_id: string }>()
        ).results
      : [];
    // Dnevni izazov: mesto među svima tog dana (kao na top listi izazova).
    const izazovi = strana.filter((r) => r.vrsta === "izazov");
    const mestaIzazova = izazovi.length
      ? await env.DB.batch(
          izazovi.map((r) =>
            env.DB.prepare(
              `SELECT z.dan, (SELECT COUNT(*) FROM izazov x WHERE x.dan = z.dan AND x.kraj > 0 AND (x.poeni > z.poeni OR (x.poeni = z.poeni AND x.kraj < z.kraj))
                 AND x.igrac_id NOT IN (SELECT igrac_id FROM roboti)) + 1 AS mesto,
               (SELECT COUNT(*) FROM izazov x WHERE x.dan = z.dan AND x.kraj > 0 AND x.igrac_id NOT IN (SELECT igrac_id FROM roboti)) AS svih
               FROM izazov z WHERE z.igrac_id = ? AND z.kraj = ?`,
            ).bind(ja.id, r.kraj),
          ),
        )
      : [];
    const izazovMesto = new Map(
      izazovi.map((r, k) => [r.igra_id, (mestaIzazova[k]?.results[0] as { mesto: number; svih: number } | undefined) ?? null]),
    );
    let zbir: { partija: number; pobeda: number; tacnih: number; pitanja: number } | null = null;
    if (pre === Number.MAX_SAFE_INTEGER && !vrsta) {
      zbir = await env.DB.prepare(
        `SELECT COUNT(*) AS partija, COALESCE(SUM(r.tacnih), 0) AS tacnih, COALESCE(SUM(g.broj_pitanja), 0) AS pitanja,
           COALESCE(SUM(CASE WHEN (EXISTS (SELECT 1 FROM rezultati o WHERE o.igra_id = r.igra_id AND o.igrac_id != r.igrac_id)
                                   AND NOT EXISTS (SELECT 1 FROM rezultati o WHERE o.igra_id = r.igra_id AND o.poeni > r.poeni)
                                   AND COALESCE(json_extract(g.podaci, '$.senka.poeni'), -1000) <= r.poeni)
                              OR json_extract(g.podaci, '$.senka.poeni') < r.poeni THEN 1 ELSE 0 END), 0) AS pobeda
         FROM rezultati r JOIN igre g ON g.id = r.igra_id WHERE r.igrac_id = ?`,
      )
        .bind(ja.id)
        .first();
    }
    return json({
      zbir,
      jos,
      partije: strana.map((r) => {
        const podaci = citajPodatke(r.podaci);
        const svi = ucesnici(
          ostali.filter((o) => o.igra_id === r.igra_id),
          podaci,
          ja.id,
          r.vrsta,
        );
        const iz = izazovMesto.get(r.igra_id);
        return {
          id: r.igra_id,
          vrsta: r.vrsta,
          kraj: r.kraj,
          poeni: r.poeni,
          tacnih: r.tacnih,
          pitanja: r.broj_pitanja,
          detalji: !!r.detalji,
          mesto: r.vrsta === "izazov" ? (iz?.mesto ?? null) : svi.length > 1 ? mesto(svi, r.poeni) : null,
          ...(r.vrsta === "izazov" ? { svih: iz?.svih ?? null } : {}),
          protivnici: svi.filter((u) => !u.ja).map((u) => ({ ime: u.ime, avatar: u.avatar, poeni: u.poeni })),
        };
      }),
    });
  }

  // Detalji jedne partije iz istorije: poredak i sva pitanja sa izborom svakog igrača.
  const partija = put.match(/^\/api\/istorija\/([0-9a-f-]{36})$/);
  if (partija && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const id = partija[1];
    const g = await env.DB.prepare(
      `SELECT g.soba, g.pocetak, g.kraj, g.broj_pitanja, g.pitanja, g.podaci, ${SQL_VRSTA} AS vrsta
       FROM rezultati r JOIN igre g ON g.id = r.igra_id WHERE r.igra_id = ? AND r.igrac_id = ?`,
    )
      .bind(id, ja.id)
      .first<{ soba: string; pocetak: number; kraj: number; broj_pitanja: number; pitanja: string | null; podaci: string | null; vrsta: Vrsta }>();
    if (!g) return greska("Ova partija nije u tvojoj istoriji.", 404);
    const redovi = (
      await env.DB.prepare(
        `SELECT r.igrac_id, r.poeni, r.tacnih, r.odgovori, i.ime, i.avatar FROM rezultati r LEFT JOIN igraci i ON i.id = r.igrac_id
         WHERE r.igra_id = ?`,
      )
        .bind(id)
        .all<RedRezultata & { odgovori: string | null }>()
    ).results;
    const podaci = citajPodatke(g.podaci);
    const svi = ucesnici(redovi, podaci, ja.id, g.vrsta);
    const odgovori: Record<string, string | null> = Object.fromEntries(redovi.map((r) => [r.igrac_id, r.odgovori]));
    if (podaci.senka) odgovori.senka = podaci.senka.odgovori;
    const moj = redovi.find((r) => r.igrac_id === ja.id)!;
    let izazov: { mesto: number; svih: number } | null = null;
    if (g.vrsta === "izazov") {
      izazov = await env.DB.prepare(
        `SELECT (SELECT COUNT(*) FROM izazov x WHERE x.dan = z.dan AND x.kraj > 0 AND (x.poeni > z.poeni OR (x.poeni = z.poeni AND x.kraj < z.kraj))
           AND x.igrac_id NOT IN (SELECT igrac_id FROM roboti)) + 1 AS mesto,
         (SELECT COUNT(*) FROM izazov x WHERE x.dan = z.dan AND x.kraj > 0 AND x.igrac_id NOT IN (SELECT igrac_id FROM roboti)) AS svih
         FROM izazov z WHERE z.igrac_id = ? AND z.kraj = ?`,
      )
        .bind(ja.id, g.kraj)
        .first<{ mesto: number; svih: number }>();
    }
    return json({
      id,
      vrsta: g.vrsta,
      // Kod sobe samo za partije sa društvom (brza igra i izazov imaju interne sobe).
      soba: g.vrsta === "soba" ? g.soba : null,
      pocetak: g.pocetak,
      kraj: g.kraj,
      brojPitanja: g.broj_pitanja,
      vreme: podaci.vreme ?? null,
      mesto: g.vrsta === "izazov" ? (izazov?.mesto ?? null) : svi.length > 1 ? mesto(svi, moj.poeni) : null,
      svih: izazov?.svih ?? null,
      igraci: svi,
      pitanja: pitanjaIstorije(g.pitanja, odgovori),
    });
  }

  // Dueli: izazovi koji čekaju mene (7 dana) i moji izazovi sa poretkom svih koje sam izazvao.
  if (put === "/api/dueli" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const sad = Date.now();
    const [cekaju, moji] = await env.DB.batch([
      env.DB.prepare(
        `SELECT d.snimak, d.poslat, i.ime, i.avatar, s.poeni, s.pitanja FROM dueli d
         JOIN senke s ON s.id = d.snimak JOIN igraci i ON i.id = s.igrac_id
         WHERE d.igrac_id = ? AND d.odigran IS NULL AND d.poslat > ? ORDER BY d.poslat DESC LIMIT 20`,
      ).bind(ja.id, sad - ROK_DUELA),
      env.DB.prepare(
        `SELECT s.id, s.kraj, s.odgovori FROM senke s WHERE s.igrac_id = ? AND s.kraj > ?
         AND EXISTS (SELECT 1 FROM dueli d WHERE d.snimak = s.id) ORDER BY s.kraj DESC LIMIT 10`,
      ).bind(ja.id, sad - ZIVOT_SENKE),
    ]);
    const mojiRedovi = moji.results as { id: number; kraj: number; odgovori: string }[];
    const ucesnici = mojiRedovi.length
      ? (
          await env.DB.prepare(
            `SELECT d.snimak, d.poeni, d.odigran, d.poslat, i.ime, i.avatar FROM dueli d JOIN igraci i ON i.id = d.igrac_id
             WHERE d.snimak IN (${mojiRedovi.map(() => "?").join(",")})`,
          )
            .bind(...mojiRedovi.map((r) => r.id))
            .all<{ snimak: number; poeni: number | null; odigran: number | null; poslat: number; ime: string; avatar: string }>()
        ).results
      : [];
    return json({
      cekaju: (cekaju.results as { snimak: number; poslat: number; ime: string; avatar: string; pitanja: string }[]).map(
        (r) => ({ snimak: r.snimak, vreme: r.poslat, ime: r.ime, avatar: r.avatar, pitanja: (JSON.parse(r.pitanja) as unknown[]).length }),
      ),
      moji: mojiRedovi.map((m) => ({
        snimak: m.id,
        vreme: m.kraj,
        poeni: poeniBezBonusa(m.odgovori),
        igraci: ucesnici
          .filter((u) => u.snimak === m.id && (u.odigran !== null || u.poslat > sad - ROK_DUELA))
          .map((u) => ({ ime: u.ime, avatar: u.avatar, poeni: u.odigran !== null ? u.poeni : null })),
      })),
    });
  }

  // Poziv prijateljima u moju sobu: vidi se na njihovom početnom ekranu 24 sata.
  if (put === "/api/pozivi" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { kod?: unknown; kome?: unknown; medjusobno?: unknown };
    const kod = typeof telo.kod === "string" ? telo.kod.toUpperCase() : "";
    if (!KOD_REGEX.test(kod)) return greska("Pogrešan kod.", 400);
    const kome = Array.isArray(telo.kome) ? [...new Set(telo.kome.filter((x): x is string => typeof x === "string"))].slice(0, 29) : [];
    if (!kome.length) return greska("Izaberi koga zoveš.", 400);
    // Nova aplikacija ume da pređe u sobu prijatelja koji ju je već pozvao (stara radi kao ranije).
    const medjusobno = telo.medjusobno === true;
    const soba = await env.SOBA.get(env.SOBA.idFromName(kod)).fetch(`https://soba/pregled?id=${encodeURIComponent(ja.id)}`);
    if (!soba.ok) return greska("Soba je istekla.", 404);
    if (!((await soba.json()) as { ja: boolean }).ja) return greska("Nisi u toj sobi.", 403);
    // Zvati se mogu samo prijatelji iz kruga.
    const uKrugu = await env.DB.prepare(`SELECT id FROM (${KRUG}) WHERE id IN (${kome.map((_, i) => `?${i + 2}`).join(",")})`)
      .bind(ja.id, ...kome)
      .all<{ id: string }>();
    const ok = uKrugu.results.map((r) => r.id).filter((id) => id !== ja.id);
    if (!ok.length) return greska("Možeš da zoveš samo prijatelje iz svog kruga.", 400);
    const sad = Date.now();
    // Da li prijatelj [od] u sobi [k] još čeka igrače (i mene u njoj nema).
    const njegovaSoba = async (od: string, k: string) => {
      try {
        const r = await env.SOBA.get(env.SOBA.idFromName(k)).fetch(
          `https://soba/pregled?id=${encodeURIComponent(ja.id)}&od=${encodeURIComponent(od)}`,
        );
        if (!r.ok) return false;
        const x = (await r.json()) as { faza: string; ja: boolean; odTu?: boolean };
        return x.faza === "cekaonica" && !x.ja && x.odTu === true;
      } catch {
        return false;
      }
    };
    // Ko me je već pozvao u svoju sobu: njemu se ovaj poziv ne šalje, aplikacija nudi da pređem kod njega.
    const vecPozvan: Record<string, string> = {};
    if (medjusobno) {
      const stari = await env.DB.prepare(
        `SELECT od, kod FROM pozivi WHERE kome = ?1 AND kod != ?2 AND vreme > ?3
         AND od IN (${ok.map((_, i) => `?${i + 4}`).join(",")}) ORDER BY vreme`,
      )
        .bind(ja.id, kod, sad - ZIVOT_SOBE, ...ok)
        .all<{ od: string; kod: string }>();
      await Promise.all(
        stari.results.map(async (r) => {
          if (await njegovaSoba(r.od, r.kod)) vecPozvan[r.od] = r.kod;
        }),
      );
    }
    let saljem = ok.filter((id) => !vecPozvan[id]);
    // Ko je u aplikaciji dobija poziv odmah (ili kad završi partiju); push samo onima koji nisu tu.
    let ishodi: Record<string, Ishod> = {};
    const red = env.RED.get(env.RED.idFromName("red"));
    const prekoReda = async (ids: string[], proveri: boolean) => {
      const r = await red.fetch("https://red/pozovi", {
        method: "POST",
        body: JSON.stringify({ kod, id: ja.id, ime: ja.ime, avatar: ja.avatar, kome: ids, medjusobno: proveri }),
      });
      return (await r.json()) as { ishodi: Record<string, Ishod>; vec?: Record<string, string> };
    };
    if (saljem.length) {
      try {
        const r = await prekoReda(saljem, medjusobno);
        ishodi = r.ishodi;
        // Pozvali smo jedno drugo u isto vreme (Red ih obrađuje redom): njegov poziv je stigao prvi.
        const ipak: string[] = [];
        await Promise.all(
          Object.entries(r.vec ?? {}).map(async ([id, k]) => {
            if (await njegovaSoba(id, k)) vecPozvan[id] = k;
            else ipak.push(id);
          }),
        );
        if (ipak.length) Object.assign(ishodi, (await prekoReda(ipak, false)).ishodi);
      } catch (e) {
        console.log("Prisustvo za poziv:", e);
      }
      saljem = saljem.filter((id) => !vecPozvan[id]);
    }
    if (saljem.length) {
      await env.DB.batch(
        saljem.map((id) =>
          env.DB.prepare("INSERT OR REPLACE INTO pozivi (kome, kod, od, vreme) VALUES (?, ?, ?, ?)").bind(id, kod, ja.id, sad),
        ),
      );
    }
    const ishod = (id: string): Ishod => ishodi[id] ?? "push";
    const poruka = pushPoziva(kod, ja.ime, ja.avatar);
    const telefon = saljem.filter((id) => ishod(id) === "push");
    const uAplikaciji = saljem.filter((id) => ishod(id) !== "push");
    ctx.waitUntil(
      Promise.all([
        pushIgracima(env, telefon, "pozivi", poruka),
        pushIgracima(env, uAplikaciji, "pozivi", poruka, fetch, true),
      ]).then(() => undefined),
    );
    // Soba prikazuje pozvane i šta je sa pozivom.
    const ko = await env.DB.prepare(`SELECT id, ime, avatar FROM igraci WHERE id IN (${ok.map(() => "?").join(",")})`)
      .bind(...ok)
      .all<{ id: string; ime: string; avatar: string }>();
    const lista = ko.results.filter((i) => !vecPozvan[i.id]).map((i) => ({ ...i, stanje: ishod(i.id), vreme: sad }));
    if (lista.length) ctx.waitUntil(
      env.SOBA.get(env.SOBA.idFromName(kod))
        .fetch("https://soba/pozvani", { method: "POST", body: JSON.stringify({ lista }) })
        .then(() => undefined),
    );
    // "vec": taj prijatelj me je već pozvao u svoju sobu (kod), pa mu ovaj poziv nije poslat.
    const vec = ko.results
      .filter((i) => vecPozvan[i.id])
      .map((i) => ({ id: i.id, ime: i.ime, avatar: i.avatar, ishod: "vec", kod: vecPozvan[i.id] }));
    return json(
      {
        pozvano: saljem.length,
        ishodi: [...lista.map((i) => ({ id: i.id, ime: i.ime, avatar: i.avatar, ishod: i.stanje })), ...vec],
      },
      201,
    );
  }

  // Pozvani kaže "Ne sada": onaj ko zove to vidi u sobi.
  const nePoziv = put.match(/^\/api\/pozivi\/([A-Za-z0-9]{6})\/ne$/);
  if (nePoziv && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const kod = nePoziv[1].toUpperCase();
    if (!KOD_REGEX.test(kod)) return greska("Pogrešan kod.", 400);
    await env.SOBA.get(env.SOBA.idFromName(kod)).fetch("https://soba/poziv-stanje", {
      method: "POST",
      body: JSON.stringify({ id: ja.id, stanje: "ne" }),
    });
    return json({ ok: true });

  }

  // Obaveštenja u aplikaciji (zvonce): poslednjih 50 za 30 dana, "novo" dok ih igrač ne dodirne.
  // Lista se čita istovremeno sa proverom naloga (id iz zaglavlja), pa telefon čeka jedan krug
  // do baze manje; ako provera ne prođe, pročitano se baca i ništa se ne vraća.
  if (put === "/api/poruke" && req.method === "GET") {
    const id = idIzZahteva(req);
    const upit = id
      ? env.DB.prepare(
          `SELECT tag, naslov, tekst, podaci, vreme, procitano FROM poruke WHERE igrac_id = ? AND vreme > ?
           ORDER BY vreme DESC LIMIT ${NAJVISE_PORUKA}`,
        )
          .bind(id, Date.now() - ZIVOT_PORUKE)
          .all<RedPoruke>()
      : null;
    upit?.catch(() => {});
    const ja = await prijavljen(req, env);
    if (!ja || !upit || ja.id !== id) return greska("Nisi prijavljen.", 401);
    const r = await upit;
    return json({ lista: r.results.map(zaAplikaciju) });
  }
  // Pročitano: jedna poruka (tag, dodir u listi ili na push) ili sve. Upisuje samo nepročitane.
  if (put === "/api/poruke/procitano" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { tag?: unknown };
    const tag = typeof telo.tag === "string" ? telo.tag.slice(0, 100) : null;
    const r = tag
      ? await env.DB.prepare("UPDATE poruke SET procitano = 1 WHERE igrac_id = ? AND tag = ? AND procitano = 0").bind(ja.id, tag).run()
      : await env.DB.prepare("UPDATE poruke SET procitano = 1 WHERE igrac_id = ? AND procitano = 0").bind(ja.id).run();
    return json({ ok: true, oznaceno: r.meta.changes ?? 0 });
  }

  // Moji pozivi (poslednja 24 sata).
  if (put === "/api/pozivi" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.DB.prepare(
      `SELECT p.kod, p.vreme, i.id, i.ime, i.avatar FROM pozivi p JOIN igraci i ON i.id = p.od
       WHERE p.kome = ? AND p.vreme > ? ORDER BY p.vreme DESC LIMIT 20`,
    )
      .bind(ja.id, Date.now() - ZIVOT_SOBE)
      .all<{ kod: string; id: string }>();
    // Samo pozivi u sobe koje još čekaju igrače; ostali (partija počela, završena, soba istekla)
    // se brišu, da baner na početnom ekranu ne vodi u tuđu partiju ili u sobu koje nema.
    const stanja = await Promise.all(
      r.results.map(async (p) => {
        try {
          const o = await env.SOBA.get(env.SOBA.idFromName(p.kod)).fetch(
            `https://soba/pregled?id=${encodeURIComponent(ja.id)}&od=${encodeURIComponent(p.id)}`,
          );
          if (o.status === 404) return false;
          if (!o.ok) return null;
          const x = (await o.json()) as { faza: string; ja: boolean; odUSobi?: boolean; odTu?: boolean };
          // Onaj ko zove je izašao iz sobe (prešao kod nekog drugog): poziv više ne važi.
          if (x.faza !== "cekaonica" || x.ja || x.odUSobi === false) return false;
          // "tu": on je sada u sobi (aplikacija tada nudi njegovu sobu umesto nove).
          return { tu: x.odTu === true };
        } catch {
          return null;
        }
      }),
    );
    const zastareli = r.results.filter((_, i) => stanja[i] === false).map((p) => p.kod);
    if (zastareli.length) {
      ctx.waitUntil(
        env.DB.prepare(`DELETE FROM pozivi WHERE kome = ? AND kod IN (${zastareli.map(() => "?").join(",")})`)
          .bind(ja.id, ...zastareli)
          .run()
          .then(() => undefined),
      );
    }
    // Broj nepročitanih obaveštenja za zvonce (isti poziv koji početni ekran već šalje na 3 min).
    const n = await env.DB.prepare(SQL_NEPROCITANO).bind(ja.id, Date.now() - ZIVOT_PORUKE).first<{ n: number }>();
    const lista = r.results.flatMap((p, i) => {
      const x = stanja[i];
      return x === false ? [] : [{ ...p, tu: x?.tu ?? false }];
    });
    return json({ lista, poruke: n?.n ?? 0 });
  }

  const poziv = put.match(/^\/api\/pozivi\/([A-Za-z0-9]{6})$/);
  if (poziv && req.method === "DELETE") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    await env.DB.prepare("DELETE FROM pozivi WHERE kome = ? AND kod = ?").bind(ja.id, poziv[1].toUpperCase()).run();
    return json({ obrisan: true });
  }

  // Dnevni izazov: jedan pokušaj dnevno, ista pitanja za sve.
  if (put === "/api/izazov" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const dan = danas();
    const upis = await env.DB.prepare("INSERT OR IGNORE INTO izazov (igrac_id, dan, poeni, tacnih, kraj) VALUES (?, ?, 0, 0, 0)")
      .bind(ja.id, dan)
      .run();
    if (!upis.meta.changes) return greska("Današnji izazov si već odigrao. Novi stiže u ponoć.", 409);
    const kod = await novaSoba(env, { moderatorId: ja.id, izazov: dan });
    if (kod) return json({ kod, dan }, 201);
    await env.DB.prepare("DELETE FROM izazov WHERE igrac_id = ? AND dan = ?").bind(ja.id, dan).run();
    return greska("Pokušaj ponovo.", 503);
  }

  // Današnja top lista izazova (i moj rezultat, ako sam prijavljen).
  if (put === "/api/izazov/top" && req.method === "GET") {
    const dan = danas();
    const ja = await prijavljen(req, env);
    // Imena samo za moj krug prijatelja (i mene); bez naloga lista je prazna.
    const lista = ja
      ? await env.DB.prepare(
          `SELECT i.id, i.ime, i.avatar, z.poeni, z.tacnih, z.kraj FROM izazov z JOIN igraci i ON i.id = z.igrac_id
           WHERE z.dan = ?2 AND z.kraj > 0 AND (z.igrac_id = ?1 OR z.igrac_id IN (${KRUG}))
           ORDER BY z.poeni DESC, z.kraj ASC LIMIT 50`,
        )
          .bind(ja.id, dan)
          .all<{ id: string; poeni: number; kraj: number }>()
      : { results: [] };
    const svih = await env.DB.prepare(
      "SELECT COUNT(*) AS n FROM izazov WHERE dan = ? AND kraj > 0 AND igrac_id NOT IN (SELECT igrac_id FROM roboti)",
    )
      .bind(dan)
      .first<{ n: number }>();
    let moj: Record<string, unknown> | null = null;
    let niz: { niz: number; danas: boolean } | null = null;
    if (ja) {
      const dani = await env.DB.prepare("SELECT dan FROM izazov WHERE igrac_id = ? ORDER BY dan DESC LIMIT 400")
        .bind(ja.id)
        .all<{ dan: string }>();
      niz = nizDana(
        dani.results.map((d) => d.dan),
        dan,
      );
      const r = await env.DB.prepare("SELECT poeni, tacnih, kraj FROM izazov WHERE dan = ? AND igrac_id = ?")
        .bind(dan, ja.id)
        .first<{ poeni: number; tacnih: number; kraj: number }>();
      if (r) {
        const ispred = r.kraj
          ? await env.DB.prepare(
              `SELECT COUNT(*) AS n FROM izazov WHERE dan = ? AND kraj > 0 AND (poeni > ? OR (poeni = ? AND kraj < ?))
               AND igrac_id NOT IN (SELECT igrac_id FROM roboti)`,
            )
              .bind(dan, r.poeni, r.poeni, r.kraj)
              .first<{ n: number }>()
          : null;
        moj = { ...r, zavrsen: r.kraj > 0, mesto: ispred ? ispred.n + 1 : null };
      }
    }
    return json({ dan, lista: lista.results, ja: moj, niz, svih: svih?.n ?? 0 });
  }

  // Prijava lošeg pitanja (netačno, nejasno, zastarelo, drugo).
  const prijava = put.match(/^\/api\/pitanja\/(\d{1,9})\/prijava$/);
  if (prijava && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const telo = (await req.json().catch(() => ({}))) as { razlog?: unknown; napomena?: unknown };
    const razlog = RAZLOZI_PRIJAVE.find((x) => x === telo.razlog);
    if (!razlog) return greska("Izaberi razlog.", 400);
    const napomena = typeof telo.napomena === "string" ? telo.napomena.replace(/[\u0000-\u001f]/g, " ").trim().slice(0, 300) : "";
    const id = Number(prijava[1]);
    if (!banka.poId.has(id)) return greska("Pitanje ne postoji.", 404);
    await env.DB.prepare(
      `INSERT INTO prijave (pitanje_id, igrac_id, razlog, napomena, vreme) VALUES (?, ?, ?, ?, ?)
       ON CONFLICT (pitanje_id, igrac_id) DO UPDATE SET razlog = excluded.razlog, napomena = excluded.napomena, vreme = excluded.vreme`,
    )
      .bind(id, ja.id, razlog, napomena, Date.now())
      .run();
    javiAdminu(env, ctx, ja, `primedba na pitanje (${razlog})`);
    return json({ prijavljeno: true }, 201);
  }

  // Admin: sve prijave (pitanja i igrača) sa odlukama; samo nalozi iz ADMIN_IDS.
  if (put === "/api/admin/prijave" && req.method === "GET") {
    const zabrana = await adminPristup(req, env);
    if (zabrana) return zabrana;
    const [pitanja, igraci] = await env.DB.batch([
      env.DB.prepare(
        `SELECT p.pitanje_id, p.igrac_id AS prijavio, k.ime AS prijavio_ime, k.avatar AS prijavio_avatar,
                p.razlog, p.napomena, p.vreme, o.stanje, o.komentar, o.tekst, o.vreme AS odluka_vreme
         FROM prijave p LEFT JOIN igraci k ON k.id = p.igrac_id LEFT JOIN odluke_prijava o
           ON o.vrsta = 'pitanje' AND o.cilj = CAST(p.pitanje_id AS TEXT) AND o.prijavio = p.igrac_id
         ORDER BY p.vreme DESC LIMIT 200`,
      ),
      env.DB.prepare(
        `SELECT p.igrac_id, i.ime, i.avatar, EXISTS (SELECT 1 FROM zabrane z WHERE z.igrac_id = p.igrac_id) AS zabranjen,
                (SELECT staro_ime FROM preimenovanja r WHERE r.igrac_id = p.igrac_id ORDER BY r.vreme DESC LIMIT 1) AS staro_ime,
                p.prijavio, k.ime AS prijavio_ime, k.avatar AS prijavio_avatar,
                p.razlog, p.napomena, p.vreme, o.stanje, o.komentar, o.tekst, o.vreme AS odluka_vreme
         FROM prijave_igraca p LEFT JOIN igraci i ON i.id = p.igrac_id LEFT JOIN igraci k ON k.id = p.prijavio
         LEFT JOIN odluke_prijava o ON o.vrsta = 'igrac' AND o.cilj = p.igrac_id AND o.prijavio = p.prijavio
         ORDER BY p.vreme DESC LIMIT 200`,
      ),
    ]);
    const stanje = (r: { stanje: number | null; odluka_vreme: number | null; vreme: number }) =>
      r.stanje != null && r.odluka_vreme != null && r.odluka_vreme >= r.vreme ? (r.stanje === 1 ? "prihvacena" : "odbijena") : "ceka";
    type R = Record<string, unknown> & { stanje: number | null; odluka_vreme: number | null; vreme: number };
    const lista = [
      ...(pitanja.results as R[]).map((r) => {
        const z = banka.poId.get(r.pitanje_id as number);
        return {
          vrsta: "pitanje",
          cilj: String(r.pitanje_id),
          pitanje: z ? { oblast: z[1], tekst: z[2], tacan: z[3], netacni: [z[4], z[5], z[6]] } : null,
          staro: r.tekst || null,
          prijavio: r.prijavio,
          prijavio_ime: r.prijavio_ime ?? "?",
          prijavio_avatar: r.prijavio_avatar ?? "",
          razlog: r.razlog,
          napomena: r.napomena,
          vreme: r.vreme,
          stanje: stanje(r),
          komentar: stanje(r) === "ceka" ? "" : (r.komentar ?? ""),
        };
      }),
      ...(igraci.results as R[]).map((r) => ({
        vrsta: "igrac",
        cilj: r.igrac_id,
        ime: r.ime ?? "?",
        avatar: r.avatar ?? "",
        staro_ime: r.staro_ime ?? null,
        zabranjen: r.zabranjen === 1,
        prijavio: r.prijavio,
        prijavio_ime: r.prijavio_ime ?? "?",
        prijavio_avatar: r.prijavio_avatar ?? "",
        razlog: r.razlog,
        napomena: r.napomena,
        vreme: r.vreme,
        stanje: stanje(r),
        komentar: stanje(r) === "ceka" ? "" : (r.komentar ?? ""),
      })),
    ].sort((a, b) => Number(b.stanje === "ceka") - Number(a.stanje === "ceka") || b.vreme - a.vreme);
    return json({ lista });
  }

  // Admin: odluka o prijavi (prihvaćena/odbijena + komentar), uz opcionu meru za igrača
  // (sakrij ime, zabrani nalog). Onaj ko je prijavio dobija push i vidi odgovor u "Moje prijave".
  if (put === "/api/admin/prijave/odluka" && req.method === "POST") {
    const zabrana = await adminPristup(req, env);
    if (zabrana) return zabrana;
    const telo = (await req.json().catch(() => ({}))) as Record<string, unknown>;
    const vrsta = telo.vrsta === "pitanje" || telo.vrsta === "igrac" ? telo.vrsta : null;
    const cilj = typeof telo.cilj === "string" && telo.cilj.length <= 64 ? telo.cilj : "";
    const prijavio = typeof telo.prijavio === "string" && telo.prijavio.length <= 64 ? telo.prijavio : "";
    const stanje = telo.stanje === "prihvacena" ? 1 : telo.stanje === "odbijena" ? 2 : 0;
    const komentar =
      typeof telo.komentar === "string" ? telo.komentar.replace(/[\u0000-\u001f]/g, " ").trim().slice(0, 500) : "";
    const mera = telo.mera === "sakrij_ime" || telo.mera === "zabrani" ? telo.mera : null;
    if (!vrsta || !cilj || !prijavio || !stanje) return greska("Nepotpuna odluka.", 400);
    const postoji =
      vrsta === "pitanje"
        ? await env.DB.prepare("SELECT 1 AS da FROM prijave WHERE pitanje_id = ? AND igrac_id = ?").bind(Number(cilj), prijavio).first()
        : await env.DB.prepare("SELECT 1 AS da FROM prijave_igraca WHERE igrac_id = ? AND prijavio = ?").bind(cilj, prijavio).first();
    if (!postoji) return greska("Prijava ne postoji.", 404);
    const tekst = vrsta === "pitanje" ? (banka.poId.get(Number(cilj))?.[2] ?? "") : "";
    const sad = Date.now();
    await env.DB.prepare(
      `INSERT INTO odluke_prijava (vrsta, cilj, prijavio, stanje, komentar, tekst, vreme) VALUES (?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT (vrsta, cilj, prijavio) DO UPDATE SET stanje = excluded.stanje, komentar = excluded.komentar,
         tekst = CASE WHEN excluded.tekst = '' THEN odluke_prijava.tekst ELSE excluded.tekst END, vreme = excluded.vreme`,
    )
      .bind(vrsta, cilj, prijavio, stanje, komentar, tekst, sad)
      .run();
    if (vrsta === "igrac" && stanje === 1 && mera === "sakrij_ime") await sakrijIme(env, cilj);
    if (vrsta === "igrac" && stanje === 1 && mera === "zabrani") {
      await env.DB.prepare("INSERT OR REPLACE INTO zabrane (igrac_id, razlog, vreme) VALUES (?, ?, ?)")
        .bind(cilj, komentar, sad)
        .run();
    }
    const poslato = await pushIgracima(env, [prijavio], "prijave", {
      naslov: stanje === 1 ? "Tvoja prijava je prihvaćena" : "Odgovor na tvoju prijavu",
      tekst: komentar || (stanje === 1 ? "Hvala! Ispravićemo to." : "Pregledali smo prijavu i nije bilo potrebe za izmenom."),
      podaci: { tip: "prijava" },
      tag: `prijava-${vrsta}-${cilj}`,
    });
    return json({ ok: true, push: poslato > 0 });
  }

  // Moje prijave (pitanja i igrači) sa stanjem i komentarom moderatora.
  if (put === "/api/prijave/moje" && req.method === "GET") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const [pitanja, igraci] = await env.DB.batch([
      env.DB.prepare(
        `SELECT p.pitanje_id, p.razlog, p.napomena, p.vreme, o.stanje, o.komentar, o.tekst, o.vreme AS odluka_vreme
         FROM prijave p LEFT JOIN odluke_prijava o
           ON o.vrsta = 'pitanje' AND o.cilj = CAST(p.pitanje_id AS TEXT) AND o.prijavio = p.igrac_id
         WHERE p.igrac_id = ? ORDER BY p.vreme DESC LIMIT 100`,
      ).bind(ja.id),
      env.DB.prepare(
        `SELECT p.igrac_id, i.ime, i.avatar, p.razlog, p.napomena, p.vreme, o.stanje, o.komentar, o.tekst, o.vreme AS odluka_vreme
         FROM prijave_igraca p LEFT JOIN igraci i ON i.id = p.igrac_id LEFT JOIN odluke_prijava o
           ON o.vrsta = 'igrac' AND o.cilj = p.igrac_id AND o.prijavio = p.prijavio
         WHERE p.prijavio = ? ORDER BY p.vreme DESC LIMIT 100`,
      ).bind(ja.id),
    ]);
    type Odluka = { stanje: number | null; komentar: string | null; tekst: string | null; odluka_vreme: number | null };
    const redovi: RedPrijave[] = [
      ...(pitanja.results as ({ pitanje_id: number; razlog: string; napomena: string; vreme: number } & Odluka)[]).map(
        (r) => ({
          vrsta: "pitanje" as const,
          cilj: String(r.pitanje_id),
          razlog: r.razlog,
          napomena: r.napomena,
          vreme: r.vreme,
          naslov: banka.poId.get(r.pitanje_id)?.[2] ?? null,
          stanje: r.stanje,
          komentar: r.komentar,
          tekst: r.tekst,
          odluka_vreme: r.odluka_vreme,
        }),
      ),
      ...(
        igraci.results as ({
          igrac_id: string;
          ime: string | null;
          avatar: string | null;
          razlog: string;
          napomena: string;
          vreme: number;
        } & Odluka)[]
      ).map((r) => ({
        vrsta: "igrac" as const,
        cilj: r.igrac_id,
        razlog: r.razlog,
        napomena: r.napomena,
        vreme: r.vreme,
        naslov: r.ime,
        avatar: r.avatar,
        stanje: r.stanje,
        komentar: r.komentar,
        tekst: r.tekst,
        odluka_vreme: r.odluka_vreme,
      })),
    ];
    return json({ lista: mojePrijave(redovi) });
  }

  // Teme izgleda: spisak za Podešavanja i cela tema za preuzimanje.
  if (put === "/api/teme" && req.method === "GET") {
    return json(await spisakTema());
  }
  const t = put.match(/^\/api\/teme\/([a-z0-9-]{1,40})$/);
  if (t && req.method === "GET") {
    const nadjena = await tema(t[1]);
    return nadjena ? json(nadjena) : greska("Tema ne postoji.", 404);
  }

  // Najmanja dozvoljena verzija: starija aplikacija traži ažuriranje pre igre.
  // Probno slanje statistike mejlom vlasniku (ide samo na IZVESTAJ_ZA, najviše 3 puta dnevno).
  if (put === "/api/izvestaj/proba" && req.method === "POST") {
    const vrsta = (url.searchParams.get("vrsta") ?? "dnevni") as VrstaIzvestaja;
    if (!["dnevni", "nedeljni", "mesecni"].includes(vrsta)) return greska("Nepoznata vrsta.", 400);
    const kljuc = `izvestaj_proba_${danas()}`;
    const bilo = await env.DB.prepare("SELECT vrednost FROM uvoz WHERE kljuc = ?").bind(kljuc).first<{ vrednost: string }>();
    if (+(bilo?.vrednost ?? 0) >= 3) return greska("Danas je već poslato 3 probe.", 429);
    await env.DB.prepare(
      "INSERT INTO uvoz (kljuc, vrednost) VALUES (?, '1') ON CONFLICT (kljuc) DO UPDATE SET vrednost = CAST(vrednost AS INTEGER) + 1",
    ).bind(kljuc).run();
    return json({ poslato: await posaljiIzvestaj(env, vrsta) });
  }

  if (put === "/api/verzija" && req.method === "GET") return json(minVerzija(env));

  if (put === "/api/oblasti" && req.method === "GET") {
    return json(banka.oblasti);
  }

  // Nova soba: tvorac je moderator.
  if (put === "/api/sobe" && req.method === "POST") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    // { opcije }: npr. tema nedelje (jedna oblast); { ponovi }: pitanja koja nisam znao.
    const telo = (await req.json().catch(() => ({}))) as { opcije?: unknown; ponovi?: unknown; sam?: unknown };
    const ponovi = Array.isArray(telo.ponovi)
      ? [...new Set(telo.ponovi.filter((x): x is number => Number.isInteger(x)))].slice(0, 15)
      : undefined;
    const opcije = telo.opcije && typeof telo.opcije === "object" ? telo.opcije : undefined;
    const kod = await novaSoba(env, { moderatorId: ja.id, opcije, ponovi, sam: telo.sam === true });
    if (kod) return json({ kod, link: `https://${domen}/i/${kod}` }, 201);
    return greska("Pokušaj ponovo.", 503);
  }

  // Veza sa Dart Chatom je ukinuta (2026-11-28): stare putanje jasno kažu da je više nema.
  if (put.startsWith("/api/dartchat/")) {
    return new Response(JSON.stringify({ greska: "Veza sa Dart Chatom je ukinuta." }), {
      status: 410,
      headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": "*" },
    });
  }

  // Pregled sobe za "Moje sobe" u aplikaciji (povratak u sobu posle izlaska sa ekrana).
  const pregled = put.match(/^\/api\/sobe\/([A-Za-z0-9]{6})$/);
  if (pregled && req.method === "GET") {
    const kod = pregled[1].toUpperCase();
    if (!KOD_REGEX.test(kod)) return greska("Pogrešan kod.", 400);
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    const r = await env.SOBA.get(env.SOBA.idFromName(kod)).fetch(`https://soba/pregled?id=${encodeURIComponent(ja.id)}`);
    if (!r.ok) return greska("Soba je istekla.", 404);
    return json(await r.json());
  }

  // Top lista: ?period=dan|nedelja|sve&poredak=ukupno|prosek
  // Sa nalogom: samo moj krug prijatelja i ja, plus moje mesto među svima (bez tuđih imena).
  // Bez naloga (starije aplikacije ne šalju nalog): kao ranije, svi.
  if (put === "/api/top" && req.method === "GET") {
    const period = ["dan", "nedelja", "sve"].includes(url.searchParams.get("period") ?? "")
      ? url.searchParams.get("period")!
      : "nedelja";
    const prosek = url.searchParams.get("poredak") === "prosek";
    const od = pocetakPerioda(period);
    const ja = await prijavljen(req, env);
    const zbir = `SELECT igrac_id, COUNT(*) AS partija, SUM(poeni) AS ukupno, ROUND(AVG(poeni), 1) AS prosek
      FROM rezultati WHERE kraj >= ?2 AND igrac_id NOT IN (SELECT igrac_id FROM roboti)
      GROUP BY igrac_id ${prosek ? "HAVING COUNT(*) >= 3" : ""}`;
    const kljuc = prosek ? "prosek" : "ukupno";
    const upit = env.DB.prepare(
      `WITH t AS (${zbir})
       SELECT i.id, i.ime, i.avatar, t.partija, t.ukupno, t.prosek FROM t JOIN igraci i ON i.id = t.igrac_id
       ${ja ? `WHERE t.igrac_id = ?1 OR t.igrac_id IN (${KRUG})` : "WHERE ?1 IS NULL"}
       ORDER BY t.${kljuc} DESC, t.partija DESC LIMIT 50`,
    ).bind(ja?.id ?? null, od);
    let svi: { mesto: number | null; od: number } | null = null;
    let r;
    if (ja) {
      const [lista, mesto] = await env.DB.batch([
        upit,
        env.DB.prepare(
          `WITH t AS (${zbir})
           SELECT (SELECT COUNT(*) FROM t) AS od,
                  (SELECT COUNT(*) FROM t WHERE ${kljuc} > (SELECT ${kljuc} FROM t WHERE igrac_id = ?1)) + 1 AS mesto,
                  EXISTS (SELECT 1 FROM t WHERE igrac_id = ?1) AS ima`,
        ).bind(ja.id, od),
      ]);
      r = lista;
      const m = mesto.results[0] as { od: number; mesto: number; ima: number } | undefined;
      svi = { mesto: m?.ima ? m.mesto : null, od: m?.od ?? 0 };
    } else {
      r = await upit.all();
    }
    // Prosek se prikazuje tek posle 3 partije.
    const lista = (r.results as { partija: number; prosek: number | null }[]).map((x) => ({
      ...x,
      prosek: x.partija >= 3 ? x.prosek : null,
    }));
    return json({ period, poredak: prosek ? "prosek" : "ukupno", od, lista, svi });
  }

  // Prisustvo dok je aplikacija otvorena: /ws/prisustvo?id=...&token=...&dostupan=1&s=pocetna|igra|drugo
  if (put === "/ws/prisustvo") {
    const ja = await prijavljen(req, env);
    if (!ja) return greska("Nisi prijavljen.", 401);
    if (req.headers.get("Upgrade") !== "websocket") return greska("Treba WebSocket.", 426);
    const zaglavlja = new Headers(req.headers);
    zaglavlja.set("X-Igrac-Id", ja.id);
    zaglavlja.set("X-Igrac-Ime", encodeURIComponent(ja.ime));
    zaglavlja.set("X-Igrac-Avatar", encodeURIComponent(ja.avatar));
    zaglavlja.set("X-Igrac-Nadimak", encodeURIComponent(javnoIme(ja)));
    zaglavlja.set("X-Dostupan", url.searchParams.get("dostupan") === "1" ? "1" : "0");
    zaglavlja.set("X-Stanje", url.searchParams.get("s") ?? "");
    const red = env.RED.get(env.RED.idFromName("red"));
    return red.fetch(new Request("https://red/prisustvo", { headers: zaglavlja }));
  }

  // WebSocket: /ws/KOD?id=...&token=...
  const ws = put.match(/^\/ws\/([A-Za-z0-9]{6})$/);
  if (ws) {
    const kod = ws[1].toUpperCase();
    // Aplikacija na grešku bez veze pokušava ponovo zauvek: veza se zato zatvara sa razlogom.
    const odbij = req.headers.get("Upgrade") === "websocket";
    if (!KOD_REGEX.test(kod)) return odbij ? odbijVezu(4004, "Soba ne postoji ili je istekla.") : greska("Pogrešan kod.", 400);
    const ja = await prijavljen(req, env);
    if (!ja) return odbij ? odbijVezu(4003, "Nisi prijavljen.") : greska("Nisi prijavljen.", 401);
    const zaglavlja = new Headers(req.headers);
    zaglavlja.set("X-Igrac-Id", ja.id);
    zaglavlja.set("X-Igrac-Ime", encodeURIComponent(ja.ime));
    zaglavlja.set("X-Igrac-Avatar", encodeURIComponent(ja.avatar));
    const izabrano = izabranoIme(ja);
    if (izabrano) zaglavlja.set("X-Igrac-Nadimak", encodeURIComponent(izabrano));
    // Verzija aplikacije (?v=android-2115) ide u rezultat partije, bez dodatnog upisa u bazu.
    zaglavlja.set("X-Verzija", url.searchParams.get("v") ?? "");
    const soba = env.SOBA.get(env.SOBA.idFromName(kod));
    return soba.fetch(new Request("https://soba/ws", { headers: zaglavlja }));
  }

  return greska("Nije pronađeno.", 404);
}

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    try {
      // Zaštita od spama: previše zahteva sa jedne IP adrese dobija 429 pre baze i soba (src/ogranicenja.ts).
      const put = new URL(req.url).pathname;
      const ip = req.headers.get("cf-connecting-ip");
      ctx.waitUntil(upisiAkoTreba(env.DB));
      const preko = await prekoraceno(env, ip, ogranicenjaZa(req.method, put));
      if (preko) {
        izbroj(`zastita_429_${preko}`);
        return previseZahteva();
      }
      // App Check potvrda (src/provera.ts): broji se za mejl sa statistikom; sa APP_CHECK=strogo
      // zahtevi bez nje dobijaju nižu granicu, ali igra nikad ne staje.
      if (put.startsWith("/api/") && req.method !== "OPTIONS" && put !== "/api/verzija") {
        const ishod = await proveriPotvrdu(req.headers.get("x-firebase-appcheck"));
        const platforma = ishod.stanje === "ok" ? ishod.platforma : (verzijaAplikacije(req.headers.get("x-verzija"))?.platforma ?? "");
        izbroj(`potvrda_${ishod.stanje}`, platforma);
        if (ishod.stanje !== "ok" && env.APP_CHECK?.trim() === "strogo" && (await prekoraceno(env, ip, ["bez_potvrde"]))) {
          izbroj("zastita_429_bez_potvrde");
          return previseZahteva();
        }
      }
      return await obradi(req, env, ctx);
    } catch (e) {
      if (e instanceof Zabranjen) return greska("Tvoj nalog je zabranjen zbog prijava drugih igrača.", 403);
      throw e;
    }
  },

  // Cron u 6:00 i 7:00 UTC: jedan od ta dva je 8:00 u Beogradu (zimsko i letnje vreme).
  // Cron u 18:00 i 19:00 UTC: jedan od ta dva je 20:00 u Beogradu ("Kviz veče").
  async scheduled(_ctrl: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    if (satUBeogradu() !== 8) return;
    ctx.waitUntil(
      (async () => {
        await jutarnjiPush(env);
        await izvestajAdminu(env);
        await jutarnjiIzvestaji(env);
        // Ključevi telefona koji se dva meseca nisu javili.
        await env.DB.prepare("DELETE FROM push_kljucevi WHERE azuriran < ?").bind(Date.now() - 60 * 24 * 60 * 60 * 1000).run();
        // Obaveštenja u aplikaciji starija od 30 dana.
        await env.DB.prepare("DELETE FROM poruke WHERE vreme < ?").bind(Date.now() - ZIVOT_PORUKE).run();
        // Snimci za igru protiv senke stariji od 30 dana.
        await env.DB.prepare("DELETE FROM senke WHERE kraj < ?").bind(Date.now() - ZIVOT_SENKE).run();
        await env.DB.prepare("DELETE FROM dueli WHERE snimak NOT IN (SELECT id FROM senke)").run();
        await env.DB.prepare("DELETE FROM odlozeni WHERE vreme < ?").bind(Date.now() - ODLOZENI_ROK).run();
        // Dani aktivnosti stariji od 400 dana (zadržavanje se računa najviše 30 dana unazad).
        await env.DB.prepare("DELETE FROM aktivnost WHERE dan < ?").bind(danas(Date.now() - 400 * 24 * 60 * 60 * 1000)).run();
        // Pozivi u sobe starije od 24 sata (soba je tada već obrisana).
        await env.DB.prepare("DELETE FROM pozivi WHERE vreme < ?").bind(Date.now() - ZIVOT_SOBE).run();
      })(),
    );
  },
} satisfies ExportedHandler<Env>;

/** Značke igrača (za otključane avatare). */
async function znackeIgraca(env: Env, id: string): Promise<string[]> {
  const r = await env.DB.prepare("SELECT znacka FROM znacke WHERE igrac_id = ?").bind(id).all<{ znacka: string }>();
  return r.results.map((z) => z.znacka);
}
