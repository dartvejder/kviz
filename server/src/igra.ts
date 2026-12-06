// Čista logika igre, bez Cloudflare API-ja, da može da se testira.
import { emojiAvatara } from "./avatari";
import { nadimak } from "./nadimci";
import stranice from "../vikipedija.json";
import kratkiOpisi from "../opisi.json";

/** Stranice na Vikipediji po id-ju pitanja (vikipedija.json, pravi scripts/vikipedija-pregledac.js). */
const vikipedija = stranice as Record<string, string[]>;

/** Kratko objašnjenje uz pitanje (opisi.json, za sada probnih 100 pitanja). */
const opisi = kratkiOpisi as Record<string, string>;

/** Kratak opis pitanja (ili undefined). Prikazuje se i posle otkrivanja odgovora u partiji. */
export const opisPitanja = (id: number | undefined): string | undefined => (id == null ? undefined : opisi[id]);

/** Pauza posle otkrivanja je za toliko duža kad pitanje ima opis (vlasnik: 0, pauza ostaje 5 s). */
export const DODATAK_ZA_OPIS = 0;

export const BODOVI = { tacan: 3, najbrzi: 1, netacan: -1 } as const;

export type Faza = "cekaonica" | "pitanje" | "otkriveno" | "kraj";

export interface Opcije {
  vreme: number; // sekundi po pitanju, 5–30
  pauza: number; // sekundi između pitanja (posle otkrivanja), 1–20
  brojPitanja: number; // 5–50
  oblasti: string[]; // prazno = sve oblasti
  dzokeri: boolean; // 50:50 i Dupli poeni, po jednom u partiji
  tezina: Tezina; // po uspehu svih igrača na pitanju
  timovi: boolean; // dve ekipe; rezultat ekipe = prosek poena njenih igrača
}

export const TEZINE = ["sve", "lako", "srednje", "tesko"] as const;
export type Tezina = (typeof TEZINE)[number];

export const PODRAZUMEVANE_OPCIJE: Opcije = {
  vreme: 20,
  pauza: 5,
  brojPitanja: 10,
  oblasti: [],
  dzokeri: true,
  tezina: "sve",
  timovi: false,
};

export interface Igrac {
  id: string;
  /** Oznaka igrača u sobi (jedno slovo): kratak link pozivnice /i/KOD/S kaže ko je podelio link. */
  s?: string;
  /** Senka: snimljena partija pravog igrača (nema WebSocket, odgovara po snimku). */
  senka?: boolean;
  ime: string;
  /** Brza igra sa nepoznatima: nadimak sa liste, jedinstven u sobi (pravo ime se ne prikazuje). */
  nadimak?: string;
  avatar: string;
  /** Platforma i build aplikacije (upisuje se uz rezultat partije; ne šalje se drugim igračima). */
  platforma?: "android" | "ios";
  build?: number;
  spreman: boolean;
  uIgri: boolean; // igra trenutnu partiju (kasnilci čekaju revanš)
  poeni: number;
  tacnih: number;
  /** Iskorišćeni džokeri u ovoj partiji. */
  dzokeri?: { pola?: boolean; dupli?: boolean };
  /** Po oblasti: [tačnih, pitanja] u ovoj partiji, za statistiku. */
  poOblasti?: Record<string, [number, number]>;
  /** Tačnih zaredom upravo sada, i najviše zaredom u ovoj partiji. */
  zaredom?: number;
  najviseZaredom?: number;
  /** Koliko puta je bio najbrži tačan u ovoj partiji. */
  najbrzih?: number;
  /** Timski mod: 0 = Plavi, 1 = Crveni. */
  tim?: 0 | 1;
  /** Značke osvojene na kraju ove partije (prikaz "Nova značka!"). */
  noveZnacke?: string[];
}

export interface PitanjePregleda {
  id: number;
  oblast: string;
  tekst: string;
  opcije: string[];
  tacan: number;
  /** Izbor svakog igrača (null = bez odgovora). */
  odgovori: Record<string, number | null>;
  /** Proverene stranice na sr.wikipedia (naslov kako stoji na Vikipediji), prva je glavna tema pitanja. */
  vikipedija?: string[];
  /** Kratko objašnjenje ili zanimljivost uz tačan odgovor. */
  opis?: string;
}

