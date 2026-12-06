// Jedna soba = jedan Durable Object. Drži igrače, opcije, tajmer i bodovanje.
// WebSocket hibernacija: stanje je uvek u storage-u, ne samo u memoriji.
import { emojiAvatara, razlicitAvatar } from "./avatari";
import { odgovoriZaIstoriju, pitanjaZaIstoriju, podaciZaIstoriju, vrstaPartije } from "./istorija";
import { DurableObject } from "cloudflare:workers";
import {
  imaGlasanje,
  moderatorRevansa,
  ODBROJAVANJE_REVANSA,
  stanjeGlasanja,
  opisPitanja,
  DODATAK_ZA_OPIS,
  smeDalje,
  IZAZOV_OPCIJE,
  PODRAZUMEVANE_OPCIJE,
  REAKCIJE,
  pregledSobe,
  novoStanjePoziva,
  dodajPozvane,
  noviSlot,
  type Pozvan,
  bodujPitanje,
  ispravneOpcije,
  polaPola,
  primeniDupli,
  seme,
  napraviPitanje,
  novoStanje,
  noviKod,
  pregledPartije,
  svePrimljeno,
  zapamtiOdgovore,
  azurirajNizove,
  BRZA_OPCIJE,
  ODBROJAVANJE_BRZE,
  ODBROJAVANJE_SENKE,
  SENKA_ID,
  originalniOdgovor,
  odgovorSenke,
  type Senka,
  izmesajTimove,
  rasporediUTimove,
  rezultatTimova,
  znackeIzPartije,
  type Tezina,
  type Igrac,
  type Stanje,
  porukaDuela,
  NE_ZNAM,
  pauziraj,
  nastavi,
} from "./igra";
import type { Env } from "./index";
import { banka } from "./pitanja";
import { uRed, type Uspeh } from "./banka";
import { nizDana } from "./period";
import { pushIgracima } from "./push";
import { nadimak } from "./nadimci";
import { verzijaAplikacije } from "./verzija";
import { NAJVISE_NASUMICNA } from "./red";

/**
 * Pauza posle otkrivanja odgovora (sekunde); starije sobe nemaju opciju pa važi 5 s.
 * Kad pitanje ima kratak opis, pauza je duža za DODATAK_ZA_OPIS, da stigne da se pročita.
 */
const pauzaS = (s: Stanje) =>
  (s.opcije.pauza ?? 5) + (opisPitanja(s.pitanja[s.trenutno]?.id) ? DODATAK_ZA_OPIS : 0);
const pauzaMs = (s: Stanje) => pauzaS(s) * 1000;
const ZIVOT_SOBE = 24 * 60 * 60 * 1000;
const PROZIVKA = 60_000;
const MAX_IGRACA = 30;
/** Moderator dobija najviše jedan push "neko je u tvojoj sobi" na 2 minuta. */
const PUSH_RAZMAK = 2 * 60_000;
/** Moderator bez veze toliko dugo predaje ulogu prvom povezanom igraču (sobe sa društvom). */
const PREDAJA_MODERATORA = 2 * 60_000;

interface Prikljucak {
  igracId: string;
}

/**
 * Odbijen ulazak u sobu: veza se prihvati pa odmah zatvori sa kodom i razlogom, da aplikacija zna
 * zašto (4004: soba ne postoji ili je istekla, 4003: ne može unutra). Ranije je odgovor bio 404/403
 * bez veze, pa je aplikacija pokušavala ponovo zauvek i vrtela se na "učitavanju".
 */
export function odbijVezu(kod: 4003 | 4004, razlog: string): Response {
  const par = new WebSocketPair();
  par[1].accept();
  par[1].close(kod, razlog);
  return new Response(null, { status: 101, webSocket: par[0] });
}

export class Soba extends DurableObject<Env> {
  private stanje: Stanje | null = null;
  /** "Igraj sam": pitanja izabrana pri pravljenju sobe (samo u memoriji, za prvu partiju). */
  private pripremljena: ReturnType<Soba["izaberiPitanja"]> | null = null;
  /** Poslednja reakcija po igraču (u memoriji), da se ne zatrpa soba. */
  private reakcije = new Map<string, number>();

  private async ucitaj(): Promise<Stanje | null> {
    if (!this.stanje) this.stanje = (await this.ctx.storage.get<Stanje>("s")) ?? null;
    return this.stanje;
  }

  private async sacuvaj(s: Stanje) {
    this.stanje = s;
    await this.ctx.storage.put("s", s);
    await this.zakaziAlarm(s);
  }

  /**
   * Da li je igrač sada povezan. Veza koja se upravo zatvara ([bez], u webSocketClose) se ne računa:
   * getWebSockets je tada još vraća, pa je soba mislila da je moderator i dalje tu.
   */
  private povezan(id: string, bez?: WebSocket): boolean {
    return this.ctx.getWebSockets(id).some((w) => w !== bez && w.readyState === WebSocket.OPEN);
  }

  private async zakaziAlarm(s: Stanje, bez?: WebSocket) {
    const rokovi = [s.napravljena + ZIVOT_SOBE];
    // Pauzirana partija (igra sam, aplikacija u pozadini): sat stoji.
    if (s.faza === "pitanje" && !s.pauzaOd) rokovi.push(s.krajPitanja);
    if (s.faza === "otkriveno" && !s.pauzaOd) rokovi.push(s.krajPitanja + pauzaMs(s));
    if (s.prozivkaDo) rokovi.push(s.prozivkaDo);
    if (s.startU && (s.faza === "cekaonica" || s.faza === "kraj")) rokovi.push(s.startU);
    if (s.revansU && s.faza === "kraj") rokovi.push(s.revansU);
    const senka = this.sledeciOdgovorSenke(s);
    if (senka) rokovi.push(senka);
    if (s.faza === "cekaonica" && !s.nasumicna && !s.izazov && !s.senka) {
      const predaja = await this.rokPredaje(s, bez);
      if (predaja) rokovi.push(predaja);
    }
    // Nikad alarm u prošlosti: rok koji alarm ne obradi bi ga palio u krug
    // (2026-12-02: dve pauzirane partije stare 24h potrošile su dnevni limit Durable Objects).
    await this.ctx.storage.setAlarm(Math.max(Math.min(...rokovi), Date.now() + 1000));
  }

  /** Kad senka odgovara na trenutno pitanje (epoch ms), ako još nije. */
  private sledeciOdgovorSenke(s: Stanje): number | null {
    if (!s.senka || s.faza !== "pitanje" || SENKA_ID in s.odgovori) return null;
    const [original, ms] = s.senka.odgovori[s.trenutno] ?? [-1, 0];
    if (original < 0) return null;
    const kada = s.pocetakPitanja + ms;
    return kada < s.krajPitanja ? kada : null;
  }

