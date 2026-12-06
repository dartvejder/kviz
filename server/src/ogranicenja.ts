// Zaštita od spama: koliko zahteva sme da stigne sa jedne IP adrese (Cloudflare Rate Limiting u Workeru).
// Ograničenja su široka (cela učionica od 30 igrača iza jedne adrese prolazi bez problema), a služe da
// niko ne može, slanjem gomile zahteva, da potroši bazu (D1 upisi/čitanja) ili sobe (Durable Objects).
// Brojanje je približno i po Cloudflare lokaciji; to je dovoljno za ovu svrhu.

/** Cloudflare Rate Limiting veza iz wrangler.toml ([[ratelimits]]). */
export interface Ogranicivac {
  limit(opcije: { key: string }): Promise<{ success: boolean }>;
}

export interface OgranicenjaEnv {
  /** Svi /api i /ws zahtevi: 600 u minuti po IP adresi. */
  OGRANICI_SVE?: Ogranicivac;
  /** Skupi zahtevi (upis u bazu, nova soba, top lista...): 120 u minuti po IP adresi. */
  OGRANICI_SKUPO?: Ogranicivac;
  /** Novi nalozi: 20 u minuti po IP adresi. */
  OGRANICI_NALOZI?: Ogranicivac;
  /** Sa APP_CHECK=strogo: zahtevi bez ispravne App Check potvrde, 120 u minuti po IP adresi. */
  OGRANICI_BEZ_POTVRDE?: Ogranicivac;
}

export type Vrsta = "sve" | "skupo" | "nalozi" | "bez_potvrde";

/** Skupi GET zahtevi: čitaju mnogo redova iz baze ili upisuju posetu. */
const SKUPI_GET = [
  /^\/api\/top$/,
  /^\/api\/izazov\/top$/,
  /^\/api\/ime\/predlog$/,
  /^\/api\/istorija/,
  /^\/api\/igraci\/ja\/statistika$/,
  /^\/[ipd]\//,
];

/** Koja ograničenja važe za zahtev (redom, sva moraju da prođu). Prazno = bez ograničenja. */
export function ogranicenjaZa(metod: string, put: string): Vrsta[] {
  const api = put.startsWith("/api/") || put.startsWith("/ws/");
  const stranica = /^\/[ipd]\//.test(put);
  if (!api && !stranica) return [];
  if (metod === "OPTIONS") return ["sve"];
  if (put === "/api/igraci" && metod === "POST") return ["sve", "skupo", "nalozi"];
  if (put === "/api/verzija" || put === "/api/oblasti") return ["sve"];
  // Sve što menja nešto (upis u bazu, nova soba, red za brzu igru, push, prijave) je skupo.
  if (metod !== "GET") return ["sve", "skupo"];
  if (SKUPI_GET.some((r) => r.test(put))) return stranica ? ["skupo"] : ["sve", "skupo"];
  return ["sve"];
}

function vezaZa(env: OgranicenjaEnv, v: Vrsta): Ogranicivac | undefined {
  if (v === "sve") return env.OGRANICI_SVE;
  if (v === "skupo") return env.OGRANICI_SKUPO;
  return v === "nalozi" ? env.OGRANICI_NALOZI : env.OGRANICI_BEZ_POTVRDE;
}

/**
 * Koja granica je prekoračena (null = zahtev sme dalje). Bez IP adrese (lokalni testovi) ili bez veze u
 * okruženju sve prolazi, a i kad Cloudflare-ovo brojanje zakaže, zahtev prolazi (bolje propustiti nego
 * blokirati prave igrače).
 */
export async function prekoraceno(
  env: OgranicenjaEnv,
  ip: string | null,
  vrste: Vrsta[],
): Promise<Vrsta | null> {
  if (!ip) return null;
  for (const v of vrste) {
    const veza = vezaZa(env, v);
    if (!veza) continue;
    try {
      if (!(await veza.limit({ key: `${v}:${ip}` })).success) return v;
    } catch {
      return null;
    }
  }
  return null;
}

/** true = zahtev sme dalje (granice po putanji). */
export async function dozvoljeno(env: OgranicenjaEnv, metod: string, put: string, ip: string | null): Promise<boolean> {
  return (await prekoraceno(env, ip, ogranicenjaZa(metod, put))) === null;
}

/** Odgovor kad je ograničenje prekoračeno. */
export function previseZahteva(): Response {
  return new Response(JSON.stringify({ greska: "Previše zahteva. Sačekaj minut pa pokušaj ponovo." }), {
    status: 429,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": "*",
      "retry-after": "60",
    },
  });
}