export interface Pitanje {
  id: number;
  oblast: string;
  tekst: string;
  opcije: string[]; // izmešane
  tacan: number; // indeks tačne u opcije
}

/** "Ne znam": igrač preskače pitanje (0 poena, bez minusa), partija ne čeka na njega. */
export const NE_ZNAM = -1;

export interface Odgovor {
  /** 0-3, ili NE_ZNAM. */
  izbor: number;
  vreme: number; // ms od početka pitanja
}

/** Prijatelj pozvan u sobu (iz Kviza) i šta je sa pozivom; nestaje kad uđe. */
export type StanjePoziva = "stiglo" | "ceka" | "push" | "ne" | "igra" | "otisao";

/**
 * Novo stanje pozvanog kad se promeni gde je (otvorio Kviz, ušao u partiju, izašao). "Ne sada" se ne
 * menja, a opštija vest ne briše tačniju: partija ne briše "poziv čeka kraj partije", izlazak ne briše
 * "poslato obaveštenje". Vraća null kad nema promene.
 */
export function novoStanjePoziva(staro: StanjePoziva, novo: StanjePoziva): StanjePoziva | null {
  if (staro === novo || staro === "ne") return null;
  if (novo === "igra" && staro === "ceka") return null;
  if (novo === "otisao" && staro === "push") return null;
  return novo;
}

export interface Pozvan {
  id: string;
  ime: string;
  avatar: string;
  /**
   * stiglo: video je poziv (u Kvizu je); ceka: usred partije je, dobiće ga kad završi; push: nije u
   * Kvizu; ne: "Ne sada"; igra: poziv je video, ali je sad u drugoj partiji; otisao: izašao iz Kviza.
   */
  stanje: StanjePoziva;
  vreme: number;
}

export interface Stanje {
  kod: string;
  pozvani?: Pozvan[];
  moderatorId: string;
  napravljena: number;
  faza: Faza;
  opcije: Opcije;
  igraci: Igrac[];
  pitanja: Pitanje[];
  trenutno: number; // indeks pitanja
  pocetakPitanja: number; // epoch ms
  krajPitanja: number; // epoch ms
  odgovori: Record<string, Odgovor>;
  poslednjiPoeni: Record<string, number>; // za prikaz posle otkrivanja
  pocetakIgre: number;
  prozivkaDo: number; // 0 = nema prozivke
  /** Ko je na trenutnom pitanju uključio Dupli poeni. */
  dupli?: Record<string, true>;
  /** Izbor svakog igrača po pitanju u ovoj partiji (null = nije odgovorio), za pregled posle partije. */
  istorija?: Record<string, (number | null)[]>;
  /** Vreme odgovora (ms) po igraču i pitanju, za snimak senke. */
  vremena?: Record<string, number[]>;
  /** "Ponovi šta nisi znao": tačno ova pitanja (id), igra sam. */
  ponovi?: number[];
  /** Id snimka (senke) svakog igrača posle partije, za "Izazovi prijatelja na duel". */
  snimci?: Record<string, number>;
  /** "Igraj ponovo": kod nove sobe u koju prelaze svi iz ove. */
  sledeca?: string;
  /** Dnevni izazov: dan "2026-11-20" (beogradsko vreme); samo tvorac igra. */
  izazov?: string;
  /** Brza igra sa nepoznatima: vidi se samo avatar i nadimak sa liste, partija ne pravi prijateljstvo. */
  nasumicna?: boolean;
  /** Brza igra i igra protiv senke kreću same: vreme početka (epoch ms), 0 = nije zakazano. */
  startU?: number;
  /** Igra protiv senke: snimak partije drugog igrača (ista pitanja, njegovi odgovori i vremena). */
  senka?: Senka;
  /** "Igraj sam" iz nove aplikacije: partija kreće čim se igrač poveže (bez čekaonice i dodatnog zahteva). */
  sam?: boolean;
  /** Igra sam: aplikacija je u pozadini (poziv, druga aplikacija) od ovog trenutka; 0 = ne. */
  pauzaOd?: number;
  /** Kraj partije: ko je za revanš (true) a ko nije (false); ko nije glasao, nema ga ovde. */
  glasovi?: Record<string, boolean>;
  /** Svi preostali su za revanš: nova soba se pravi u ovom trenutku (epoch ms), 0 = ne. */
  revansU?: number;
  /** Revanš: ko je u staroj sobi rekao "Igram" ulazi ovde već spreman. */
  spremni?: string[];
}

