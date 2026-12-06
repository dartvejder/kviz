// Prisustvo u aplikaciji (vidi red.ts): čiste funkcije, da se mogu testirati bez Cloudflare-a.
import { emojiAvatara } from "./avatari";

/**
 * Gde je igrač: na početnom ekranu, usred partije ili na nekom drugom ekranu (čekaonica, top lista...).
 * Stare aplikacije ne šalju stanje, a vezu drže samo na početnom ekranu.
 */
export type Stanje = "pocetna" | "igra" | "drugo";
export const STANJA: readonly Stanje[] = ["pocetna", "igra", "drugo"];
export const stanjeIz = (x: unknown): Stanje => (STANJA.includes(x as Stanje) ? (x as Stanje) : "pocetna");

/** Poziv u sobu koji čeka da igrač završi partiju (čuva se uz njegovu vezu, bez upisa u bazu). */
export interface PozivNaCekanju {
  kod: string;
  ime: string;
  avatar: string;
  vreme: number;
}
/** Najviše poziva na čekanju po vezi (prilog veze je ograničen na 2 KB). */
export const NAJVISE_NA_CEKANJU = 5;

/** Ko je na vezi prisustva (čuva se uz WebSocket, preživi uspavljivanje objekta). */
export interface Prisutan {
  id: string;
  ime: string;
  avatar: string;
  nadimak: string;
  dostupan: boolean;
  stanje?: Stanje;
  cekaju?: PozivNaCekanju[];
  /** Stara aplikacija (ne šalje stanje i ne zna za poziv preko ove veze): njoj ide push. */
  stari?: true;
}

/** Šta se desilo sa pozivom: stigao odmah, čeka kraj partije, ili je poslato obaveštenje na telefon. */
export type Ishod = "stiglo" | "ceka" | "push";

/** Ishod poziva po vezama pozvanog: bez veze push, svi uređaji u partiji čekaju, inače odmah. */
export function ishodPoziva(sve: Pick<Prisutan, "stanje" | "stari">[]): Ishod {
  const veze = sve.filter((v) => !v.stari);
  if (!veze.length) return "push";
  return veze.every((v) => v.stanje === "igra") ? "ceka" : "stiglo";
}

/** Dodaje poziv na čekanje (isti kod zamenjuje stari, najnoviji na kraju). */
export function naCekanje(lista: PozivNaCekanju[] | undefined, p: PozivNaCekanju): PozivNaCekanju[] {
  return [...(lista ?? []).filter((x) => x.kod !== p.kod), p].slice(-NAJVISE_NA_CEKANJU);
}

/** Može da dobije "X traži partiju": samo na početnom ekranu i ako je dostupan. */
export const slobodanZaBrzu = (p: Prisutan) => p.dostupan && (p.stanje ?? "pocetna") === "pocetna";

/** Ko upravo traži partiju (vidi se drugima kao avatar i nadimak). */
export interface Trazi {
  id: string;
  /** Nasumičan ključ zahteva: aplikacija ne dobija id nepoznatog igrača. */
  k: string;
  avatar: string;
  nadimak: string;
  do: number;
}

/** Jedinstveni igrači (isti igrač može biti na dva uređaja); poslednja veza određuje podatke. */
export function jedinstveni(svi: Prisutan[]): Prisutan[] {
  const m = new Map<string, Prisutan>();
  for (const p of svi) {
    const pre = m.get(p.id);
    m.set(
      p.id,
      pre
        ? {
            ...p,
            dostupan: pre.dostupan || p.dostupan,
            // Partija na bilo kom uređaju znači "u partiji"; početni ekran na bilo kom znači slobodan.
            stanje: [pre.stanje, p.stanje].includes("igra")
              ? "igra"
              : [pre.stanje ?? "pocetna", p.stanje ?? "pocetna"].includes("pocetna")
                ? "pocetna"
                : "drugo",
          }
        : p,
    );
  }
  return [...m.values()];
}

/**
 * Šta igrač vidi u "Sada u Kvizu": prijatelji (iz kruga) sa imenom i id-jem (za poziv), ostali samo
 * avatar i nadimak, i to samo ako su na početnom ekranu i dostupni za brzu igru. Blokirani (u oba smera) se izostavljaju,
 * a koliko je ostalih (nedostupnih) samo se broji.
 */
