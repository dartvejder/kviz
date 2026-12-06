// Krug prijatelja: ko sme da me zove u sobu i koga vidim na top listama.
// Od 2026-12-06 prijatelj je samo onaj ko je to postao svesno (tabela prijateljstva): prihvaćen
// zahtev (ili oboje dodali jedno drugo posle partije) ili otvoren lični link/kod. Zajednička partija
// više ne pravi prijatelja, samo "nedavnog igrača" (raniji parovi iz partija su jednom prepisani u
// tabelu, vidi schema.sql). Raskid (ukloni/blokiraj) skriva par u oba smera.

/**
 * Podupit sa id-jevima mog kruga. Moj id je parametar ?1, pa svi upiti koji ga koriste
 * moraju da koriste samo numerisane parametre (?1, ?2, ...).
 */
export const KRUG = `
  SELECT id FROM (
    SELECT b AS id FROM prijateljstva WHERE a = ?1
    UNION SELECT a FROM prijateljstva WHERE b = ?1
  )
  WHERE id NOT IN (SELECT sa FROM raskidi WHERE ko = ?1)
    AND id NOT IN (SELECT ko FROM raskidi WHERE sa = ?1)
    AND id NOT IN (SELECT igrac_id FROM roboti)`;

/** Koliko novih prijatelja dnevno može da dođe preko jednog ličnog linka (koda). */
export const LICNI_DNEVNO = 10;

/** Privatni nadimak prijatelja (vidim ga samo ja): do 20 znakova, bez kontrolnih znakova. */
export function cistaOznaka(x: unknown): string | null {
  if (typeof x !== "string") return null;
  const t = x.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim();
  return [...t].slice(0, 20).join("");
}

/** Par za tabelu prijateljstva: uvek manji id prvi. */
export function par(x: string, y: string): [string, string] {
  return x < y ? [x, y] : [y, x];
}

const SLOVA_LINKA = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
export const LICNI_REGEX = /^[A-HJ-NP-Z2-9]{8}$/;

/** Kod ličnog linka: 8 znakova bez slova koja se mešaju (O/0, I/1). */
export function noviLicniKod(): string {
  const b = crypto.getRandomValues(new Uint8Array(8));
  return [...b].map((x) => SLOVA_LINKA[x % SLOVA_LINKA.length]).join("");
}

export const RAZLOZI_IGRACA = ["ime", "ponasanje", "drugo"] as const;

export interface Mesto {
  mesto: number;
  od: number;
}

/**
 * Tekst jutarnje poruke izazova. [svi] je mesto među svima; [krug] mesto među prijateljima
 * koji su juče igrali (sa mnom), ili null ako nijedan prijatelj nije igrao.
 * Ime pobednika se kaže samo ako je pobednik iz mog kruga.
 */
export function tekstJutarnje(
  svi: Mesto,
  poeni: string,
  krug: (Mesto & { pobednik: string }) | null,
): { naslov: string; tekst: string } {
  const novi = "Novi izazov te čeka!";
  if (svi.od === 1) return { naslov: "Dnevni izazov", tekst: `Juče: jedini igrač izazova, ${poeni}. ${novi}` };
  if (svi.mesto === 1) {
    return { naslov: "🏆 Pobeda u dnevnom izazovu!", tekst: `Juče: 1. mesto od ${svi.od}, ${poeni}. ${novi}` };
  }
  if (!krug) return { naslov: "Dnevni izazov", tekst: `Juče: ${svi.mesto}. mesto od ${svi.od}, ${poeni}. ${novi}` };
  const ukupno = `${svi.mesto}. od ${svi.od} ukupno`;
  if (krug.mesto === 1) {
    return {
      naslov: "🏆 Najbolji među prijateljima!",
      tekst: `Juče: 1. mesto među prijateljima (${ukupno}), ${poeni}. ${novi}`,
    };
  }
  return {
    naslov: "Dnevni izazov",
    tekst: `Juče: ${krug.mesto}. mesto među prijateljima (${ukupno}), ${poeni}. Pobednik: ${krug.pobednik}. ${novi}`,
  };
}