  /** Senka odgovara kad dođe njeno vreme (isti tekst odgovora kao u snimljenoj partiji). */
  private odgovoriZaSenku(s: Stanje, sad: number) {
    const kada = this.sledeciOdgovorSenke(s);
    if (!kada || sad < kada || !s.senka) return;
    const p = s.pitanja[s.trenutno];
    const red = this.redOdgovora(p.id);
    const izbor = red ? odgovorSenke(p, s.senka.odgovori[s.trenutno][0], red) : null;
    if (izbor == null) return;
    s.odgovori[SENKA_ID] = { izbor, vreme: kada - s.pocetakPitanja };
    if (svePrimljeno(s)) this.otkrij(s);
  }

  /** Odgovori pitanja redom iz banke: [tačan, netačan1, netačan2, netačan3]. */
  private redOdgovora(id: number): string[] | null {
    const z = banka.poId.get(id);
    return z ? [z[3], z[4], z[5], z[6]] : null;
  }

  /**
   * Moderator koji je otišao (zatvorio aplikaciju) ne drži sobu zarobljenu: posle 2 minuta bez veze
   * uloga prelazi na prvog povezanog igrača. Vraća kada treba proveriti, ili null.
   */
  private async rokPredaje(s: Stanje, bez?: WebSocket): Promise<number | null> {
    if (!s.moderatorId || this.povezan(s.moderatorId, bez)) {
      await this.ctx.storage.delete("modOtisao");
      return null;
    }
    const drugi = s.igraci.some((i) => i.id !== s.moderatorId && this.povezan(i.id, bez));
    if (!drugi) return null;
    let od = await this.ctx.storage.get<number>("modOtisao");
    if (!od) {
      od = Date.now();
      await this.ctx.storage.put("modOtisao", od);
    }
    return od + PREDAJA_MODERATORA;
  }

