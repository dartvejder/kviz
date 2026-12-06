// Firebase App Check: potvrda (Google Play Integrity na Androidu, Apple na iPhone-u) da zahtev stiže iz
// prave, neizmenjene aplikacije. Aplikacija šalje potvrdu u zaglavlju X-Firebase-AppCheck, a server je
// proverava sam (JWT potpisan Google-ovim ključem). Za sada se samo broji (vidi brojac.ts i mejl sa
// statistikom); sa APP_CHECK=strogo zahtevi bez ispravne potvrde dobijaju nižu granicu, ali nikad se ne
// odbijaju potpuno, jer stare verzije aplikacije i telefoni bez Google Play-a nemaju potvrdu.

/** Firebase projekat "Kviz Push" (broj projekta; nije tajna). */
export const BROJ_PROJEKTA = "259335491883";
export const PROJEKAT = "kviz-push";
const IZDAVAC = `https://firebaseappcheck.googleapis.com/${BROJ_PROJEKTA}`;
const KLJUCEVI_URL = "https://firebaseappcheck.googleapis.com/v1/jwks";
/** Aplikacije iz Firebase-a (iz push_opcije.dart). */
const APLIKACIJE: Record<string, "android" | "ios"> = {
  "1:259335491883:android:a0b86992317f79f27cb56e": "android",
  "1:259335491883:ios:68f7f1501d42a5527cb56e": "ios",
};

export type Ishod = { stanje: "ok"; platforma: "android" | "ios" } | { stanje: "nema" } | { stanje: "lose" };

interface Jwk {
  kid: string;
  kty: string;
  n: string;
  e: string;
  alg?: string;
}

let kljucevi: { preuzeto: number; mapa: Map<string, CryptoKey> } | null = null;
/** Već proverene potvrde (u ovoj instanci Workera) do isteka, da se potpis ne proverava na svaki zahtev. */
const provereno = new Map<string, { do: number; platforma: "android" | "ios" }>();

type Preuzmi = (url: string) => Promise<Response>;

/** Google-ovi javni ključevi: čuvaju se 6 sati; nepoznat kid osvežava spisak najviše jednom u 10 minuta. */
async function kljuc(kid: string, preuzmi: Preuzmi, sad: number): Promise<CryptoKey | null> {
  const star = !kljucevi || sad - kljucevi.preuzeto > 6 * 3600_000;
  const nepoznat = !!kljucevi && !kljucevi.mapa.has(kid) && sad - kljucevi.preuzeto > 10 * 60_000;
  if (star || nepoznat) {
    const odg = await preuzmi(KLJUCEVI_URL);
    if (!odg.ok) return kljucevi?.mapa.get(kid) ?? null;
    const { keys } = (await odg.json()) as { keys: Jwk[] };
    const mapa = new Map<string, CryptoKey>();
    for (const k of keys ?? []) {
      if (k.kty !== "RSA") continue;
      mapa.set(
        k.kid,
        await crypto.subtle.importKey(
          "jwk",
          { kty: "RSA", n: k.n, e: k.e, alg: "RS256", ext: true },
          { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
          false,
          ["verify"],
        ),
      );
    }
    kljucevi = { preuzeto: sad, mapa };
  }
  return kljucevi?.mapa.get(kid) ?? null;
}

function base64url(s: string): Uint8Array {
  const b = atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4));
  return Uint8Array.from(b, (c) => c.charCodeAt(0));
}

/** Proverava potvrdu iz zaglavlja. Bez zaglavlja "nema"; pogrešan potpis, istekla ili tuđa potvrda "lose". */
export async function proveriPotvrdu(
  potvrda: string | null,
  sad = Date.now(),
  preuzmi: Preuzmi = (u) => fetch(u),
): Promise<Ishod> {
  if (!potvrda) return { stanje: "nema" };
  const zapamceno = provereno.get(potvrda);
  if (zapamceno && zapamceno.do > sad) return { stanje: "ok", platforma: zapamceno.platforma };
  try {
    const delovi = potvrda.split(".");
    if (delovi.length !== 3 || potvrda.length > 4096) return { stanje: "lose" };
    const zaglavlje = JSON.parse(new TextDecoder().decode(base64url(delovi[0]))) as { alg?: string; kid?: string; typ?: string };
    if (zaglavlje.alg !== "RS256" || !zaglavlje.kid) return { stanje: "lose" };
    const telo = JSON.parse(new TextDecoder().decode(base64url(delovi[1]))) as {
      iss?: string;
      aud?: string[] | string;
      exp?: number;
      sub?: string;
    };
    const aud = Array.isArray(telo.aud) ? telo.aud : [telo.aud];
    const platforma = APLIKACIJE[telo.sub ?? ""];
    if (
      telo.iss !== IZDAVAC ||
      !aud.some((a) => a === `projects/${BROJ_PROJEKTA}` || a === `projects/${PROJEKAT}`) ||
      typeof telo.exp !== "number" ||
      telo.exp * 1000 <= sad ||
      !platforma
    ) {
      return { stanje: "lose" };
    }
    const k = await kljuc(zaglavlje.kid, preuzmi, sad);
    if (!k) return { stanje: "lose" };
    const ok = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      k,
      base64url(delovi[2]),
      new TextEncoder().encode(`${delovi[0]}.${delovi[1]}`),
    );
    if (!ok) return { stanje: "lose" };
    if (provereno.size > 5000) provereno.clear();
    provereno.set(potvrda, { do: telo.exp * 1000, platforma });
    return { stanje: "ok", platforma };
  } catch {
    return { stanje: "lose" };
  }
}

/** Samo za testove: zaboravi preuzete ključeve i proverene potvrde. */
export function zaboraviZaTest() {
  kljucevi = null;
  provereno.clear();
}
