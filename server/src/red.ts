// Brza igra sa nepoznatima: red čekanja (jedan Durable Object za sve). Ko pritisne "Brza igra",
// čeka do 12 s po zahtevu (aplikacija ponavlja do oko minut). Dvoje koji čekaju dobijaju novu
// nasumičnu sobu, a ko stigne u narednih 20 s ulazi u nju dok ih nema 6. Red je samo u memoriji
// (bez upisa u bazu).
//
// Prisustvo: dok je aplikacija u prvom planu, drži WebSocket ovde (/prisustvo) i javlja gde je
// igrač (početni ekran, partija, drugo). Objekat šalje koliko je ljudi u Kvizu, onima na početnom
// ekranu koji su "Dostupni za brzu igru" javlja kad neko traži partiju ({t:'trazi'}), a poziv
// prijatelja u sobu dok je igrač usred partije čuva uz njegovu vezu i šalje kad partija završi
// ({t:'poziv'}). Ni ovo ne piše u bazu; pola sata posle poziva pamti (u svom skladištu, ne u D1)
// u koje je sobe ko pozvan, da te sobe odmah vide kad otvori Kviz, uđe u partiju ili izađe.
import { emojiAvatara } from "./avatari";
import { DurableObject } from "cloudflare:workers";
import { noviKod, type StanjePoziva } from "./igra";
import type { Env } from "./index";
import { KRUG } from "./krug";
import {
  ishodPoziva,
  jedinstveni,
  komeJavitiUlazak,
  listaIdova,
  NedavniPozivi,
  pushUlaska,
  naCekanje,
  porukaTrazi,
  slobodanZaBrzu,
  stanjeIz,
  type Ishod,
  type PozivNaCekanju,
  type Prisutan,
  type Trazi,
} from "./prisustvo";
import { pushIgracima } from "./push";

/** Poziv za aplikaciju (dijalog "X te zove u igru"). */
const porukaPoziva = (p: PozivNaCekanju, kasnije: boolean) => ({ t: "poziv", ...p, kasnije });

/** Push poziva (kad pozvani nema otvorenu aplikaciju). */
export const pushPoziva = (kod: string, ime: string, avatar: string) => ({
  naslov: `${emojiAvatara(avatar)} ${ime} te zove u Kviz`,
  tekst: `Soba ${kod} te čeka. Dodirni da uđeš.`,
  podaci: { tip: "poziv", kod, ime },
  tag: `poziv-${kod}`,
});

// Kraće od tipičnog gašenja neaktivne veze na mobilnoj mreži; aplikacija ponavlja zahtev do oko minut.
const CEKANJE = 12_000;
const OTVORENA = 20_000;
/** Koliko dugo se drugima prikazuje "X traži partiju" (koliko i traženje u aplikaciji). */
export const TRAZI = 15_000;
export const NAJVISE_NASUMICNA = 6;
/** Koliko dugo se soba obaveštava gde je pozvani (otvorio Kviz, u partiji, izašao). */
const PRATI_POZIV = 30 * 60_000;

/** Poziv koji se prati: kad je poslat i šta soba poslednje zna o pozvanom. */
interface Pracen {
  vreme: number;
  s: StanjePoziva;
}

interface Cekalac {
  id: string;
  odgovori: (kod: string | null) => void;
  tajmer: ReturnType<typeof setTimeout>;
}

