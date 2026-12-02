// Istorija partija (2026-12-02): lista mojih partija i detalji jedne partije (pitanja, tačan
// odgovor, izbor svakog igrača). Pri kraju partije u postojeće redove (igre, rezultati) upisuje se
// i spisak pitanja sa redosledom odgovora i izbori igrača, pa istorija ne dodaje nove upise u D1.
// Partije od pre ove izmene vide se u listi (vrsta se pogađa iz drugih tabela), ali bez pitanja.
import { banka } from "./pitanja";
import type { Igrac, PitanjePregleda, Stanje } from "./igra";
import { nadimak } from "./nadimci";
import vikipedijaJson from "../vikipedija.json";
import opisiJson from "../opisi.json";

const vikipedija = vikipedijaJson as Record<string, string[]>;
const opisi = opisiJson as Record<string, string>;

export const VRSTE = ["soba", "brza", "izazov", "sam", "duel"] as const;
export type Vrsta = (typeof VRSTE)[number];

/** Šta pamtimo uz igru (kolona igre.podaci, JSON). */
export interface PodaciIgre {
  /** Sekundi po pitanju. */
  vreme?: number;
  /** Dnevni izazov: dan (beogradsko vreme). */
  dan?: string;
  /** Brza igra: nadimci sa liste (pravo ime nepoznatih se ne prikazuje). */
  nadimci?: Record<string, string>;
  /** Igra protiv senke ili duel: snimljeni igrač (nije u tabeli rezultati). */
  senka?: { id?: string; ime: string; avatar: string; poeni: number; tacnih: number; odgovori: string };
}

export function vrstaPartije(s: Stanje, ljudi: number): Vrsta {
  if (s.izazov) return "izazov";
  if (s.senka?.duel) return "duel";
  if (s.nasumicna) return "brza";
  return ljudi <= 1 ? "sam" : "soba";
}

/**
 * Za svako pitanje: [id, red] gde je red 4 cifre: za svako mesto u izmešanim opcijama originalni
 * redni broj u banci (0 = tačan, 1-3 netačni). Tako se iz izbora (0-3) vidi i koji je tekst izabran.
 */
export function pitanjaZaIstoriju(s: Stanje): [number, string][] {
  return s.pitanja.map((p) => {
    const z = banka.poId.get(p.id);
    const red = z ? [z[3], z[4], z[5], z[6]] : null;
    const cifre = p.opcije.map((o) => {
      const k = red ? red.indexOf(o) : -1;
      return k < 0 ? "?" : String(k);
    });
    return [p.id, cifre.join("")];
  });
}

/** Izbori igrača po pitanju kao niska: cifra 0-3 = mesto u izmešanim opcijama, "-" = bez odgovora. */
export function odgovoriZaIstoriju(s: Stanje, igracId: string): string {
  return s.pitanja.map((_, k) => {
    const v = s.istorija?.[igracId]?.[k];
    return v == null || v < 0 || v > 3 ? "-" : String(v);
  }).join("");
}

export function podaciZaIstoriju(s: Stanje, igraju: Igrac[]): PodaciIgre {
  const podaci: PodaciIgre = { vreme: s.opcije.vreme };
  if (s.izazov) podaci.dan = s.izazov;
  if (s.nasumicna) podaci.nadimci = Object.fromEntries(igraju.map((i) => [i.id, i.nadimak ?? nadimak(i.id)]));
  const senka = s.senka ? s.igraci.find((i) => i.senka) : undefined;
  if (s.senka && senka) {
    podaci.senka = {
      ...(s.senka.duel ? { id: s.senka.duel.igracId } : {}),
      ime: s.senka.duel ? s.senka.duel.ime : s.senka.nadimak,
      avatar: s.senka.avatar,
      poeni: senka.poeni,
      tacnih: senka.tacnih,
      odgovori: odgovoriZaIstoriju(s, senka.id),
    };
  }
  return podaci;
}

/** Učesnik partije kako ga vidi igrač koji gleda istoriju. */
export interface Ucesnik {
  id: string;
  ime: string;
  avatar: string;
  poeni: number;
  tacnih: number;
  ja?: boolean;
  senka?: boolean;
}

export interface RedRezultata {
  igrac_id: string;
  poeni: number;
  tacnih: number;
  ime: string | null;
  avatar: string | null;
}

