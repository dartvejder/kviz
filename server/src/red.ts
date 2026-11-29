// Brza igra sa nepoznatima: red čekanja (jedan Durable Object za sve). Ko pritisne "Brza igra",
// čeka do 12 s po zahtevu (aplikacija ponavlja do oko minut). Dvoje koji čekaju dobijaju novu
// nasumičnu sobu, a ko stigne u narednih 20 s ulazi u nju dok ih nema 6. Spisak ljudi na mreži
// se nigde ne prikazuje, a red je samo u memoriji (bez upisa u bazu).
import { DurableObject } from "cloudflare:workers";
import { noviKod } from "./igra";
import type { Env } from "./index";

// Kraće od tipičnog gašenja neaktivne veze na mobilnoj mreži; aplikacija ponavlja zahtev do oko minut.
const CEKANJE = 12_000;
const OTVORENA = 20_000;
export const NAJVISE_NASUMICNA = 6;

interface Cekalac {
  id: string;
  odgovori: (kod: string | null) => void;
  tajmer: ReturnType<typeof setTimeout>;
}

export class Red extends DurableObject<Env> {
  private cekaju: Cekalac[] = [];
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
    const id = url.searchParams.get("id") ?? "";
    if (!id) return new Response("nema id", { status: 400 });
    if (url.pathname === "/odustani") {
      this.skloni(id);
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
      if (!kod) return Response.json({ kod: null });
      this.otvorena = { kod, od: Date.now(), ids: [c.id, id] };
      return Response.json({ kod });
    }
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
