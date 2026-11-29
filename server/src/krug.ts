// Krug prijatelja: ko sme da me zove u sobu i koga vidim na top listama.
// Prijatelj je (1) neko sa kim sam odigrao partiju (iz tabele rezultati, bez upisa) ili
// (2) neko ko je prihvatio moj link (soba ili lični link) ili zahtev posle brze igre, ili ja njegov
// (tabela prijateljstva). Partije iz brze igre sa nepoznatima (nasumicne_igre) se ne računaju.
// Raskid (ukloni/blokiraj) skriva par u oba smera, šta god da kažu (1) i (2).

/**
 * Podupit sa id-jevima mog kruga. Moj id je parametar ?1, pa svi upiti koji ga koriste
 * moraju da koriste samo numerisane parametre (?1, ?2, ...).
 */
export const KRUG = `
  SELECT id FROM (
    SELECT o.igrac_id AS id FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id != m.igrac_id
    WHERE m.igrac_id = ?1 AND m.igra_id NOT IN (SELECT igra_id FROM nasumicne_igre)
    UNION SELECT b FROM prijateljstva WHERE a = ?1
    UNION SELECT a FROM prijateljstva WHERE b = ?1
  )
  WHERE id NOT IN (SELECT sa FROM raskidi WHERE ko = ?1)
    AND id NOT IN (SELECT ko FROM raskidi WHERE sa = ?1)
    AND id NOT IN (SELECT igrac_id FROM roboti)`;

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

/** U brzoj igri sa nepoznatima vidi se samo prvo slovo imena: "Marko" → "M.". */
export function inicijal(ime: string): string {
  const prvo = Array.from(ime.trim())[0] ?? "?";
  return `${prvo.toLocaleUpperCase("sr")}.`;
}
