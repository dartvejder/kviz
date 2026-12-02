// "Moje prijave": igrač vidi šta je prijavio (pitanja i igrače), da li je prijava rešena i komentar moderatora.
// Odluku upisuje moderator u tabelu odluke_prijava (vidi schema.sql). Odluka važi samo za prijavu
// koja nije novija od nje: kad igrač ponovo prijavi isto, prijava je opet "na čekanju".

export type Stanje = "ceka" | "prihvacena" | "odbijena";

export interface RedPrijave {
  vrsta: "pitanje" | "igrac";
  cilj: string;
  razlog: string;
  napomena: string;
  vreme: number;
  /** Za pitanje: tekst pitanja iz banke (null ako je pitanje u međuvremenu izmenjeno). Za igrača: ime. */
  naslov: string | null;
  avatar?: string | null;
  stanje: number | null;
  komentar: string | null;
  tekst: string | null;
  odluka_vreme: number | null;
}

export interface MojaPrijava {
  vrsta: "pitanje" | "igrac";
  naslov: string;
  avatar?: string;
  razlog: string;
  napomena: string;
  vreme: number;
  stanje: Stanje;
  komentar: string;
  odluka_vreme?: number;
}

const STANJA: Record<number, Stanje> = { 1: "prihvacena", 2: "odbijena" };

export function mojePrijave(redovi: RedPrijave[]): MojaPrijava[] {
  return redovi
    .map((r) => {
      const reseno = r.stanje != null && r.odluka_vreme != null && r.odluka_vreme >= r.vreme;
      const naslov =
        r.vrsta === "pitanje"
          ? r.naslov ?? (r.tekst || "Pitanje je u međuvremenu izmenjeno")
          : r.naslov ?? "Igrač";
      return {
        vrsta: r.vrsta,
        naslov,
        ...(r.vrsta === "igrac" ? { avatar: r.avatar ?? "" } : {}),
        razlog: r.razlog,
        napomena: r.napomena,
        vreme: r.vreme,
        stanje: reseno ? STANJA[r.stanje!] ?? "ceka" : "ceka",
        komentar: reseno ? r.komentar ?? "" : "",
        ...(reseno ? { odluka_vreme: r.odluka_vreme! } : {}),
      } satisfies MojaPrijava;
    })
    .sort((a, b) => (b.odluka_vreme ?? b.vreme) - (a.odluka_vreme ?? a.vreme));
}

/**
 * Ključ za Claude-ovu dnevnu moderaciju: zaglavlje `X-Moderator-Kljuc` mora da se poklopi sa tajnom
 * `MODERATOR_KLJUC` u Cloudflare-u (najmanje 32 znaka). Bez tajne ključ je isključen.
 */
export function moderatorKljucOk(zaglavlje: string | null, tajna: string | undefined): boolean {
  if (!tajna || tajna.length < 32 || !zaglavlje || zaglavlje.length !== tajna.length) return false;
  let razlika = 0;
  for (let i = 0; i < tajna.length; i++) razlika |= tajna.charCodeAt(i) ^ zaglavlje.charCodeAt(i);
  return razlika === 0;
}
