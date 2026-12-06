// Crtani avatari (decembar 2026). Isti spisak je u aplikaciji (app/lib/avatari.dart); test proverava da su isti.
//
// Avatar se čuva kao jedan tekst: "id.boja" (npr. "lisica.3"), gde je boja redni broj pozadine iz BOJE_AVATARA
// u aplikaciji (0-7). Stari avatari su emoji (npr. "🦊") i i dalje važe: aplikacija ih crta kao odgovarajući
// crtani lik. Za tekst (push, poruke) se koristi emojiAvatara().

export interface Lik {
  id: string;
  emoji: string;
  /** Značka koja otključava lika; bez nje je slobodan za sve. */
  znacka?: string;
}

export const LIKOVI: Lik[] = [
  { id: "lisica", emoji: "🦊" },
  { id: "sova", emoji: "🦉" },
  { id: "lav", emoji: "🦁" },
  { id: "panda", emoji: "🐼" },
  { id: "zaba", emoji: "🐸" },
  { id: "zmaj", emoji: "🐲" },
  { id: "tigar", emoji: "🐯" },
  { id: "majmun", emoji: "🐵" },
  { id: "koala", emoji: "🐨" },
  { id: "hobotnica", emoji: "🐙" },
  { id: "jednorog", emoji: "🦄" },
  { id: "pingvin", emoji: "🐧" },
  { id: "kornjaca", emoji: "🐢" },
  { id: "dinosaurus", emoji: "🦖" },
  { id: "pcela", emoji: "🐝" },
  { id: "delfin", emoji: "🐬" },
  { id: "rak", emoji: "🦀" },
  { id: "vuk", emoji: "🐺" },
  { id: "krava", emoji: "🐮" },
  { id: "prase", emoji: "🐷" },
  { id: "leptir", emoji: "🦋" },
  { id: "bubamara", emoji: "🐞" },
  { id: "medved", emoji: "🐻" },
  { id: "zec", emoji: "🐰" },
  { id: "zirafa", emoji: "🦒" },
  { id: "macka", emoji: "🐱" },
  { id: "pas", emoji: "🐶" },
  { id: "jez", emoji: "🦔" },
  { id: "rakun", emoji: "🦝" },
  { id: "slon", emoji: "🐘" },
  { id: "papagaj", emoji: "🦜" },
  { id: "kit", emoji: "🐳" },
  { id: "ajkula", emoji: "🦈" },
  { id: "lama", emoji: "🦙" },
  { id: "flamingo", emoji: "🦩" },
  { id: "vanzemaljac", emoji: "👽" },
  { id: "robot", emoji: "🤖" },
  { id: "duh", emoji: "👻" },
  // Osvajaju se značkama (spisak značaka: src/igra.ts, ZNACKE).
  { id: "orao", emoji: "🦅", znacka: "pobeda" },
  { id: "feniks", emoji: "🔥", znacka: "savrseno" },
  { id: "vatreni_zmaj", emoji: "🐉", znacka: "zaredom10" },
  { id: "gepard", emoji: "🐆", znacka: "munja" },
  { id: "tukan", emoji: "🐦", znacka: "drustvo" },
  { id: "dabar", emoji: "🦫", znacka: "tim" },
  { id: "kameleon", emoji: "🦎", znacka: "partija10" },
  { id: "beli_tigar", emoji: "🐅", znacka: "partija100" },
  { id: "jelen", emoji: "🦌", znacka: "izazov7" },
  { id: "zlatni_jednorog", emoji: "🌟", znacka: "izazov30" },
];

export const BROJ_BOJA = 8;

const PO_ID = new Map(LIKOVI.map((l) => [l.id, l]));

/** Stari emoji avatari (pre crtanih). Stare verzije aplikacije još šalju njih. */
export const STARI_AVATARI = [
  "🦊", "🐼", "🐯", "🦁", "🐸", "🐵", "🐨", "🐙", "🦄", "🐲", "🦉", "🐧", "🐢",
  "🦖", "🐝", "🐬", "🦀", "🐺", "🐮", "🐷", "🦋", "🐞", "🐻", "🐰", "🦒",
];

/** Rastavlja "lisica.3" na lika i boju; null ako nije crtani avatar. */
export function rastavi(avatar: string): { lik: Lik; boja: number } | null {
  const m = /^([a-z_]+)\.(\d)$/.exec(avatar);
  if (!m) return null;
  const lik = PO_ID.get(m[1]);
  const boja = Number(m[2]);
  if (!lik || boja >= BROJ_BOJA) return null;
  return { lik, boja };
}

/** Emoji za tekst (push, poruke): crtani lik ima svoj emoji, stari avatar je već emoji. */
export function emojiAvatara(avatar: string | null | undefined): string {
  if (!avatar) return "🙂";
  return rastavi(avatar)?.lik.emoji ?? avatar;
}

/**
 * Da li igrač sme da izabere ovaj avatar. [znacke] su značke koje ima (učitavaju se samo kad treba).
 * Vraća "ok", "nepoznat" ili "zakljucan".
 */
export async function proveriAvatar(
  avatar: unknown,
  znacke: () => Promise<string[]>,
): Promise<"ok" | "nepoznat" | "zakljucan"> {
  if (typeof avatar !== "string") return "nepoznat";
  if (STARI_AVATARI.includes(avatar)) return "ok";
  const r = rastavi(avatar);
  if (!r) return "nepoznat";
  if (!r.lik.znacka) return "ok";
  return (await znacke()).includes(r.lik.znacka) ? "ok" : "zakljucan";
}

/**
 * Isti lik na istoj boji već ima neko u sobi: vraća isti lik na prvoj slobodnoj boji (samo za tu partiju),
 * da se igrači razlikuju. Stari emoji avatari i avatar koji niko nema ostaju kakvi jesu.
 */
export function razlicitAvatar(avatar: string, zauzeti: string[]): string {
  const r = rastavi(avatar);
  if (!r || !zauzeti.includes(avatar)) return avatar;
  for (let k = 1; k < BROJ_BOJA; k++) {
    const drugi = `${r.lik.id}.${(r.boja + k) % BROJ_BOJA}`;
    if (!zauzeti.includes(drugi)) return drugi;
  }
  return avatar;
}
