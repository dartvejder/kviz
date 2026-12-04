// Najmanji build aplikacije po platformi. Postavlja se u Cloudflare-u (MIN_ANDROID, MIN_IOS) bez novog postavljanja.
export const PRODAVNICA = {
  android: "https://play.google.com/store/apps/details?id=rs.kviz.app",
  ios: "https://testflight.apple.com/join/wsu5cUPK",
};

const broj = (x: string | undefined) => {
  const n = Number.parseInt(x ?? "", 10);
  return Number.isFinite(n) && n > 0 ? n : 0;
};

/** Baner reklama u aplikaciji: "ne", "proba" (Googleove probne) ili "prave". Sve ostalo je "ne". */
export function rezimReklama(x: string | undefined): "ne" | "proba" | "prave" {
  const v = (x ?? "").trim().toLowerCase();
  return v === "proba" || v === "prave" ? v : "ne";
}

export function minVerzija(env: { MIN_ANDROID?: string; MIN_IOS?: string; REKLAME?: string }) {
  return {
    android: { min: broj(env.MIN_ANDROID), prodavnica: PRODAVNICA.android },
    ios: { min: broj(env.MIN_IOS), prodavnica: PRODAVNICA.ios },
    reklame: rezimReklama(env.REKLAME),
  };
}

/** Verzija aplikacije iz WebSocket adrese (?v=android-2115 ili ?v=ios-17), za rezultate partija. */
export function verzijaAplikacije(v: string | null | undefined): { platforma: "android" | "ios"; build: number } | null {
  const m = /^(android|ios)-(\d{1,7})$/.exec(v ?? "");
  if (!m) return null;
  const build = Number.parseInt(m[2], 10);
  return build > 0 ? { platforma: m[1] as "android" | "ios", build } : null;
}