/** Snimak jedne partije za igru protiv senke. odgovori[k] = [originalni odgovor 0-3 ili -1, ms]. */
export interface Senka {
  id: number;
  nadimak: string;
  avatar: string;
  pitanja: number[];
  odgovori: [number, number][];
  vreme: number;
  /** Duel: snimak je poslao prijatelj (pravo ime), on dobija push sa ishodom. */
  duel?: { igracId: string; ime: string; poeni: number };
}

export const SENKA_ID = "senka";

/**
 * Igra sam (ne dnevni izazov, ne brza igra, ne senka): samo tada se partija pauzira kad igrač
 * izađe iz aplikacije (poziv telefonom) ili izgubi vezu. Izazov se ne pauzira da bi bio pošten.
 */
export function mozePauza(s: Stanje): boolean {
  return !s.izazov && !s.nasumicna && !s.senka && s.igraci.length === 1 && (s.faza === "pitanje" || s.faza === "otkriveno");
}

/** Zaustavlja sat partije (vraća true ako je nešto promenjeno). */
export function pauziraj(s: Stanje, sad: number): boolean {
  if (s.pauzaOd || !mozePauza(s)) return false;
  s.pauzaOd = sad;
  return true;
}

/** Nastavlja: pitanje dobija onoliko vremena koliko mu je ostalo kad je pauzirano. */
export function nastavi(s: Stanje, sad: number): boolean {
  if (!s.pauzaOd) return false;
  const pomak = Math.max(0, sad - s.pauzaOd);
  s.pocetakPitanja += pomak;
  s.krajPitanja += pomak;
  s.pauzaOd = 0;
  return true;
}

/** Brza igra sa nepoznatima: stalne opcije (bez podešavanja), kreće sama posle odbrojavanja. */
export const BRZA_OPCIJE: Opcije = {
  vreme: 15,
  pauza: 4,
  brojPitanja: 10,
  oblasti: [],
  dzokeri: true,
  tezina: "sve",
  timovi: false,
};
/** Odbrojavanje pre brze igre: čim su bar dvojica u sobi (ko stigne u tom roku, igra). */
export const ODBROJAVANJE_BRZE = 10_000;
/** Igra protiv senke kreće skoro odmah. */
export const ODBROJAVANJE_SENKE = 3_000;

/**
 * Originalni redni broj izabranog odgovora (0 = tačan, 1-3 = netačni redom iz banke), da senka
 * u novoj partiji (drugačije izmešani odgovori) izabere isti tekst. -1 = bez odgovora.
 */
export function originalniOdgovor(p: Pitanje, izbor: number | null | undefined, red: string[]): number {
  if (izbor == null || izbor < 0) return -1;
  return red.indexOf(p.opcije[izbor]);
}

/** Šta senka odgovara na pitanje (indeks u izmešanim opcijama), ili null. */
export function odgovorSenke(p: Pitanje, original: number, red: string[]): number | null {
  if (original < 0 || original > 3) return null;
  const k = p.opcije.indexOf(red[original]);
  return k < 0 ? null : k;
}

export function novoStanje(kod: string, moderatorId: string, sad: number): Stanje {
  return {
    kod,
    moderatorId,
    napravljena: sad,
    faza: "cekaonica",
    opcije: { ...PODRAZUMEVANE_OPCIJE },
    igraci: [],
    pitanja: [],
    trenutno: 0,
    pocetakPitanja: 0,
    krajPitanja: 0,
    odgovori: {},
    poslednjiPoeni: {},
    pocetakIgre: 0,
    prozivkaDo: 0,
  };
}