  /** Predaja uloge moderatora ako je rok prošao (vidi rokPredaje). */
  private async predajModeratora(s: Stanje, sad: number) {
    if (s.faza !== "cekaonica" || s.nasumicna || s.izazov || s.senka) return;
    const od = await this.ctx.storage.get<number>("modOtisao");
    if (!od || sad < od + PREDAJA_MODERATORA) return;
    if (this.povezan(s.moderatorId)) return;
    const novi = s.igraci.find((i) => i.id !== s.moderatorId && this.povezan(i.id));
    if (!novi) return;
    s.moderatorId = novi.id;
    await this.ctx.storage.delete("modOtisao");
  }

  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    if (url.pathname === "/init" && req.method === "POST") {
      const { kod, moderatorId, izazov, opcije, nasumicna, senka, ponovi, sam, spremni } = (await req.json()) as {
        sam?: boolean;
        spremni?: string[];
        kod: string;
        moderatorId: string;
        nasumicna?: boolean;
        ponovi?: number[];
        senka?: Senka;
        izazov?: string;
        opcije?: Record<string, unknown> | null;
      };
      if (await this.ucitaj()) return new Response("postoji", { status: 409 });
      const s = novoStanje(kod, moderatorId, Date.now());
      if (spremni?.length) s.spremni = spremni.slice(0, MAX_IGRACA);
      if (nasumicna) {
        s.nasumicna = true;
        s.opcije = { ...BRZA_OPCIJE };
      }
      if (senka) {
        // Igra protiv senke: ista pitanja i isto vreme po pitanju kao u snimljenoj partiji.
        s.nasumicna = true;
        s.senka = senka;
        s.opcije = { ...BRZA_OPCIJE, vreme: senka.vreme, brojPitanja: senka.pitanja.length };
        s.igraci.push({
          id: SENKA_ID,
          senka: true,
          ime: senka.nadimak,
          nadimak: senka.nadimak,
          avatar: senka.avatar,
          spreman: true,
          uIgri: false,
          poeni: 0,
          tacnih: 0,
        });
      }
      if (izazov) {
        s.izazov = izazov;
        s.opcije = { ...IZAZOV_OPCIJE };
      }
      if (ponovi?.length) {
        s.ponovi = ponovi.filter((id) => banka.poId.has(id)).slice(0, 15);
        s.opcije = { ...PODRAZUMEVANE_OPCIJE, brojPitanja: s.ponovi.length, dzokeri: false };
      }
      const sveOblasti = banka.nazivi();
      await this.ctx.storage.put("oblasti", sveOblasti);
      // Opcije prethodne sobe ("Igraj ponovo"); moderator ih menja u čekaonici.
      if (opcije && !izazov && !nasumicna && !senka && !ponovi?.length) s.opcije = ispravneOpcije({ ...PODRAZUMEVANE_OPCIJE, ...opcije } as never, sveOblasti);
      if (sam && !nasumicna && !senka) {
        // "Igraj sam": pitanja se biraju već sada (dok se aplikacija povezuje), a partija kreće čim se poveže.
        s.sam = true;
        if (!izazov && !s.ponovi?.length) {
          this.pripremljena = this.izaberiPitanja([moderatorId], s.opcije.oblasti, s.opcije.brojPitanja, s.opcije.tezina ?? "sve");
          this.pripremljena.catch(() => (this.pripremljena = null));
        }
      }
      await this.sacuvaj(s);
      return new Response("ok");
    }
    // Kratak pregled za "Moje sobe" u aplikaciji.
    if (url.pathname === "/pregled") {
      const s = await this.ucitaj();
      if (!s) return new Response("nema sobe", { status: 404 });
      const pregled = pregledSobe(s, url.searchParams.get("id") ?? "", ZIVOT_SOBE, url.searchParams.get("s"));
      // Da li je onaj ko je poslao poziv još u sobi i povezan (za međusobni poziv).
      const od = url.searchParams.get("od");
      if (!od) return Response.json(pregled);
      const odUSobi = s.igraci.some((i) => i.id === od);
      return Response.json({ ...pregled, odUSobi, odTu: odUSobi && this.povezan(od) });
    }
    // Prijatelji pozvani iz Kviza (Worker zna da li je poziv stigao, čeka kraj partije ili je push).
    if (url.pathname === "/pozvani" && req.method === "POST") {
      const s = await this.ucitaj();
      if (!s) return new Response("nema sobe", { status: 404 });
      const { lista } = (await req.json()) as { lista: Pozvan[] };
      dodajPozvane(s, lista);
      await this.sacuvaj(s);
      this.posaljiSvima(s);
      return Response.json({ ok: true });
    }
    // Promena poziva (stigao posle partije, "Ne sada"); odgovor kaže da li soba još čeka igrače.
    if (url.pathname === "/poziv-stanje" && req.method === "POST") {
      const s = await this.ucitaj();
      if (!s) return Response.json({ vazi: false });
      const { id, stanje } = (await req.json()) as { id: string; stanje: Pozvan["stanje"] };
      const vazi = s.faza === "cekaonica" && !s.igraci.some((i) => i.id === id);
      const p = s.pozvani?.find((x) => x.id === id);
      const novo = p ? novoStanjePoziva(p.stanje, stanje) : null;
      if (vazi && p && novo) {
        p.stanje = novo;
        p.vreme = Date.now();
        await this.sacuvaj(s);
        this.posaljiSvima(s);
      }
      return Response.json({ vazi });
    }
    if (url.pathname === "/ws") {
      if (req.headers.get("Upgrade") !== "websocket") return new Response("ocekujem websocket", { status: 426 });
      const s = await this.ucitaj();
      if (!s) return odbijVezu(4004, "Soba ne postoji ili je istekla.");
      const id = req.headers.get("X-Igrac-Id")!;
      const ime = decodeURIComponent(req.headers.get("X-Igrac-Ime") ?? "Igrač");
      const avatar = decodeURIComponent(req.headers.get("X-Igrac-Avatar") ?? "🦊");
      const izabran = decodeURIComponent(req.headers.get("X-Igrac-Nadimak") ?? "");
      let igrac = s.igraci.find((i) => i.id === id);
      if (!igrac) {
        if ((s.izazov || s.senka) && id !== s.moderatorId) return odbijVezu(4003, "Ova partija se igra sam.");
        if (s.igraci.length >= (s.nasumicna ? NAJVISE_NASUMICNA : MAX_IGRACA)) {
          return odbijVezu(4003, "Soba je puna.");
        }
        // Koga je moderator blokirao, ne ulazi u njegove sobe.
        if (s.moderatorId && id !== s.moderatorId) {
          const blok = await this.env.DB.prepare("SELECT 1 AS da FROM raskidi WHERE ko = ? AND sa = ? AND blok = 1")
            .bind(s.moderatorId, id)
            .first();
          if (blok) return odbijVezu(4003, "Ne možeš u ovu sobu.");
        }
        // Revanš: ko je u prošloj sobi rekao "Igram", stiže spreman.
        const spreman = !!s.spremni?.includes(id) && s.faza === "cekaonica";
        const mojAvatar = razlicitAvatar(avatar, s.igraci.map((i) => i.avatar));
        igrac = { id, s: noviSlot(s.igraci), ime, avatar: mojAvatar, spreman, uIgri: false, poeni: 0, tacnih: 0 };
        // Nadimak se pamti i van brze igre (senka iz solo partije se prikazuje pod nadimkom).
        igrac.nadimak = nadimak(id, s.nasumicna ? s.igraci.map((i) => i.nadimak ?? "") : [], izabran);
        s.igraci.push(igrac);
        s.pozvani = s.pozvani?.filter((p) => p.id !== id);
        await this.javiModeratoru(s, igrac);
      } else {
        igrac.ime = ime;
        const ja = igrac;
        igrac.avatar = razlicitAvatar(avatar, s.igraci.filter((i) => i !== ja).map((i) => i.avatar));
        // Sobe od pre kratkih linkova.
        igrac.s ??= noviSlot(s.igraci);
      }
      const verzija = verzijaAplikacije(req.headers.get("X-Verzija"));
      if (verzija) {
        igrac.platforma = verzija.platforma;
        igrac.build = verzija.build;
      }
      if (!s.moderatorId) s.moderatorId = id;
      if (s.opcije.timovi) rasporediUTimove(s.igraci);
      this.zakaziStart(s);
      const par = new WebSocketPair();
      // Stari priključak istog igrača (npr. drugi tab) se zatvara.
      for (const ws of this.ctx.getWebSockets(id)) ws.close(4000, "novi priključak");
      this.ctx.acceptWebSocket(par[1], [id]);
      par[1].serializeAttachment({ igracId: id } satisfies Prikljucak);
      // Igra sam: vratio se posle prekida veze, sat nastavlja.
      nastavi(s, Date.now());
      // "Igraj sam": kreće odmah, bez čekaonice i bez posebne poruke "pokreni" iz aplikacije.
      if (s.sam && id === s.moderatorId && s.faza === "cekaonica" && !s.pitanja.length) {
        s.igraci.find((i) => i.id === id)!.spreman = true;
        if (!(await this.pokreni(s))) s.faza = "cekaonica";
      }
      await this.sacuvaj(s);
      this.posaljiSvima(s);
      return new Response(null, { status: 101, webSocket: par[0] });
    }
    return new Response("nije pronađeno", { status: 404 });
  }

  /**
   * Push moderatoru kad neko novi uđe, a on nije u sobi (aplikacija u pozadini ili na drugom ekranu;
   * otvorena aplikacija tada pokaže dijalog "X je u sobi, otvori?"). Ko je u sobi, vidi to u čekaonici.
   */
  private async javiModeratoru(s: Stanje, novi: Igrac) {
    const mod = s.moderatorId;
    if (!mod || mod === novi.id || s.izazov || s.nasumicna || s.faza !== "cekaonica") return;
    if (this.povezan(mod)) return;
    const sad = Date.now();
    const poslednji = (await this.ctx.storage.get<number>("pushModeratoru")) ?? 0;
    if (sad - poslednji < PUSH_RAZMAK) return;
    await this.ctx.storage.put("pushModeratoru", sad);
    const ostali = s.igraci.filter((i) => i.id !== mod && i.id !== novi.id).length;
    this.ctx.waitUntil(
      pushIgracima(this.env, [mod], "pozivi", {
        naslov: `${emojiAvatara(novi.avatar)} ${novi.ime} je u tvojoj sobi`,
        tekst: ostali ? `Soba ${s.kod}: čeka te još ${ostali + 1} igrača. Dodirni da uđeš.` : `Soba ${s.kod} te čeka. Dodirni da uđeš.`,
        podaci: { tip: "soba", kod: s.kod, ime: novi.ime },
        tag: `soba-${s.kod}`,
      }),
    );
  }

  async webSocketMessage(ws: WebSocket, poruka: string | ArrayBuffer) {
    const s = await this.ucitaj();
    if (!s || typeof poruka !== "string") return;
    const { igracId } = ws.deserializeAttachment() as Prikljucak;
    const igrac = s.igraci.find((i) => i.id === igracId);
    if (!igrac) return;
    let m: Record<string, unknown>;
    try {
      m = JSON.parse(poruka);
    } catch {
      return;
    }
    const jeModerator = igracId === s.moderatorId;
    // Igra sam: svaka poruka osim "pauza" znači da je igrač opet tu.
    if (m.t !== "pauza" && nastavi(s, Date.now()) && m.t === "nastavi") {
      await this.sacuvaj(s);
      this.posaljiSvima(s);
      return;
    }
    switch (m.t) {
      case "pauza":
        // Aplikacija ide u pozadinu (poziv, druga aplikacija): samo kad igra sam.
        if (!pauziraj(s, Date.now())) return;
        break;
      case "nastavi":
        return;
      case "spreman":
        if (s.faza !== "cekaonica" && s.faza !== "kraj") return;
        igrac.spreman = Boolean(m.da);
        break;
      case "opcije": {
        if (!jeModerator || s.faza !== "cekaonica" || s.izazov) return;
        const sve = (await this.ctx.storage.get<string[]>("oblasti")) ?? [];
        s.opcije = ispravneOpcije(m as never, sve);
        if (s.opcije.timovi) rasporediUTimove(s.igraci);
        break;
      }
      case "tim":
        // Igrač sam bira tim u čekaonici.
        if (!s.opcije.timovi || (s.faza !== "cekaonica" && s.faza !== "kraj")) return;
        igrac.tim = m.tim === 1 ? 1 : 0;
        break;
      case "izmesaj":
        if (!jeModerator || !s.opcije.timovi || (s.faza !== "cekaonica" && s.faza !== "kraj")) return;
        izmesajTimove(s.igraci);
        break;
      case "prozovi":
        if (!jeModerator || s.faza !== "cekaonica") return;
        s.prozivkaDo = Date.now() + PROZIVKA;
        // TODO: push obaveštenje (FCM) igračima koji nisu povezani.
        break;
      case "pokreni":
        if (!jeModerator || (s.faza !== "cekaonica" && s.faza !== "kraj")) return;
        // Brza igra kreće sama (odbrojavanje), bez moderatora.
        if (s.nasumicna && !s.senka) return;
        // Dnevni izazov se igra jednom.
        if (s.izazov && s.pitanja.length) return;
        if (s.opcije.timovi && !s.izazov) {
          rasporediUTimove(s.igraci);
          const igraju = s.igraci.filter((i) => i.spreman || i.id === s.moderatorId);
          if (!igraju.some((i) => i.tim === 0) || !igraju.some((i) => i.tim === 1)) {
            ws.send(JSON.stringify({ t: "greska", poruka: "Za timsku igru treba bar po jedan spreman igrač u oba tima." }));
            return;
          }
        }
        if (!(await this.pokreni(s))) {
          ws.send(JSON.stringify({ t: "greska", poruka: "Nema dovoljno pitanja za izabrane oblasti." }));
          return;
        }
        break;
      case "odgovor": {
        if (s.faza !== "pitanje" || !igrac.uIgri || igracId in s.odgovori) return;
        if (m.pitanje !== s.trenutno) return;
        const izbor = Number(m.izbor);
        if (!Number.isInteger(izbor) || izbor < NE_ZNAM || izbor > 3) return;
        const sad = Date.now();
        if (sad > s.krajPitanja) return;
        s.odgovori[igracId] = { izbor, vreme: sad - s.pocetakPitanja };
        if (svePrimljeno(s)) this.otkrij(s);
        break;
      }
      case "dzoker": {
        if (s.faza !== "pitanje" || !igrac.uIgri || !s.opcije.dzokeri || igracId in s.odgovori) return;
        if (m.pitanje !== s.trenutno) return;
        igrac.dzokeri ??= {};
        if (m.vrsta === "pola" && !igrac.dzokeri.pola) {
          igrac.dzokeri.pola = true;
          // Koji odgovori nestaju zna samo taj igrač.
          ws.send(JSON.stringify({ t: "pola", pitanje: s.trenutno, sakrij: polaPola(s.pitanja[s.trenutno].tacan) }));
        } else if (m.vrsta === "dupli" && !igrac.dzokeri.dupli) {
          igrac.dzokeri.dupli = true;
          s.dupli = { ...s.dupli, [igracId]: true };
        } else return;
        break;
      }
      case "reakcija": {
        const e = String(m.e);
        if (!REAKCIJE.includes(e)) return;
        const sad = Date.now();
        if (sad - (this.reakcije.get(igracId) ?? 0) < 800) return;
        this.reakcije.set(igracId, sad);
        const poruka = JSON.stringify({ t: "reakcija", id: igracId, e });
        for (const w of this.ctx.getWebSockets()) {
          try {
            w.send(poruka);
          } catch {
            // zatvoren priključak
          }
        }
        return;
      }
      case "ponovo": {
        // Ista ekipa, nova soba (novih 24 sata), iste opcije; svi iz ove sobe prelaze tamo.
        // U brzoj igri revanš može da pokrene bilo ko (nema moderatora).
        if ((!jeModerator && !s.nasumicna) || s.faza !== "kraj" || s.izazov || s.senka) return;
        // Ko pokrene revanš, i sam je za (nova aplikacija: "Kreni sa N igrača").
        if (imaGlasanje(s)) s.glasovi = { ...s.glasovi, [igracId]: true };
        if (!s.sledeca && !(await this.napraviRevans(s))) {
          ws.send(JSON.stringify({ t: "greska", poruka: "Nova soba nije napravljena. Pokušaj ponovo." }));
          return;
        }
        break;
      }
      case "glas": {
        // Kraj partije: "Igram revanš" / "Ne ovaj put"; svi vide uživo.
        if (!imaGlasanje(s)) return;
        const da = m.da === true;
        s.glasovi = { ...s.glasovi, [igracId]: da };
        // Moderator neće revanš: ulogu (dugme za pokretanje) odmah dobija prvi koji je za.
        if (!da && jeModerator && !s.nasumicna) {
          const { za } = stanjeGlasanja(s, (id) => this.povezan(id));
          if (za.length) s.moderatorId = za[0];
        }
        this.proveriRevans(s);
        break;
      }
      case "revans":
        if (!jeModerator || s.faza !== "kraj" || s.izazov) return;
        s.faza = "cekaonica";
        delete s.glasovi;
        s.revansU = 0;
        for (const i of s.igraci) {
          i.spreman = false;
          i.uIgri = false;
        }
        break;
      case "dalje": {
        // "Dalje": igrač koji igra sam (sam, dnevni izazov, protiv senke) preskače pauzu posle otkrivanja.
        if (!smeDalje(s, igrac, m.pitanje)) return;
        await this.sledece(s);
        break;
      }
      case "izadji":
        s.igraci = s.igraci.filter((i) => i.id !== igracId);
        ws.close(1000, "izašao");
        if (jeModerator && s.igraci.length) {
          const za = s.faza === "kraj" ? stanjeGlasanja(s, (id) => this.povezan(id, ws)).za : [];
          s.moderatorId = za[0] ?? s.igraci.find((i) => !i.senka)?.id ?? "";
        }
        this.zakaziStart(s);
        this.proveriRevans(s, ws);
        // Izašao je jedini koji još nije odgovorio: ostali ne čekaju kraj vremena.
        if (s.faza === "pitanje" && s.igraci.some((i) => i.uIgri) && svePrimljeno(s)) this.otkrij(s);
        break;
      default:
        return;
    }
    await this.sacuvaj(s);
    this.posaljiSvima(s);
  }

  async webSocketClose(ws: WebSocket) {
    const s = await this.ucitaj();
    if (!s) return;
    // Igra sam i veza je pala (a nije zamenjena novom): sat staje dok se ne vrati.
    const drugih = this.ctx.getWebSockets().filter((w) => w !== ws && w.readyState === WebSocket.OPEN).length;
    if (!drugih && pauziraj(s, Date.now())) {
      await this.sacuvaj(s);
      return;
    }
    // Kraj partije: ko ode, ne čeka se za revanš (možda su sad svi preostali za).
    if (s.faza === "kraj" && imaGlasanje(s)) {
      let promena = this.proveriRevans(s, ws);
      // Moderator je otišao sa kraja partije: dugme za revanš odmah dobija prvi koji je za.
      const { igracId } = (ws.deserializeAttachment() as Prikljucak | null) ?? { igracId: "" };
      const za = stanjeGlasanja(s, (id) => this.povezan(id, ws)).za;
      if (igracId === s.moderatorId && !s.nasumicna && za.length && !this.povezan(igracId, ws)) {
        s.moderatorId = za[0];
        promena = true;
      }
      if (promena) await this.ctx.storage.put("s", s);
    }
    // Moderator je možda otišao: proveri predaju uloge za 2 minuta. Ostali odmah vide da ga nema.
    await this.zakaziAlarm(s, ws);
    this.posaljiSvima(s, ws);
  }

  /**
   * Brza igra: odbrojavanje kreće čim su bar dvojica u čekaonici (i staje ako ostane jedan).
   * Igra protiv senke: kreće odmah posle kratkog odbrojavanja.
   */
  private zakaziStart(s: Stanje) {
    if (!s.nasumicna || s.faza !== "cekaonica") return;
    const ljudi = s.igraci.filter((i) => !i.senka).length;
    if (s.senka) {
      if (ljudi && !s.startU) s.startU = Date.now() + ODBROJAVANJE_SENKE;
      return;
    }
    if (ljudi >= 2 && !s.startU) s.startU = Date.now() + ODBROJAVANJE_BRZE;
    if (ljudi < 2) s.startU = 0;
  }

  async alarm() {
    const s = await this.ucitaj();
    if (!s) return;
    const sad = Date.now();
    // Soba stara 24h se briše u svakoj fazi (i pauzirana partija koju niko nije nastavio).
    if (sad >= s.napravljena + ZIVOT_SOBE) {
      for (const ws of this.ctx.getWebSockets()) ws.close(4001, "soba je istekla");
      await this.ctx.storage.deleteAll();
      this.stanje = null;
      return;
    }
    if (s.prozivkaDo && sad >= s.prozivkaDo) s.prozivkaDo = 0;
    await this.predajModeratora(s, sad);
    if (s.startU && sad >= s.startU && s.faza === "cekaonica") {
      s.startU = 0;
      // Svi u brzoj sobi igraju (i senka).
      for (const i of s.igraci) i.spreman = true;
      if (!(await this.pokreni(s))) s.faza = "cekaonica";
    }
    if (s.revansU && sad >= s.revansU && s.faza === "kraj") {
      s.revansU = 0;
      if (!s.sledeca && stanjeGlasanja(s, (id) => this.povezan(id)).sviZa) await this.napraviRevans(s);
    }
    this.odgovoriZaSenku(s, sad);
    if (s.pauzaOd) {
      // Pauzirano (igra sam): sat stoji.
    } else if (s.faza === "pitanje" && sad >= s.krajPitanja) this.otkrij(s);
    else if (s.faza === "otkriveno" && sad >= s.krajPitanja + pauzaMs(s)) await this.sledece(s);
    await this.sacuvaj(s);
    this.posaljiSvima(s);
  }

  private async pokreni(s: Stanje): Promise<boolean> {
    const igraju = s.igraci.filter((i) => i.spreman || i.id === s.moderatorId);
    if (!igraju.length) return false;
    const { brojPitanja, oblasti } = s.opcije;
    const zadata = s.senka?.pitanja ?? s.ponovi;
    const pitanja = zadata
      ? zadata.map((id) => banka.poId.get(id)).filter((z) => !!z).map((z) => uRed(z!))
      : s.izazov
      ? await this.pitanjaIzazova(s.izazov, brojPitanja)
      : await (this.uzmiPripremljena() ??
          this.izaberiPitanja(igraju.map((i) => i.id), oblasti, brojPitanja, s.opcije.tezina ?? "sve"));
    if (pitanja.length < Math.min(s.ponovi ? 1 : 5, brojPitanja)) return false;
    delete s.sledeca;
    delete s.glasovi;
    s.revansU = 0;
    for (const i of s.igraci) {
      i.uIgri = igraju.includes(i);
      i.poeni = 0;
      i.tacnih = 0;
      i.dzokeri = {};
      i.poOblasti = {};
      i.zaredom = 0;
      i.najviseZaredom = 0;
      i.najbrzih = 0;
      delete i.noveZnacke;
    }
    // U izazovu su i redosled odgovora isti za sve.
    const rnd = s.izazov ? seme(`odgovori-${s.izazov}`) : Math.random;
    s.pitanja = pitanja.map((r) => napraviPitanje(r, rnd));
    s.istorija = {};
    s.vremena = {};
    s.trenutno = -1;
    s.pocetakIgre = Date.now();
    s.prozivkaDo = 0;
    s.startU = 0;
    await this.sledece(s);
    return true;
  }

  /** Ista pitanja za sve tog dana: redosled po otisku id-a i dana (bez baze). */
  /**
   * Pitanja dnevnog izazova: ista za sve tog dana. Prvi put u danu se biraju bez sumnjivih
   * pitanja i upisuju u izazov_pitanja, pa nova prijava tokom dana ne menja izazov.
   */
  private async pitanjaIzazova(dan: string, broj: number) {
    const k = Math.floor(seme(`pitanja-${dan}`)() * 1_000_000) + 1;
    const db = this.env.DB;
    const upisano = await db.prepare("SELECT pitanja FROM izazov_pitanja WHERE dan = ?").bind(dan).first<{ pitanja: string }>();
    if (upisano) {
      return (JSON.parse(upisano.pitanja) as number[]).map((id) => banka.poId.get(id)).filter((z) => !!z).map((z) => uRed(z!));
    }
    // Dan kad je ovo uvedeno: ko je već igrao, igrao je stari izbor; ostaje isti za sve.
    const vecIgran = await db.prepare("SELECT 1 AS da FROM izazov WHERE dan = ? AND kraj > 0 LIMIT 1").bind(dan).first();
    const pitanja = banka.izazov(k, broj, vecIgran ? new Set() : await sumnjivaPitanja(this.env));
    await db
      .prepare("INSERT OR IGNORE INTO izazov_pitanja (dan, pitanja) VALUES (?, ?)")
      .bind(dan, JSON.stringify(pitanja.map((p) => p.id)))
      .run();
    const r = await db.prepare("SELECT pitanja FROM izazov_pitanja WHERE dan = ?").bind(dan).first<{ pitanja: string }>();
    const ids = r ? (JSON.parse(r.pitanja) as number[]) : pitanja.map((p) => p.id);
    return ids.map((id) => banka.poId.get(id)).filter((z) => !!z).map((z) => uRed(z!));
  }

  private uzmiPripremljena() {
    const p = this.pripremljena;
    this.pripremljena = null;
    return p;
  }

  private async izaberiPitanja(igraci: string[], oblasti: string[], broj: number, tezina: Tezina) {
    // Iz baze samo ono što zavisi od igrača: šta su već videli (i uspeh po pitanju za težinu).
    const vidjeno = new Set<number>();
    for (let i = 0; i < igraci.length; i += 50) {
      const deo = igraci.slice(i, i + 50);
      const r = await this.env.DB.prepare(
        `SELECT pitanje_id FROM odigrano WHERE igrac_id IN (${deo.map(() => "?").join(",")})`,
      )
        .bind(...deo)
        .all<{ pitanje_id: number }>();
      for (const red of r.results) vidjeno.add(red.pitanje_id);
    }
    const uspeh = tezina === "sve" ? new Map() : await uspehPitanja(this.env);
    return banka.izaberi(oblasti, broj, tezina, vidjeno, uspeh, Math.random, await sumnjivaPitanja(this.env));
  }

  private async sledece(s: Stanje) {
    s.trenutno++;
    s.odgovori = {};
    s.poslednjiPoeni = {};
    s.dupli = {};
    if (s.trenutno >= s.pitanja.length) {
      await this.zavrsi(s);
      return;
    }
    s.faza = "pitanje";
    s.pocetakPitanja = Date.now();
    s.krajPitanja = s.pocetakPitanja + s.opcije.vreme * 1000;
  }

  private otkrij(s: Stanje) {
    const p = s.pitanja[s.trenutno];
    // Bonus za brzinu samo kad bar dva živa igrača igraju u isto vreme: ne u dnevnom izazovu,
    // ne u igri sam (uvek bi bio "najbrži") i ne protiv senke ili u duelu (snimak se ne takmiči brzinom).
    const zivih = s.igraci.filter((i) => i.uIgri && !i.senka).length;
    const osnovno = bodujPitanje(p.tacan, s.odgovori, !s.izazov && !s.senka && zivih >= 2);
    const delta = primeniDupli(osnovno, s.dupli);
    zapamtiOdgovore(s);
    azurirajNizove(s.igraci, p.tacan, s.odgovori, osnovno);
    for (const i of s.igraci) {
      if (!i.uIgri) continue;
      const d = delta[i.id] ?? 0;
      i.poeni += d;
      const tacno = s.odgovori[i.id]?.izbor === p.tacan;
      if (tacno) i.tacnih++;
      i.poOblasti ??= {};
      const [t, u] = i.poOblasti[p.oblast] ?? [0, 0];
      i.poOblasti[p.oblast] = [t + (tacno ? 1 : 0), u + 1];
    }
    s.poslednjiPoeni = delta;
    s.faza = "otkriveno";
    s.krajPitanja = Date.now();
  }

  private async zavrsi(s: Stanje) {
    s.faza = "kraj";
    const kraj = Date.now();
    const igraId = crypto.randomUUID();
    // Senka nije pravi igrač: ne upisuje se u rezultate, statistiku ni značke.
    const igraju = s.igraci.filter((i) => i.uIgri && !i.senka);
    const upiti = [
      // Istorija partija: vrsta, pitanja (sa redosledom odgovora) i izbori idu u iste redove, bez novih upisa.
      this.env.DB.prepare(
        "INSERT INTO igre (id, soba, pocetak, kraj, broj_pitanja, vrsta, pitanja, podaci) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      ).bind(
        igraId,
        s.kod,
        s.pocetakIgre,
        kraj,
        s.pitanja.length,
        vrstaPartije(s, igraju.length),
        JSON.stringify(pitanjaZaIstoriju(s)),
        JSON.stringify(podaciZaIstoriju(s, igraju)),
      ),
      ...igraju.map((i) =>
        this.env.DB.prepare(
          "INSERT INTO rezultati (igra_id, igrac_id, poeni, tacnih, kraj, platforma, build, odgovori) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
        ).bind(igraId, i.id, i.poeni, i.tacnih, kraj, i.platforma ?? null, i.build ?? null, odgovoriZaIstoriju(s, i.id)),
      ),
      ...igraju.flatMap((i) =>
        Object.entries(i.poOblasti ?? {}).map(([oblast, [t, u]]) =>
          this.env.DB.prepare(
            `INSERT INTO statistika (igrac_id, oblast, tacnih, ukupno) VALUES (?, ?, ?, ?)
             ON CONFLICT (igrac_id, oblast) DO UPDATE SET tacnih = tacnih + excluded.tacnih, ukupno = ukupno + excluded.ukupno`,
          ).bind(i.id, oblast, t, u),
        ),
      ),
      ...(s.izazov
        ? igraju.map((i) =>
            this.env.DB.prepare("UPDATE izazov SET poeni = ?, tacnih = ?, kraj = ? WHERE dan = ? AND igrac_id = ?").bind(
              i.poeni,
              i.tacnih,
              kraj,
              s.izazov,
              i.id,
            ),
          )
        : []),
      ...igraju.flatMap((i) =>
        s.pitanja.map((p) =>
          this.env.DB.prepare("INSERT OR IGNORE INTO odigrano (igrac_id, pitanje_id) VALUES (?, ?)").bind(i.id, p.id),
        ),
      ),
    ];
    // Uspeh svih igrača po pitanju, za težinu (jedan upis po pitanju).
    for (const [k, p] of s.pitanja.entries()) {
      const tacnih = igraju.filter((i) => s.istorija?.[i.id]?.[k] === p.tacan).length;
      upiti.push(
        this.env.DB.prepare(
          `INSERT INTO pitanja_stat (pitanje_id, tacnih, ukupno) VALUES (?, ?, ?)
           ON CONFLICT (pitanje_id) DO UPDATE SET tacnih = tacnih + excluded.tacnih, ukupno = ukupno + excluded.ukupno`,
        ).bind(p.id, tacnih, igraju.length),
      );
    }
    // Brza igra sa nepoznatima: partija se ne računa za krug prijatelja.
    if (s.nasumicna) upiti.push(this.env.DB.prepare("INSERT OR IGNORE INTO nasumicne_igre (igra_id) VALUES (?)").bind(igraId));
    // Snimak za igru protiv senke: brza igra i igra sam (ne partije sa društvom, ne izazov, ne senka).
    const snimaj = !s.izazov && !s.senka && (s.nasumicna || igraju.length === 1) && s.pitanja.length <= 15;
    const prviSnimak = upiti.length;
    if (snimaj) {
      for (const i of igraju) {
        const odgovori = s.pitanja.map((p, k) => {
          const red = this.redOdgovora(p.id) ?? [];
          const izbor = s.istorija?.[i.id]?.[k] ?? null;
          return [originalniOdgovor(p, izbor, red), s.vremena?.[i.id]?.[k] ?? 0];
        });
        upiti.push(
          this.env.DB.prepare(
            "INSERT INTO senke (igrac_id, nadimak, avatar, pitanja, odgovori, vreme, poeni, kraj) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
          ).bind(
            i.id,
            i.nadimak ?? nadimak(i.id),
            i.avatar,
            JSON.stringify(s.pitanja.map((p) => p.id)),
            JSON.stringify(odgovori),
            s.opcije.vreme,
            i.poeni,
            kraj,
          ),
        );
      }
    }
    const rezultati = await this.env.DB.batch(upiti);
    if (snimaj) {
      s.snimci = Object.fromEntries(
        igraju.map((i, k) => [i.id, Number(rezultati[prviSnimak + k]?.meta.last_row_id ?? 0)]).filter(([, id]) => id),
      );
    }
    // Duel: rezultat se pamti (poredak izazova), a onaj ko je poslao izazov saznaje ishod.
    const duel = s.senka?.duel;
    const ja = igraju[0];
    if (duel && ja && s.senka) {
      try {
        await this.env.DB.prepare(
          `INSERT INTO dueli (snimak, igrac_id, poslat, poeni, odigran) VALUES (?1, ?2, ?3, ?4, ?3)
           ON CONFLICT (snimak, igrac_id) DO UPDATE SET poeni = excluded.poeni, odigran = excluded.odigran
           WHERE dueli.odigran IS NULL`,
        )
          .bind(s.senka.id, ja.id, kraj, ja.poeni)
          .run();
      } catch {
        // Poredak duela nije presudan za kraj partije.
      }
      try {
        const snimak = s.igraci.find((i) => i.senka);
        await pushIgracima(this.env, [duel.igracId], "pozivi", porukaDuela(ja, snimak?.poeni ?? duel.poeni, s.senka.id));
      } catch {
        // Push nije presudan.
      }
    }
    try {
      await this.dodeliZnacke(s, igraju, kraj);
    } catch {
      // Značke nisu bitne za kraj partije.
    }
    for (const i of s.igraci) i.spreman = false;
  }

  /** Značke: iz same partije, broja partija i niza dnevnog izazova. Upisuju se samo nove. */
  private async dodeliZnacke(s: Stanje, igraju: Igrac[], kraj: number) {
    const brojevi = await this.env.DB.batch(
      igraju.map((i) => this.env.DB.prepare("SELECT COUNT(*) AS n FROM rezultati WHERE igrac_id = ?").bind(i.id)),
    );
    const kandidati = new Map<string, string[]>();
    for (const [k, i] of igraju.entries()) {
      const z = znackeIzPartije(s, i);
      const n = (brojevi[k].results[0] as { n: number } | undefined)?.n ?? 0;
      if (n >= 10) z.push("partija10");
      if (n >= 100) z.push("partija100");
      kandidati.set(i.id, z);
    }
    if (s.izazov) {
      for (const i of igraju) {
        const dani = await this.env.DB.prepare("SELECT dan FROM izazov WHERE igrac_id = ? ORDER BY dan DESC LIMIT 40")
          .bind(i.id)
          .all<{ dan: string }>();
        const { niz } = nizDana(
          dani.results.map((d) => d.dan),
          s.izazov,
        );
        if (niz >= 7) kandidati.get(i.id)!.push("izazov7");
        if (niz >= 30) kandidati.get(i.id)!.push("izazov30");
      }
    }
    const parovi = [...kandidati].flatMap(([id, z]) => z.map((znacka) => [id, znacka] as const));
    if (!parovi.length) return;
    // Već osvojene se ne upisuju ponovo (štedi D1 upise).
    const imaju = await this.env.DB.prepare(
      `SELECT igrac_id, znacka FROM znacke WHERE igrac_id IN (${igraju.map(() => "?").join(",")})`,
    )
      .bind(...igraju.map((i) => i.id))
      .all<{ igrac_id: string; znacka: string }>();
    const vec = new Set(imaju.results.map((r) => `${r.igrac_id} ${r.znacka}`));
    const nove = parovi.filter(([id, z]) => !vec.has(`${id} ${z}`));
    if (!nove.length) return;
    await this.env.DB.batch(
      nove.map(([id, z]) =>
        this.env.DB.prepare("INSERT OR IGNORE INTO znacke (igrac_id, znacka, vreme) VALUES (?, ?, ?)").bind(id, z, kraj),
      ),
    );
    for (const [id, z] of nove) {
      const i = igraju.find((x) => x.id === id)!;
      (i.noveZnacke ??= []).push(z);
    }
  }

  /** Nova soba sa istim moderatorom i opcijama ("Igraj ponovo"). */
  /**
   * Svi preostali su za revanš: kreće odbrojavanje (ODBROJAVANJE_REVANSA); neko se predomislio: staje.
   * Vraća true ako se nešto promenilo.
   */
  private proveriRevans(s: Stanje, bez?: WebSocket): boolean {
    if (!imaGlasanje(s) || s.sledeca || !s.glasovi) return false;
    const { sviZa } = stanjeGlasanja(s, (id) => this.povezan(id, bez));
    if (sviZa && !s.revansU) s.revansU = Date.now() + ODBROJAVANJE_REVANSA;
    else if (!sviZa && s.revansU) s.revansU = 0;
    else return false;
    return true;
  }

  /** Nova soba za revanš: ko je rekao "Igram" stiže spreman, moderator je neko ko je za. */
  private async napraviRevans(s: Stanje): Promise<boolean> {
    const { za } = stanjeGlasanja(s, (id) => this.povezan(id));
    const kod = await this.novaSoba(s, moderatorRevansa(s, za), za);
    if (!kod) return false;
    s.sledeca = kod;
    s.revansU = 0;
    return true;
  }

  private async novaSoba(s: Stanje, moderatorId = s.moderatorId, spremni: string[] = []): Promise<string | null> {
    for (let pokusaj = 0; pokusaj < 5; pokusaj++) {
      const kod = noviKod();
      const r = await this.env.SOBA.get(this.env.SOBA.idFromName(kod)).fetch("https://soba/init", {
        method: "POST",
        body: JSON.stringify({ kod, moderatorId, opcije: s.opcije, nasumicna: s.nasumicna, spremni }),
      });
      if (r.ok) return kod;
    }
    return null;
  }

  /** Šta klijent vidi: tačan odgovor tek posle otkrivanja, tuđi izbori nikad pre kraja pitanja. */
  private prikaz(s: Stanje, bez?: WebSocket) {
    const povezani = new Set(
      this.ctx
        .getWebSockets()
        .filter((ws) => ws !== bez && ws.readyState === WebSocket.OPEN)
        .map((ws) => (ws.deserializeAttachment() as Prikljucak | null)?.igracId),
    );
    const p = s.pitanja[s.trenutno];
    const otkriveno = s.faza === "otkriveno";
    return {
      t: "stanje",
      kod: s.kod,
      faza: s.faza,
      moderatorId: s.moderatorId,
      opcije: s.opcije,
      izazov: s.izazov ?? null,
      nasumicna: !!s.nasumicna,
      sledeca: s.faza === "kraj" ? (s.sledeca ?? null) : null,
      // Glasanje o revanšu (stare aplikacije ovo ne čitaju).
      glasovi: s.faza === "kraj" ? (s.glasovi ?? {}) : {},
      revansU: s.faza === "kraj" ? (s.revansU ?? 0) : 0,
      timovi: s.opcije.timovi && !s.izazov ? rezultatTimova(s.igraci) : null,
      pregled: s.faza === "kraj" ? pregledPartije(s) : null,
      dupli: Object.keys(s.dupli ?? {}),
      prozivkaDo: s.prozivkaDo,
      startU: s.startU ?? 0,
      pauza: !!s.pauzaOd,
      senka: s.senka ? { ime: s.senka.nadimak, avatar: s.senka.avatar, duel: !!s.senka.duel } : null,
      snimci: s.snimci ?? null,
      ponovi: !!s.ponovi,
      // Pozvani se vide samo dok soba čeka igrače.
      pozvani: s.faza === "cekaonica" ? (s.pozvani ?? []) : [],
      igraci: s.igraci.map((i: Igrac) => ({
        ...i,
        // Nepoznati vide samo avatar i nadimak sa liste, nikad pravo ime.
        // U duelu su prijatelji: prava imena.
        ...(s.nasumicna && !s.senka?.duel ? { ime: i.nadimak ?? nadimak(i.id) } : {}),
        povezan: i.senka ? true : povezani.has(i.id),
        odgovorio: i.id in s.odgovori,
      })),
      pitanje:
        (s.faza === "pitanje" || otkriveno) && p
          ? {
              n: s.trenutno,
              id: p.id,
              ukupno: s.pitanja.length,
              oblast: p.oblast,
              tekst: p.tekst,
              opcije: p.opcije,
              krajU: s.krajPitanja,
              ...(otkriveno
                ? {
                    tacan: p.tacan,
                    // "Ne znam" se ne prikazuje kao izbor (isto kao bez odgovora).
                    odgovori: Object.fromEntries(
                      Object.entries(s.odgovori)
                        .filter(([, v]) => v.izbor !== NE_ZNAM)
                        .map(([k, v]) => [k, v.izbor]),
                    ),
                    poeni: s.poslednjiPoeni,
                    // Stvarna pauza do sledećeg pitanja (duža kad ima opisa) i sam opis.
                    pauza: pauzaS(s),
                    ...(opisPitanja(p.id) ? { opis: opisPitanja(p.id) } : {}),
                  }
                : {}),
            }
          : null,
      sad: Date.now(),
    };
  }

  private posaljiSvima(s: Stanje, bez?: WebSocket) {
    const poruka = JSON.stringify(this.prikaz(s, bez));
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === bez) continue;
      try {
        ws.send(poruka);
      } catch {
        // zatvoren priključak; ignoriše se
      }
    }
  }
}

