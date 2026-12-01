// Prisustvo na početnom ekranu (vidi red.ts): čiste funkcije, da se mogu testirati bez Cloudflare-a.

/** Ko je na vezi prisustva (čuva se uz WebSocket, preživi uspavljivanje objekta). */
export interface Prisutan {
  id: string;
  ime: string;
  avatar: string;
  nadimak: string;
  dostupan: boolean;
}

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
    m.set(p.id, pre ? { ...p, dostupan: pre.dostupan || p.dostupan } : p);
  }
  return [...m.values()];
}

/**
 * Šta igrač vidi u "Sada u Kvizu": prijatelji (iz kruga) sa imenom i id-jem (za poziv), ostali samo
 * avatar i nadimak, i to samo ako su dostupni za brzu igru. Blokirani (u oba smera) se izostavljaju,
 * a koliko je ostalih (nedostupnih) samo se broji.
 */
export function podeliPrisutne(drugi: Prisutan[], krug: Set<string>, blok: Set<string>) {
  const prijatelji: { id: string; ime: string; avatar: string }[] = [];
  const ostali: { avatar: string; nadimak: string }[] = [];
  let skriveni = 0;
  for (const p of drugi) {
    if (blok.has(p.id)) continue;
    if (krug.has(p.id)) prijatelji.push({ id: p.id, ime: p.ime, avatar: p.avatar });
    else if (p.dostupan) ostali.push({ avatar: p.avatar, nadimak: p.nadimak });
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