export function citajPodatke(tekst: string | null | undefined): PodaciIgre {
  if (!tekst) return {};
  try {
    const p = JSON.parse(tekst) as PodaciIgre;
    return p && typeof p === "object" ? p : {};
  } catch {
    return {};
  }
}

/** Svi učesnici, sortirani po poenima (senka je deo poretka). U brzoj igri nadimci umesto imena. */
export function ucesnici(redovi: RedRezultata[], podaci: PodaciIgre, ja: string, vrsta: Vrsta): Ucesnik[] {
  const lista: Ucesnik[] = redovi.map((r) => ({
    id: r.igrac_id,
    ime:
      r.igrac_id === ja
        ? (r.ime ?? "Ti")
        : vrsta === "brza"
          ? (podaci.nadimci?.[r.igrac_id] ?? nadimak(r.igrac_id))
          : (r.ime ?? "Obrisan nalog"),
    avatar: r.avatar ?? "🙂",
    poeni: r.poeni,
    tacnih: r.tacnih,
    ...(r.igrac_id === ja ? { ja: true } : {}),
  }));
  if (podaci.senka) {
    lista.push({
      id: "senka",
      ime: podaci.senka.ime,
      avatar: podaci.senka.avatar,
      poeni: podaci.senka.poeni,
      tacnih: podaci.senka.tacnih,
      senka: true,
    });
  }
  return lista.sort((a, b) => b.poeni - a.poeni || (a.ja ? -1 : b.ja ? 1 : 0));
}

/** Mesto igrača (isti poeni = isto mesto). */
export function mesto(lista: { poeni: number }[], poeni: number): number {
  return 1 + lista.filter((u) => u.poeni > poeni).length;
}

/** Pitanja partije za detalje istorije, u istom obliku kao pregled posle partije. */
export function pitanjaIstorije(
  pitanjaJson: string | null | undefined,
  odgovori: Record<string, string | null | undefined>,
): PitanjePregleda[] | null {
  if (!pitanjaJson) return null;
  let spisak: [number, string][];
  try {
    spisak = JSON.parse(pitanjaJson) as [number, string][];
  } catch {
    return null;
  }
  if (!Array.isArray(spisak)) return null;
  const rezultat: PitanjePregleda[] = [];
  spisak.forEach(([id, red], k) => {
    const z = banka.poId.get(id);
    // Pitanje je u međuvremenu ispravljeno (novi id) ili obrisano: ne prikazuje se.
    if (!z || typeof red !== "string" || red.length !== 4 || red.includes("?")) return;
    const tekstovi = [z[3], z[4], z[5], z[6]];
    const opcije = [...red].map((c) => tekstovi[Number(c)]);
    const izbori: Record<string, number | null> = {};
    for (const [igrac, niz] of Object.entries(odgovori)) {
      if (typeof niz !== "string") continue;
      const c = niz[k];
      izbori[igrac] = c && c >= "0" && c <= "3" ? Number(c) : null;
    }
    rezultat.push({
      id,
      oblast: z[1],
      tekst: z[2],
      opcije,
      tacan: red.indexOf("0"),
      odgovori: izbori,
      ...(vikipedija[id] ? { vikipedija: vikipedija[id] } : {}),
      ...(opisi[id] ? { opis: opisi[id] } : {}),
    });
  });
  return rezultat;
}

/**
 * Vrsta partije u SQL-u: nove partije imaju kolonu vrsta; za starije se pogađa (dnevni izazov ima isto
 * vreme kraja u tabeli izazov, brza igra je u nasumicne_igre, jedan igrač = sam, inače soba).
 * Očekuje alias r (rezultati) i g (igre).
 */
export const SQL_VRSTA = `COALESCE(g.vrsta,
  CASE WHEN EXISTS (SELECT 1 FROM izazov z WHERE z.igrac_id = r.igrac_id AND z.kraj = r.kraj) THEN 'izazov'
       WHEN EXISTS (SELECT 1 FROM nasumicne_igre n WHERE n.igra_id = r.igra_id) THEN 'brza'
       WHEN (SELECT COUNT(*) FROM rezultati o WHERE o.igra_id = r.igra_id) = 1 THEN 'sam'
       ELSE 'soba' END)`;

/** Koliko partija ide u jednu stranu liste. */
export const STRANA_ISTORIJE = 30;
