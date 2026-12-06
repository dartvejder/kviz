/**
 * Ime igrača: jedno ime koje vide svi (zajednički standard `standard-imena.md` svih Dartbyte aplikacija).
 * Filter psovki je zajednički fajl `filter_imena.json` (isti kao u aplikaciji i u drugim igrama; test proverava
 * da je kopija u aplikaciji ista). Telefon proverava odmah, a server odlučuje.
 */
import filter from "./filter_imena.json";

/** Verzija pravila ponašanja koju igrač prihvata kad prvi put upiše javno ime. */
export const VERZIJA_PRAVILA = 1;
export const NAJMANJE = 3;
export const NAJVISE = 20;
/** Dobrovoljna promena imena najviše jednom u 24 sata. */
export const PAUZA_PROMENE = 24 * 60 * 60 * 1000;

const F = filter as {
  leet: Record<string, string>;
  cirilica: Record<string, string>;
  posebna: Record<string, string>;
  akcenti: Record<string, string>;
  bilo_gde: string[];
  cele_reci: string[];
  izuzeci?: string[];
};

/** Lažno predstavljanje: nijedna reč imena (ni ime spojeno) ne sme da počinje ovim. */
const REZERVISANO_POCETAK = ["admin", "moderator", "dartbyte"];
/** Imena koja ne smeju da budu cela (ceo tekst, ne pojedina reč) (sistemska imena i ime aplikacije). */
const REZERVISANO_CELO = ["kviz", "podrska", "support", "igrac", "player", "sistem", "system", "claude"];

/** Skine kontrolne i nevidljive znakove, spoji razmake, NFC. */
export function ocisti(sirovo: string): string {
  return sirovo
    .normalize("NFC")
    .replace(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/gu, "")
    .replace(/\s+/gu, " ")
    .trim();
}

/** Mala slova, samo a-z (ćirilica, kvačice i „l33t“ vraćeni u slova); sve ostalo postaje razmak. */
export function normalizuj(tekst: string): string {
  let izlaz = "";
  for (const ch of tekst.toLowerCase()) {
    izlaz += F.cirilica[ch] ?? F.leet[ch] ?? F.posebna[ch] ?? F.akcenti[ch] ?? ch;
  }
  return izlaz.replace(/[^a-z]/g, " ");
}

/** „fuuuck“ -> „fuck“: isto slovo zaredom se broji jednom. */
export function stisni(rec: string): string {
  return rec.replace(/(.)\1+/g, "$1");
}

/** Da li ime prolazi filter psovki (isti algoritam kao u Hop Abroad-u i u aplikaciji). */
export function bezPsovki(ime: string): boolean {
  const reci = normalizuj(ime).split(" ").filter(Boolean);
  const spojeno = reci.join("");
  if ((F.izuzeci ?? []).includes(spojeno)) return true;
  const stisnuto = stisni(spojeno);
  for (const rec of F.bilo_gde) {
    if (spojeno.includes(rec) || (stisni(rec) === rec && stisnuto.includes(rec))) return false;
  }
  for (const r of [...reci, spojeno]) {
    if (F.cele_reci.includes(r) || F.cele_reci.includes(stisni(r))) return false;
  }
  return true;
}

function rezervisano(ime: string): boolean {
  const reci = normalizuj(ime).split(" ").filter(Boolean);
  const spojeno = reci.join("");
  for (const r of [...reci, spojeno]) {
    for (const x of [r, stisni(r)]) if (REZERVISANO_POCETAK.some((p) => x.startsWith(p))) return true;
  }
  return REZERVISANO_CELO.includes(spojeno) || REZERVISANO_CELO.includes(stisni(spojeno));
}

export type Provera = { ime: string } | { greska: string };

/**
 * Puna provera javnog imena (nova aplikacija). Vraća očišćeno ime ili poruku za igrača.
 * Redosled poruka je isti kao u aplikaciji (`lib/ime.dart`).
 */
export function proveriIme(sirovo: unknown): Provera {
  if (typeof sirovo !== "string") return { greska: "Upiši ime." };
  const ime = ocisti(sirovo);
  const duzina = [...ime].length;
  if (!duzina) return { greska: "Upiši ime." };
  if (duzina < NAJMANJE) return { greska: `Ime mora da ima bar ${NAJMANJE} znaka.` };
  if (duzina > NAJVISE) return { greska: `Ime može da ima najviše ${NAJVISE} znakova.` };
  if (/@|https?:|www\.|\.(com|net|org|rs|me|io|app|ba|hr|info|xyz)\b/iu.test(ime)) {
    return { greska: "Ime ne sme da sadrži adrese ni linkove." };
  }
  if (!/^[\p{Script=Latin}\p{Script=Cyrillic}0-9 ._-]+$/u.test(ime) || !/^[\p{L}0-9 ._-]+$/u.test(ime)) {
    return { greska: "Dozvoljena su slova, brojevi, razmak, crtica, tačka i donja crta." };
  }
  if (!/\p{L}/u.test(ime)) return { greska: "Ime mora da ima bar jedno slovo." };
  if (/\p{Script=Latin}/u.test(ime) && /\p{Script=Cyrillic}/u.test(ime)) {
    return { greska: "Piši ili latinicom ili ćirilicom, ne mešano." };
  }
  if (/[0-9]{5,}/.test(ime)) return { greska: "Ime ne sme da ima više od 4 cifre zaredom." };
  if (rezervisano(ime)) return { greska: "To ime je rezervisano. Izaberi drugo." };
  if (!bezPsovki(ime)) return { greska: "To ime nije dozvoljeno. Izaberi drugo." };
  return { ime };
}

/**
 * Blaža provera za stare verzije aplikacije (njihovo ime ne vide nepoznati): samo čišćenje, dužina do 20
 * i filter psovki, da stari ekran za ime ne prestane da radi.
 */
export function proveriStaroIme(sirovo: unknown): Provera {
  if (typeof sirovo !== "string") return { greska: "Upiši ime." };
  const ime = ocisti(sirovo).slice(0, 20).trim();
  if (!ime) return { greska: "Upiši ime." };
  if (!bezPsovki(ime) || rezervisano(ime)) return { greska: "To ime nije dozvoljeno. Izaberi drugo." };
  return { ime };
}

/**
 * Ime u jednoj partiji: isto ime se ne zabranjuje, samo na ekranu drugi dobija „ 2“, treći „ 3“...
 */
export function imeUPartiji(ime: string, zauzeti: Iterable<string>): string {
  const z = new Set(zauzeti);
  if (!z.has(ime)) return ime;
  for (let k = 2; ; k++) if (!z.has(`${ime} ${k}`)) return `${ime} ${k}`;
}