export function podeliPrisutne(drugi: Prisutan[], krug: Set<string>, blok: Set<string>) {
  const prijatelji: { id: string; ime: string; avatar: string; stanje: Stanje }[] = [];
  const ostali: { avatar: string; nadimak: string }[] = [];
  let skriveni = 0;
  for (const p of drugi) {
    if (blok.has(p.id)) continue;
    if (krug.has(p.id)) prijatelji.push({ id: p.id, ime: p.ime, avatar: p.avatar, stanje: p.stanje ?? "pocetna" });
    else if (slobodanZaBrzu(p)) ostali.push({ avatar: p.avatar, nadimak: p.nadimak });
    else skriveni++;
  }
  const abc = (a: string, b: string) => a.localeCompare(b, "sr");
  prijatelji.sort((a, b) => abc(a.ime, b.ime));
  ostali.sort((a, b) => abc(a.nadimak, b.nadimak));
  return { prijatelji, ostali, skriveni };
}

/** Poruka "traži partiju" za aplikaciju: koliko još ms važi, umesto sata servera. */
export function porukaTrazi(t: Trazi, sad: number) {
  return { t: "trazi", k: t.k, avatar: t.avatar, nadimak: t.nadimak, za: Math.max(0, t.do - sad) };
}

/** Koliko se najmanje čeka između dva obaveštenja "X je ušao u Kviz" za istog prijatelja. */
export const RAZMAK_ULASKA = 3 * 60 * 60 * 1000;

/**
 * Kome treba javiti da je [id] upravo ušao u Kviz: onima sa liste [prate] (podešavanje JAVI_ULAZAK)
 * kojima je u krugu prijatelja, osim njemu samom, i ako im za njega nije javljeno u poslednja 3 sata.
 */
export function komeJavitiUlazak(
  id: string,
  prate: string[],
  uKrugu: (ko: string) => boolean,
  poslednje: (ko: string) => number | undefined,
  sad: number,
): string[] {
  return prate.filter((ko) => ko !== id && uKrugu(ko) && sad - (poslednje(ko) ?? 0) >= RAZMAK_ULASKA);
}

/** Push "prijatelj je ušao u Kviz"; dodir otvara ekran Prijatelji (odakle se zove u igru). */
export const pushUlaska = (p: Pick<Prisutan, "id" | "ime" | "avatar">) => ({
  naslov: `${emojiAvatara(p.avatar)} ${p.ime} je u Kvizu`,
  tekst: "Sad je u aplikaciji. Dodirni i pozovi na partiju.",
  podaci: { tip: "prijatelj" },
  tag: `usao-${p.id}`,
});

/** Lista naloga iz podešavanja (id-jevi razdvojeni zarezom). */
export const listaIdova = (x: string | undefined) => (x ?? "").split(",").map((s) => s.trim()).filter(Boolean);

/** Koliko dugo se pamti ko je koga upravo pozvao (za pozive poslate u isto vreme). */
export const ROK_MEDJUSOBNOG = 2 * 60 * 1000;

/**
 * Nedavni pozivi (ko -> kome -> soba), samo u memoriji objekta Red. Kad dvoje pozovu jedno drugo
 * u isto vreme, Red ih obrađuje jedan za drugim, pa drugi poziv vidi prvi: važi raniji poziv, a
 * drugi igrač prelazi u tu sobu (umesto dve sobe sa po jednim igračem).
 */
export class NedavniPozivi {
  private mapa = new Map<string, { kod: string; vreme: number }>();

  /** Soba u koju me je [kome] već pozvao (ako je poziv nedavni i nije u istu sobu), ili null. */
  obrnut(od: string, kome: string, kod: string, sad: number): string | null {
    const r = this.mapa.get(`${kome}>${od}`);
    if (!r || sad - r.vreme > ROK_MEDJUSOBNOG || r.kod === kod) return null;
    return r.kod;
  }

  zapamti(od: string, kome: string, kod: string, sad: number) {
    this.mapa.set(`${od}>${kome}`, { kod, vreme: sad });
    if (this.mapa.size > 500) {
      for (const [k, v] of this.mapa) if (sad - v.vreme > ROK_MEDJUSOBNOG) this.mapa.delete(k);
    }
  }
}