export function ispravneOpcije(o: Partial<Opcije>, sveOblasti: string[]): Opcije {
  const vreme = Math.round(Number(o.vreme));
  const pauza = Math.round(Number(o.pauza));
  const broj = Math.round(Number(o.brojPitanja));
  const oblasti = Array.isArray(o.oblasti) ? o.oblasti.filter((x) => sveOblasti.includes(x)) : [];
  return {
    vreme: Number.isFinite(vreme) ? Math.min(30, Math.max(5, vreme)) : PODRAZUMEVANE_OPCIJE.vreme,
    pauza: Number.isFinite(pauza) ? Math.min(20, Math.max(1, pauza)) : PODRAZUMEVANE_OPCIJE.pauza,
    brojPitanja: Number.isFinite(broj) ? Math.min(50, Math.max(5, broj)) : PODRAZUMEVANE_OPCIJE.brojPitanja,
    oblasti: [...new Set(oblasti)],
    dzokeri: o.dzokeri !== false,
    tezina: TEZINE.find((t) => t === o.tezina) ?? "sve",
    timovi: o.timovi === true,
  };
}

/** Fisher–Yates; rnd vraća [0,1). */
export function promesaj<T>(niz: T[], rnd: () => number = Math.random): T[] {
  const a = niz.slice();
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

export function napraviPitanje(
  red: { id: number; oblast: string; tekst: string; tacan: string; netacan1: string; netacan2: string; netacan3: string },
  rnd: () => number = Math.random,
): Pitanje {
  const opcije = promesaj([red.tacan, red.netacan1, red.netacan2, red.netacan3], rnd);
  return { id: red.id, oblast: red.oblast, tekst: red.tekst, opcije, tacan: opcije.indexOf(red.tacan) };
}

/**
 * Bodovanje jednog pitanja: tačan +3, najbrži tačan još +1, netačan −1,
 * bez odgovora 0. Vraća promenu poena po igraču.
 */
export function bodujPitanje(
  tacan: number,
  odgovori: Record<string, Odgovor>,
  bonus = true,
): Record<string, number> {
  const delta: Record<string, number> = {};
  let najbrzi: string | null = null;
  let najbrzeVreme = Infinity;
  for (const [id, o] of Object.entries(odgovori)) {
    if (o.izbor === NE_ZNAM) {
      delta[id] = 0;
    } else if (o.izbor === tacan) {
      delta[id] = BODOVI.tacan;
      if (o.vreme < najbrzeVreme) {
        najbrzeVreme = o.vreme;
        najbrzi = id;
      }
    } else {
      delta[id] = BODOVI.netacan;
    }
  }
  if (najbrzi && bonus) delta[najbrzi] += BODOVI.najbrzi;
  return delta;
}

export function svePrimljeno(s: Stanje): boolean {
  return s.igraci.filter((i) => i.uIgri).every((i) => i.id in s.odgovori);
}

const SLOVA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
export function noviKod(rnd: () => number = Math.random): string {
  let k = "";
  for (let i = 0; i < 6; i++) k += SLOVA[Math.floor(rnd() * SLOVA.length)];
  return k;
}
export const KOD_REGEX = /^[A-HJ-NP-Z2-9]{6}$/;
export const SLOT_REGEX = /^[A-HJ-NP-Z2-9]$/;

/** Prvo slobodno slovo za novog igrača u sobi (za kratak link pozivnice). */
export function noviSlot(igraci: Pick<Igrac, "s">[]): string {
  const zauzeto = new Set(igraci.map((i) => i.s));
  return [...SLOVA].find((c) => !zauzeto.has(c)) ?? SLOVA[0];
}

/** Upisuje pozvane (isti igrač: novi poziv zamenjuje stari); ko je već u sobi se ne dodaje. */
export function dodajPozvane(s: Stanje, novi: Pozvan[]) {
  const ids = new Set(novi.map((p) => p.id));
  const tu = new Set(s.igraci.map((i) => i.id));
  s.pozvani = [...(s.pozvani ?? []).filter((p) => !ids.has(p.id)), ...novi.filter((p) => !tu.has(p.id))].slice(-30);
}

/** Dupli poeni: promena poena (i plus i minus) se duplira za one koji su ga uključili. */
export function primeniDupli(delta: Record<string, number>, dupli: Record<string, true> = {}): Record<string, number> {
  return Object.fromEntries(Object.entries(delta).map(([id, d]) => [id, id in dupli ? d * 2 : d]));
}

/** 50:50: dva nasumična netačna odgovora koja se sklanjaju. */
export function polaPola(tacan: number, rnd: () => number = Math.random): number[] {
  return promesaj([0, 1, 2, 3].filter((i) => i !== tacan), rnd).slice(0, 2).sort();
}

/** Ponovljiv generator brojeva [0,1) iz semena (mulberry32). */
export function seme(tekst: string): () => number {
  let h = 1779033703 ^ tekst.length;
  for (let i = 0; i < tekst.length; i++) {
    h = Math.imul(h ^ tekst.charCodeAt(i), 3432918353);
    h = (h << 13) | (h >>> 19);
  }
  let a = h >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Dnevni izazov: 10 pitanja, 15 s, pauza 3 s, bez džokera, isto za sve. */
export const IZAZOV_OPCIJE: Opcije = {
  vreme: 15,
  pauza: 3,
  brojPitanja: 10,
  oblasti: [],
  dzokeri: false,
  tezina: "sve",
  timovi: false,
};

export const REAKCIJE = ["👏", "😂", "😮", "🔥", "😅", "👍"];

/** Pregled sobe za spisak "Moje sobe": faza, broj igrača, moderator i da li sam u sobi. */
export function pregledSobe(s: Stanje, igracId: string, zivotSobe: number, slot?: string | null) {
  const moderator = s.igraci.find((i) => i.id === s.moderatorId);
  const ljudi = s.igraci.filter((i) => !i.senka);
  return {
    /** Ko je podelio kratak link (/i/KOD/S); samo u običnim sobama. */
    odSlota: (slot && !s.nasumicna && s.igraci.find((i) => i.s === slot)?.id) || null,
    /** Za stranicu pozivnice: ko čeka u sobi (u brzoj igri bez imena). */
    ceka: s.nasumicna ? [] : ljudi.slice(0, 8).map((i) => ({ ime: i.ime, avatar: i.avatar, s: i.s ?? null })),
    moderatorAvatar: moderator && !s.nasumicna ? moderator.avatar : null,
    kod: s.kod,
    faza: s.faza === "cekaonica" ? "cekaonica" : s.faza === "kraj" ? "kraj" : "igra",
    igraca: s.igraci.length,
    moderator: moderator ? (s.nasumicna ? (moderator.nadimak ?? nadimak(moderator.id)) : moderator.ime) : null,
    moderatorId: s.moderatorId || null,
    nasumicna: !!s.nasumicna,
    ja: s.igraci.some((i) => i.id === igracId),
    istice: s.napravljena + zivotSobe,
  };
}

/** Pregled posle partije: sva pitanja, tačan odgovor i izbor svakog igrača. */
export function pregledPartije(s: Stanje): PitanjePregleda[] {
  const igraju = s.igraci.filter((i) => i.uIgri);
  return s.pitanja.map((p, k) => ({
    id: p.id,
    oblast: p.oblast,
    tekst: p.tekst,
    opcije: p.opcije,
    tacan: p.tacan,
    odgovori: Object.fromEntries(igraju.map((i) => [i.id, s.istorija?.[i.id]?.[k] ?? null])),
    ...(vikipedija[p.id] ? { vikipedija: vikipedija[p.id] } : {}),
    ...(opisi[p.id] ? { opis: opisi[p.id] } : {}),
  }));
}

/** Upisuje izbore za trenutno pitanje u istoriju partije. */
export function zapamtiOdgovore(s: Stanje) {
  s.istorija ??= {};
  for (const i of s.igraci) {
    if (!i.uIgri) continue;
    const niz = (s.istorija[i.id] ??= []);
    // "Ne znam" se pamti kao bez odgovora (pregled, senka, "Ponovi šta nisi znao").
    const izbor = s.odgovori[i.id]?.izbor;
    niz[s.trenutno] = izbor === undefined || izbor === NE_ZNAM ? null : izbor;
    s.vremena ??= {};
    (s.vremena[i.id] ??= [])[s.trenutno] = s.odgovori[i.id]?.vreme ?? 0;
  }
}

export const RAZLOZI_PRIJAVE = ["netacan", "nejasno", "zastarelo", "drugo"] as const;

/** Posle otkrivanja: niz tačnih zaredom i broj najbržih, za značke i poruke u sobi. */
export function azurirajNizove(igraci: Igrac[], tacan: number, odgovori: Record<string, Odgovor>, delta: Record<string, number>) {
  for (const i of igraci) {
    if (!i.uIgri) continue;
    const tacno = odgovori[i.id]?.izbor === tacan;
    i.zaredom = tacno ? (i.zaredom ?? 0) + 1 : 0;
    i.najviseZaredom = Math.max(i.najviseZaredom ?? 0, i.zaredom);
    if (tacno && delta[i.id] === BODOVI.tacan + BODOVI.najbrzi) i.najbrzih = (i.najbrzih ?? 0) + 1;
  }
}

export interface Znacka {
  id: string;
  ikona: string;
  naziv: string;
  opis: string;
}

export const ZNACKE: Znacka[] = [
  { id: "pobeda", ikona: "🏆", naziv: "Prva pobeda", opis: "Pobedi u partiji sa bar dva igrača." },
  { id: "savrseno", ikona: "💯", naziv: "Savršena partija", opis: "Odgovori tačno na sva pitanja (bar 10)." },
  { id: "zaredom10", ikona: "🔥", naziv: "Deset zaredom", opis: "10 tačnih odgovora zaredom u jednoj partiji." },
  { id: "munja", ikona: "⚡", naziv: "Munja", opis: "Budi najbrži sa tačnim odgovorom 5 puta u jednoj partiji." },
  { id: "drustvo", ikona: "🎉", naziv: "Veliko društvo", opis: "Odigraj partiju sa bar 10 igrača." },
  { id: "tim", ikona: "🤝", naziv: "Timski igrač", opis: "Pobedi u timskoj partiji." },
  { id: "partija10", ikona: "🎯", naziv: "Deset partija", opis: "Odigraj 10 partija." },
  { id: "partija100", ikona: "🏅", naziv: "Sto partija", opis: "Odigraj 100 partija." },
  { id: "izazov7", ikona: "📅", naziv: "Nedelja izazova", opis: "Igraj dnevni izazov 7 dana zaredom." },
  { id: "izazov30", ikona: "🗓️", naziv: "Mesec izazova", opis: "Igraj dnevni izazov 30 dana zaredom." },
];

/** Značke koje se vide iz same partije (bez baze): pobeda, savršeno, zaredom, munja, društvo. */
export function znackeIzPartije(s: Stanje, i: Igrac): string[] {
  const igraju = s.igraci.filter((x) => x.uIgri);
  const z: string[] = [];
  const najvise = Math.max(...igraju.map((x) => x.poeni));
  if (igraju.length >= 2 && i.poeni > 0 && i.poeni === najvise && !s.opcije.timovi) z.push("pobeda");
  if (s.pitanja.length >= 10 && i.tacnih === s.pitanja.length) z.push("savrseno");
  if (s.opcije.timovi && i.tim === pobednickiTim(s.igraci)) z.push("tim");
  if ((i.najviseZaredom ?? 0) >= 10) z.push("zaredom10");
  if (igraju.length >= 2 && (i.najbrzih ?? 0) >= 5) z.push("munja");
  if (igraju.length >= 10) z.push("drustvo");
  return z;
}

export const TIMOVI = ["Plavi", "Crveni"] as const;

/** Igrači bez tima idu u manji tim (kod jednakih u Plave). */
export function rasporediUTimove(igraci: Igrac[]) {
  for (const i of igraci) {
    if (i.tim === 0 || i.tim === 1) continue;
    const plavih = igraci.filter((x) => x.tim === 0).length;
    const crvenih = igraci.filter((x) => x.tim === 1).length;
    i.tim = crvenih < plavih ? 1 : 0;
  }
}

/** Izmešaj timove: nasumično, a brojevi se razlikuju najviše za jedan. */
export function izmesajTimove(igraci: Igrac[], rnd: () => number = Math.random) {
  promesaj(igraci, rnd).forEach((i, k) => (i.tim = (k % 2) as 0 | 1));
}

/** Rezultat timova: prosek poena igrača tima (na jednu decimalu), ukupno i broj igrača. */
export function rezultatTimova(igraci: Igrac[]) {
  return TIMOVI.map((naziv, tim) => {
    const clanovi = igraci.filter((i) => i.uIgri && i.tim === tim);
    const ukupno = clanovi.reduce((a, i) => a + i.poeni, 0);
    return {
      tim,
      naziv,
      igraca: clanovi.length,
      ukupno,
      prosek: clanovi.length ? Math.round((ukupno / clanovi.length) * 10) / 10 : 0,
    };
  });
}

/** Pobednički tim (0 ili 1), ili null kad je nerešeno ili tim nema igrača. */
export function pobednickiTim(igraci: Igrac[]): 0 | 1 | null {
  const [a, b] = rezultatTimova(igraci);
  if (!a.igraca || !b.igraca || a.prosek === b.prosek) return null;
  return a.prosek > b.prosek ? 0 : 1;
}

/** Poeni snimka po pravilima duela (tačan +3, netačan −1, bez bonusa za brzinu): stari snimci iz
 *  igre sam imaju bonus na svakom tačnom odgovoru, pa se poredak duela računa iz samih odgovora. */
export function poeniBezBonusa(odgovori: string): number {
  return (JSON.parse(odgovori) as [number, number][]).reduce((z, [o]) => z + (o === 0 ? 3 : o > 0 ? -1 : 0), 0);
}

/** Push izazivaču kad prijatelj odigra njegov duel (bez roda i padeža imena: "Pobeda u duelu"). */
export function porukaDuela(ja: { ime: string; avatar: string; poeni: number; id: string }, moji: number, snimak: number) {
  const naslov = ja.poeni > moji ? "Poraz u duelu" : ja.poeni < moji ? "Pobeda u duelu! 🏆" : "Nerešen duel";
  const dodatak = ja.poeni > moji ? " Vreme je za revanš?" : ja.poeni === moji ? " Hoćemo još jednu?" : "";
  return {
    naslov,
    tekst: `${emojiAvatara(ja.avatar)} ${ja.ime} ${ja.poeni} : ${moji} ti.${dodatak}`,
    podaci: { tip: "dueli", snimak: String(snimak) },
    tag: `dueli-${snimak}-${ja.id}`,
  };
}

/**
 * "Dalje": igrač koji igra sam (igraj sam, dnevni izazov, protiv senke) sme da preskoči pauzu
 * posle otkrivanja odgovora. Kad igraju bar dva živa igrača, pauza ostaje za sve.
 */
export function smeDalje(s: Stanje, igrac: Igrac, pitanje: unknown): boolean {
  if (s.faza !== "otkriveno" || !igrac.uIgri || igrac.senka || pitanje !== s.trenutno) return false;
  return s.igraci.filter((i) => i.uIgri && !i.senka).length === 1;
}

/** Svi preostali su za revanš: nova soba posle ovoliko (vide "Svi su za!" i mogu još da odustanu). */
export const ODBROJAVANJE_REVANSA = 3_000;

/** Glasanje o revanšu ima smisla u sobi sa društvom i u brzoj igri (ne sam, izazov, senka). */
export function imaGlasanje(s: Stanje): boolean {
  return s.faza === "kraj" && !s.izazov && !s.senka && !s.sam && s.igraci.filter((i) => !i.senka).length > 1;
}

/**
 * Glasanje o revanšu: za = povezani koji su rekli "Igram" (redom u sobi); sviZa = bar dvojica su
 * za, a svi ostali povezani su takođe za (ko je izašao ili mu je pukla veza, ne čeka se).
 */
export function stanjeGlasanja(s: Stanje, povezan: (id: string) => boolean): { za: string[]; sviZa: boolean } {
  const glasovi = s.glasovi ?? {};
  const tu = s.igraci.filter((i) => !i.senka && povezan(i.id));
  const za = tu.filter((i) => glasovi[i.id] === true).map((i) => i.id);
  return { za, sviZa: za.length >= 2 && za.length === tu.length };
}

/** Moderator nove sobe: stari, ako je za revanš, inače prvi koji je za. */
export function moderatorRevansa(s: Stanje, za: string[]): string {
  return za.length && !za.includes(s.moderatorId) ? za[0] : s.moderatorId;
}
