// Brza igra sa nepoznatima: red čekanja (jedan Durable Object za sve). Ko pritisne "Brza igra",
// čeka do 12 s po zahtevu (aplikacija ponavlja do oko minut). Dvoje koji čekaju dobijaju novu
// nasumičnu sobu, a ko stigne u narednih 20 s ulazi u nju dok ih nema 6. Red je samo u memoriji
// (bez upisa u bazu).
//
// Prisustvo: dok je igrač na početnom ekranu (aplikacija u prvom planu), drži WebSocket ovde
// (/prisustvo). Objekat šalje koliko je ljudi u Kvizu, a onima koji su "Dostupni za brzu igru"
// javlja kad neko traži partiju ({t:'trazi'}), da mogu da se priključe. Ni ovo ne piše u bazu.
import { DurableObject } from "cloudflare:workers";
import { noviKod } from "./igra";
import type { Env } from "./index";
import { porukaTrazi, jedinstveni, type Prisutan, type Trazi } from "./prisustvo";

// Kraće od tipičnog gašenja neaktivne veze na mobilnoj mreži; aplikacija ponavlja zahtev do oko minut.
const CEKANJE = 12_000;
const OTVORENA = 20_000;
/** Koliko dugo se drugima prikazuje "X traži partiju" (koliko i traženje u aplikaciji). */
export const TRAZI = 15_000;
export const NAJVISE_NASUMICNA = 6;

interface Cekalac {
  id: string;
  odgovori: (kod: string | null) => void;
  tajmer: ReturnType<typeof setTimeout>;
}

export class Red extends DurableObject<Env> {
  private cekaju: Cekalac[] = [];
  private traze = new Map<string, Trazi & { tajmer: ReturnType<typeof setTimeout> }>();
  private brojTajmer: ReturnType<typeof setTimeout> | null = null;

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
    for (const v of this.veze()) if (v.p.dostupan && v.p.id !== id) Red.posalji(v.ws, m);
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
    };
    const [klijent, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server, [p.id]);
    server.serializeAttachment(p);
    const ids = new Set(this.veze().map((v) => v.p.id));
    ids.add(p.id);
    Red.posalji(server, { t: "broj", n: ids.size - 1 });
    if (p.dostupan) this.posaljiTrazenja(server, p);
    this.javiBroj();
    return new Response(null, { status: 101, webSocket: klijent });
  }

  async webSocketMessage(ws: WebSocket, poruka: string | ArrayBuffer) {
    if (typeof poruka !== "string") return;
    let m: { t?: unknown; da?: unknown };
    try {
      m = JSON.parse(poruka);
    } catch {
      return;
    }
    if (m.t !== "dostupan") return;
    const p = ws.deserializeAttachment() as Prisutan | null;
    if (!p) return;
    p.dostupan = m.da === true;
    ws.serializeAttachment(p);
    if (p.dostupan) this.posaljiTrazenja(ws, p);
  }

  async webSocketClose(ws: WebSocket, kod: number) {
    try {
      ws.close(kod === 1005 || kod === 1006 ? 1000 : kod, "kraj");
    } catch {
      // Već zatvoreno.
    }
    this.javiBroj(ws);
  }

  async webSocketError(ws: WebSocket) {
    this.javiBroj(ws);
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
