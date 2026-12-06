import { beforeEach, describe, expect, it } from "vitest";
import { proveriPotvrdu, zaboraviZaTest } from "../src/provera";
import { izbroj, stanjeZaTest, upisiAkoTreba } from "../src/brojac";

const b64 = (b: Uint8Array | string) =>
  Buffer.from(typeof b === "string" ? new TextEncoder().encode(b) : b).toString("base64url");

async function par() {
  const k = (await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true,
    ["sign", "verify"],
  )) as CryptoKeyPair;
  const jwk = (await crypto.subtle.exportKey("jwk", k.publicKey)) as JsonWebKey;
  return { k, jwk: { kid: "k1", kty: "RSA", n: jwk.n!, e: jwk.e! } };
}

async function potvrda(k: CryptoKeyPair, telo: Record<string, unknown>, kid = "k1") {
  const z = b64(JSON.stringify({ alg: "RS256", kid, typ: "JWT" }));
  const t = b64(JSON.stringify(telo));
  const potpis = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", k.privateKey, new TextEncoder().encode(`${z}.${t}`));
  return `${z}.${t}.${b64(new Uint8Array(potpis))}`;
}

const SAD = 1_800_000_000_000;
const dobro = {
  iss: "https://firebaseappcheck.googleapis.com/259335491883",
  aud: ["projects/259335491883", "projects/kviz-push"],
  sub: "1:259335491883:android:a0b86992317f79f27cb56e",
  exp: SAD / 1000 + 3600,
};

describe("App Check potvrda", () => {
  beforeEach(() => zaboraviZaTest());

  it("ispravna potvrda prolazi i zna platformu; ključevi se preuzimaju jednom", async () => {
    const { k, jwk } = await par();
    let preuzeto = 0;
    const preuzmi = async () => (preuzeto++, new Response(JSON.stringify({ keys: [jwk] })));
    const p = await potvrda(k, dobro);
    expect(await proveriPotvrdu(p, SAD, preuzmi)).toEqual({ stanje: "ok", platforma: "android" });
    const p2 = await potvrda(k, { ...dobro, sub: "1:259335491883:ios:68f7f1501d42a5527cb56e" });
    expect(await proveriPotvrdu(p2, SAD, preuzmi)).toEqual({ stanje: "ok", platforma: "ios" });
    expect(preuzeto).toBe(1);
  });

  it("bez zaglavlja je 'nema', a istekla, tuđa ili lažno potpisana je 'lose'", async () => {
    const { k, jwk } = await par();
    const drugi = await par();
    const preuzmi = async () => new Response(JSON.stringify({ keys: [jwk] }));
    expect(await proveriPotvrdu(null, SAD, preuzmi)).toEqual({ stanje: "nema" });
    expect(await proveriPotvrdu("nije.jwt", SAD, preuzmi)).toEqual({ stanje: "lose" });
    for (const telo of [
      { ...dobro, exp: SAD / 1000 - 1 },
      { ...dobro, aud: ["projects/drugi"] },
      { ...dobro, iss: "https://firebaseappcheck.googleapis.com/1" },
      { ...dobro, sub: "1:1:android:tudja" },
    ]) {
      expect(await proveriPotvrdu(await potvrda(k, telo), SAD, preuzmi)).toEqual({ stanje: "lose" });
    }
    expect(await proveriPotvrdu(await potvrda(drugi.k, dobro), SAD, preuzmi)).toEqual({ stanje: "lose" });
  });
});

describe("brojanje zaštite", () => {
  it("skuplja u memoriji i upisuje najviše jednom u minuti, jednim batch-om", async () => {
    stanjeZaTest().reset();
    const batchevi: unknown[][] = [];
    const db = {
      prepare: (sql: string) => ({ bind: (...a: unknown[]) => ({ sql, a }) }),
      batch: async (x: unknown[]) => (batchevi.push(x), []),
    } as unknown as D1Database;
    izbroj("zastita_429_sve");
    izbroj("zastita_429_sve");
    izbroj("potvrda_ok", "android");
    await upisiAkoTreba(db, SAD);
    expect(batchevi).toHaveLength(1);
    expect((batchevi[0] as { a: unknown[] }[]).map((x) => x.a)).toEqual([
      ["2027-01-15", "zastita_429_sve", "", 2],
      ["2027-01-15", "potvrda_ok", "android", 1],
    ]);
    izbroj("potvrda_nema");
    await upisiAkoTreba(db, SAD + 30_000);
    expect(batchevi).toHaveLength(1);
    await upisiAkoTreba(db, SAD + 61_000);
    expect(batchevi).toHaveLength(2);
  });
});