// Uspeh po pitanju (težina) se menja sporo: pamti se nekoliko minuta po izolatu,
// da svaka partija sa izabranom težinom ne čita celu tabelu pitanja_stat.
let uspehKes: { do: number; uspeh: Uspeh } | null = null;
let sumnjivaKes: { do: number; ids: Set<number> } | null = null;

/**
 * Sumnjiva pitanja: na bar 8 odgovora tačno je manje od 8% (gore od nasumičnog, verovatno je
 * tačan odgovor pogrešan), ili je otvorena prijava od igrača sa bar 3 partije. Keš 10 minuta.
 */
export async function sumnjivaPitanja(env: Env): Promise<Set<number>> {
  if (sumnjivaKes && Date.now() < sumnjivaKes.do) return sumnjivaKes.ids;
  try {
    const [stat, prijave] = await env.DB.batch([
      env.DB.prepare("SELECT pitanje_id AS id FROM pitanja_stat WHERE ukupno >= 8 AND tacnih * 100 < ukupno * 8"),
      env.DB.prepare(
        `SELECT DISTINCT p.pitanje_id AS id FROM prijave p
         WHERE NOT EXISTS (SELECT 1 FROM odluke_prijava o WHERE o.vrsta = 'pitanje' AND o.cilj = CAST(p.pitanje_id AS TEXT) AND o.prijavio = p.igrac_id)
           AND (SELECT COUNT(*) FROM rezultati r WHERE r.igrac_id = p.igrac_id) >= 3`,
      ),
    ]);
    const ids = new Set([...stat.results, ...prijave.results].map((r) => (r as { id: number }).id));
    sumnjivaKes = { do: Date.now() + 10 * 60 * 1000, ids };
    return ids;
  } catch {
    return new Set();
  }
}

async function uspehPitanja(env: Env): Promise<Uspeh> {
  if (uspehKes && Date.now() < uspehKes.do) return uspehKes.uspeh;
  const r = await env.DB.prepare("SELECT pitanje_id, tacnih, ukupno FROM pitanja_stat WHERE ukupno >= 5").all<{
    pitanje_id: number;
    tacnih: number;
    ukupno: number;
  }>();
  const uspeh: Uspeh = new Map(r.results.map((x) => [x.pitanje_id, [x.tacnih, x.ukupno]]));
  uspehKes = { do: Date.now() + 10 * 60 * 1000, uspeh };
  return uspeh;
}