export class Red extends DurableObject<Env> {
  private cekaju: Cekalac[] = [];
  private traze = new Map<string, Trazi & { tajmer: ReturnType<typeof setTimeout> }>();
  private brojTajmer: ReturnType<typeof setTimeout> | null = null;
  private nedavni = new NedavniPozivi();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    // Aplikacija na 30 s šalje "ping" da mobilna mreža ne ugasi vezu; odgovor ne budi objekat.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  private veze(bez?: WebSocket): { ws: WebSocket; p: Prisutan }[] {
    const r: { ws: WebSocket; p: Prisutan }[] = [];
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === bez || ws.readyState !== WebSocket.OPEN) continue;
      const p = ws.deserializeAttachment() as Prisutan | null;
      if (p) r.push({ ws, p });
    }
    return r;
  }

  private static posalji(ws: WebSocket, m: unknown) {
    try {
      ws.send(JSON.stringify(m));
    } catch {
      // Veza se upravo zatvara.
    }
  }

  /** Svima: koliko je drugih ljudi u Kvizu (zbirno, najviše jednom u sekundi). */
  private javiBroj(bez?: WebSocket) {
    if (this.brojTajmer) return;
    this.brojTajmer = setTimeout(() => {
      this.brojTajmer = null;
      const veze = this.veze(bez);
      const ids = new Set(veze.map((v) => v.p.id));
      for (const v of veze) Red.posalji(v.ws, { t: "broj", n: ids.size - 1 });
    }, 1000);
  }

  private trazi(id: string, avatar: string, nadimak: string) {
    if (this.traze.has(id)) return;
    const t = { id, k: crypto.randomUUID(), avatar, nadimak, do: Date.now() + TRAZI };
    const tajmer = setTimeout(() => this.prestaoDaTrazi(id), TRAZI);
    this.traze.set(id, { ...t, tajmer });
    const m = porukaTrazi(t, Date.now());
    for (const v of this.veze()) if (slobodanZaBrzu(v.p) && v.p.id !== id) Red.posalji(v.ws, m);
  }

  private prestaoDaTrazi(id: string) {
    const t = this.traze.get(id);
    if (!t) return;
    clearTimeout(t.tajmer);
    this.traze.delete(id);
    for (const v of this.veze()) if (v.p.dostupan && v.p.id !== id) Red.posalji(v.ws, { t: "trazi-kraj", k: t.k });
  }

  private posaljiTrazenja(ws: WebSocket, p: Prisutan) {
    const sad = Date.now();
    for (const t of this.traze.values()) if (t.id !== p.id && t.do > sad) Red.posalji(ws, porukaTrazi(t, sad));
  }

  private prisustvo(req: Request): Response {
    const z = req.headers;
    const d = (k: string) => decodeURIComponent(z.get(k) ?? "");
    const p: Prisutan = {
      id: z.get("X-Igrac-Id") ?? "",
      ime: d("X-Igrac-Ime"),
      avatar: d("X-Igrac-Avatar"),
      nadimak: d("X-Igrac-Nadimak"),
      dostupan: z.get("X-Dostupan") === "1",
      stanje: stanjeIz(z.get("X-Stanje") || undefined),
      ...(z.get("X-Stanje") ? {} : { stari: true as const }),
    };
    const [klijent, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [p.id]);
    server.serializeAttachment(p);
    const ids = new Set(this.veze(server).map((v) => v.p.id));
    const vecTu = ids.has(p.id);
    ids.add(p.id);
    Red.posalji(server, { t: "broj", n: ids.size - 1 });
    if (slobodanZaBrzu(p)) this.posaljiTrazenja(server, p);
    this.javiBroj();
    if (!vecTu) this.ctx.waitUntil(this.javiUlazak(p).catch((e) => console.log("Ulazak:", e)));
    if (!p.stari) this.ctx.waitUntil(this.pratiPozvanog(p.id));
    return new Response(null, { status: 101, webSocket: klijent });
  }

  async webSocketMessage(ws: WebSocket, poruka: string | ArrayBuffer) {
    if (typeof poruka !== "string") return;
    let m: { t?: unknown; da?: unknown; s?: unknown };
    try {
      m = JSON.parse(poruka);
    } catch {
      return;
    }
    const p = ws.deserializeAttachment() as Prisutan | null;
    if (!p) return;
    const bio = slobodanZaBrzu(p);
    const uIgri = p.stanje === "igra";
    if (m.t === "dostupan") p.dostupan = m.da === true;
    else if (m.t === "stanje") p.stanje = stanjeIz(m.s);
    else return;
    // Završio partiju: pozivi koji su čekali stižu sada.
    const cekaju = p.stanje !== "igra" ? (p.cekaju ?? []) : [];
    if (cekaju.length) delete p.cekaju;
    ws.serializeAttachment(p);
    if (!bio && slobodanZaBrzu(p)) this.posaljiTrazenja(ws, p);
    if (cekaju.length) await this.isporuci(ws, p.id, cekaju);
    if (uIgri !== (p.stanje === "igra")) this.ctx.waitUntil(this.pratiPozvanog(p.id));
  }

  /**
   * Pozvani je otvorio Kviz, ušao u partiju ili izašao: sobe u koje je pozvan (poslednjih pola sata)
   * to odmah prikazuju u redu "Pozvani". Šalje se samo promena; soba koja više ne čeka se zaboravlja.
   */
  private async pratiPozvanog(id: string, bez?: WebSocket) {
    try {
      const pozivi = await this.ctx.storage.list<Pracen>({ prefix: `p:${id}:` });
      if (!pozivi.size) return;
      const njegove = this.veze(bez).filter((v) => v.p.id === id && !v.p.stari);
      const sada: StanjePoziva = !njegove.length
        ? "otisao"
        : njegove.every((v) => v.p.stanje === "igra")
          ? "igra"
          : "stiglo";
      const sad = Date.now();
      for (const [kljuc, r] of pozivi) {
        if (sad - r.vreme > PRATI_POZIV) {
          await this.ctx.storage.delete(kljuc);
          continue;
        }
        if (r.s === sada) continue;
        const kod = kljuc.slice(kljuc.lastIndexOf(":") + 1);
        if (await this.javiSobi(kod, id, sada)) await this.ctx.storage.put(kljuc, { ...r, s: sada });
        else await this.ctx.storage.delete(kljuc);
      }
    } catch (e) {
      console.log("Praćenje poziva:", e);
    }
  }

  /** Šalje pozive koji su čekali, samo za sobe koje još čekaju igrače (soba to i zapisuje). */
  private async isporuci(ws: WebSocket, id: string, cekaju: PozivNaCekanju[]) {
    for (const c of cekaju) {
      if (!(await this.javiSobi(c.kod, id, "stiglo"))) continue;
      Red.posalji(ws, porukaPoziva(c, true));
    }
  }

  /** Javlja sobi šta je sa pozivom; vraća da li soba još čeka igrače. */
  private async javiSobi(kod: string, id: string, stanje: StanjePoziva): Promise<boolean> {
    try {
      const r = await this.env.SOBA.get(this.env.SOBA.idFromName(kod)).fetch("https://soba/poziv-stanje", {
        method: "POST",
        body: JSON.stringify({ id, stanje }),
      });
      return r.ok && ((await r.json()) as { vazi: boolean }).vazi;
    } catch {
      return false;
    }
  }

  /**
   * Poziv prijateljima u sobu: ko je u aplikaciji, a nije usred partije, dobija ga odmah; ko je
   * usred partije, dobija ga čim završi; ko nema otvorenu aplikaciju, dobija push (radi Worker).
   */
  private pozovi(
    kod: string,
    od: { id?: string; ime: string; avatar: string; medjusobno?: boolean },
    kome: string[],
  ): { ishodi: Record<string, Ishod>; vec: Record<string, string> } {
    const ishodi: Record<string, Ishod> = {};
    const vec: Record<string, string> = {};
    const sve = this.veze();
    const sad = Date.now();
    const p: PozivNaCekanju = { kod, ime: od.ime, avatar: od.avatar, vreme: sad };
    for (const id of kome) {
      if (od.id) {
        // Pozvali su jedno drugo u isto vreme: važi raniji poziv, ovaj se ne šalje.
        const njegova = od.medjusobno ? this.nedavni.obrnut(od.id, id, kod, sad) : null;
        if (njegova) {
          vec[id] = njegova;
          continue;
        }
        this.nedavni.zapamti(od.id, id, kod, sad);
      }
      const njegove = sve.filter((v) => v.p.id === id && !v.p.stari);
      const ishod = ishodPoziva(njegove.map((v) => v.p));
      ishodi[id] = ishod;
      // Soba pola sata saznaje gde je pozvani (vidi pratiPozvanog).
      this.ctx.storage.put(`p:${id}:${kod}`, { vreme: sad, s: ishod } satisfies Pracen).catch(() => {});
      for (const v of njegove) {
        if (ishod === "stiglo") {
          Red.posalji(v.ws, porukaPoziva(p, false));
        } else {
          v.p.cekaju = naCekanje(v.p.cekaju, p);
          v.ws.serializeAttachment(v.p);
        }
      }
    }
    return { ishodi, vec };
  }

  /** Poslednja veza igrača se zatvorila: sobe u koje je pozvan vide da je izašao iz Kviza. */
  private izasao(ws: WebSocket) {
    const p = ws.deserializeAttachment() as Prisutan | null;
    if (!p || p.stari || this.veze(ws).some((v) => v.p.id === p.id)) return;
    this.ctx.waitUntil(this.pratiPozvanog(p.id, ws));
  }

  /** Veza se zatvorila usred partije: pozivi koji su čekali idu kao push (ako nema druge veze). */
  private izgubljeniPozivi(ws: WebSocket) {
    const p = ws.deserializeAttachment() as Prisutan | null;
    if (!p?.cekaju?.length) return;
    if (this.veze(ws).some((v) => v.p.id === p.id)) return;
    const cekaju = p.cekaju;
    delete p.cekaju;
    try {
      ws.serializeAttachment(p);
    } catch {
      // Zatvorena veza.
    }
    this.ctx.waitUntil(
      (async () => {
        for (const c of cekaju) {
          if (!(await this.javiSobi(c.kod, p.id, "push"))) continue;
          await pushIgracima(this.env, [p.id], "pozivi", pushPoziva(c.kod, c.ime, c.avatar));
        }
      })().catch((e) => console.log("Pozivi na čekanju:", e)),
    );
  }

  async webSocketClose(ws: WebSocket, kod: number) {
    this.izgubljeniPozivi(ws);
    this.izasao(ws);
    try {
      ws.close(kod === 1005 || kod === 1006 ? 1000 : kod, "kraj");
    } catch {
      // Već zatvoreno.
    }
    this.javiBroj(ws);
  }

  async webSocketError(ws: WebSocket) {
    this.izgubljeniPozivi(ws);
    this.izasao(ws);
    this.javiBroj(ws);
  }

  /** Krug prijatelja onih koji prate ulaske (JAVI_ULAZAK), čuva se 10 minuta. */
  private krugovi = new Map<string, { do: number; ids: Set<string> }>();

  private async krugOd(ko: string): Promise<Set<string>> {
    const k = this.krugovi.get(ko);
    if (k && k.do > Date.now()) return k.ids;
    const r = await this.env.DB.prepare(KRUG).bind(ko).all<{ id: string }>();
    const ids = new Set(r.results.map((x) => x.id));
    this.krugovi.set(ko, { do: Date.now() + 10 * 60_000, ids });
    return ids;
  }

  /**
   * Prijatelj je upravo otvorio aplikaciju (prva veza prisustva): push onima iz JAVI_ULAZAK
   * kojima je u krugu, najviše jednom u 3 sata po prijatelju (vreme se čuva u skladištu objekta).
   */
  private async javiUlazak(p: Prisutan) {
    const prate = listaIdova(this.env.JAVI_ULAZAK).filter((ko) => ko !== p.id);
    if (!prate.length) return;
    const krugovi = new Map<string, Set<string>>();
    for (const ko of prate) krugovi.set(ko, await this.krugOd(ko));
    const kljuc = (ko: string) => `ulazak:${ko}:${p.id}`;
    const poslednje = await this.ctx.storage.get<number>(prate.map(kljuc));
    const sad = Date.now();
    const kome = komeJavitiUlazak(p.id, prate, (ko) => !!krugovi.get(ko)?.has(p.id), (ko) => poslednje.get(kljuc(ko)), sad);
    if (!kome.length) return;
    await this.ctx.storage.put(Object.fromEntries(kome.map((ko) => [kljuc(ko), sad])));
    await pushIgracima(this.env, kome, "pozivi", pushUlaska(p));
  }

  /** Ko je trenutno u Kvizu (za /api/prisutni; Worker odlučuje šta ko sme da vidi). */
  prisutni(): Prisutan[] {
    return jedinstveni(this.veze().map((v) => v.p));
  }
  private otvorena: { kod: string; od: number; ids: string[] } | null = null;

  /** Da li je iko od [drugi] blokirao [id], ili [id] nekog od njih. */
  private async blokiran(id: string, drugi: string[]): Promise<boolean> {
    if (!drugi.length) return false;
    const mesta = drugi.map((_, i) => `?${i + 2}`).join(",");
    const r = await this.env.DB.prepare(
      `SELECT 1 AS da FROM raskidi WHERE blok = 1 AND ((ko = ?1 AND sa IN (${mesta})) OR (sa = ?1 AND ko IN (${mesta}))) LIMIT 1`,
    )
      .bind(id, ...drugi)
      .first();
    return !!r;
  }

  private skloni(id: string) {
    const c = this.cekaju.find((x) => x.id === id);
    if (!c) return;
    clearTimeout(c.tajmer);
    this.cekaju = this.cekaju.filter((x) => x !== c);
    c.odgovori(null);
  }

  private async novaSoba(moderatorId: string): Promise<string | null> {
    for (let i = 0; i < 5; i++) {
      const kod = noviKod();
      const r = await this.env.SOBA.get(this.env.SOBA.idFromName(kod)).fetch("https://soba/init", {
        method: "POST",
        body: JSON.stringify({ kod, moderatorId, nasumicna: true }),
      });
      if (r.ok) return kod;
    }
    return null;
  }

  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    if (url.pathname === "/prisustvo") {
      if (req.headers.get("Upgrade") !== "websocket") return new Response("treba WebSocket", { status: 426 });
      return this.prisustvo(req);
    }
    if (url.pathname === "/prisutni") return Response.json({ lista: this.prisutni() });
    if (url.pathname === "/pozovi" && req.method === "POST") {
      const t = (await req.json()) as {
        kod: string;
        id?: string;
        ime: string;
        avatar: string;
        kome: string[];
        medjusobno?: boolean;
      };
      return Response.json(this.pozovi(t.kod, t, t.kome));
    }
    const id = url.searchParams.get("id") ?? "";
    if (!id) return new Response("nema id", { status: 400 });
    if (url.pathname === "/odustani") {
      this.skloni(id);
      this.prestaoDaTrazi(id);
      return Response.json({ ok: true });
    }
    if (url.pathname !== "/udji") return new Response("nije pronađeno", { status: 404 });
    // Isti igrač sa drugog zahteva (npr. ponovni pokušaj): stari zahtev se završava.
    this.skloni(id);
    const sad = Date.now();
    const o = this.otvorena;
    if (o && sad - o.od < OTVORENA && o.ids.length < NAJVISE_NASUMICNA && !o.ids.includes(id)) {
      if (!(await this.blokiran(id, o.ids))) {
        o.ids.push(id);
        this.prestaoDaTrazi(id);
        return Response.json({ kod: o.kod });
      }
    }
    for (const c of [...this.cekaju]) {
      if (await this.blokiran(id, [c.id])) continue;
      if (!this.cekaju.includes(c)) continue;
      clearTimeout(c.tajmer);
      this.cekaju = this.cekaju.filter((x) => x !== c);
      // Moderator je onaj ko je prvi čekao; on pokreće partiju.
      const kod = await this.novaSoba(c.id);
      c.odgovori(kod);
      this.prestaoDaTrazi(c.id);
      this.prestaoDaTrazi(id);
      if (!kod) return Response.json({ kod: null });
      this.otvorena = { kod, od: Date.now(), ids: [c.id, id] };
      return Response.json({ kod });
    }
    // Niko ne čeka: dostupni na početnom ekranu vide "X traži partiju".
    this.trazi(id, url.searchParams.get("avatar") ?? "", url.searchParams.get("nadimak") ?? "");
    const kod = await new Promise<string | null>((odgovori) => {
      const tajmer = setTimeout(() => {
        this.cekaju = this.cekaju.filter((x) => x.id !== id || x.tajmer !== tajmer);
        odgovori(null);
      }, CEKANJE);
      this.cekaju.push({ id, odgovori, tajmer });
    });
    return Response.json({ kod });
  }
}
