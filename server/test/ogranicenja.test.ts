import { describe, expect, it } from "vitest";
import { dozvoljeno, ogranicenjaZa, type Ogranicivac } from "../src/ogranicenja";

function brojac(granica: number): Ogranicivac & { kljucevi: string[] } {
  const n = new Map<string, number>();
  const kljucevi: string[] = [];
  return {
    kljucevi,
    async limit({ key }) {
      kljucevi.push(key);
      n.set(key, (n.get(key) ?? 0) + 1);
      return { success: n.get(key)! <= granica };
    },
  };
}

describe("koja ograničenja važe", () => {
  it("novi nalog prolazi kroz sva tri", () => {
    expect(ogranicenjaZa("POST", "/api/igraci")).toEqual(["sve", "skupo", "nalozi"]);
  });
  it("upisi, top lista i stranice pozivnice su skupi; obični GET nije", () => {
    expect(ogranicenjaZa("POST", "/api/analitika")).toEqual(["sve", "skupo"]);
    expect(ogranicenjaZa("POST", "/api/sobe")).toEqual(["sve", "skupo"]);
    expect(ogranicenjaZa("DELETE", "/api/brza")).toEqual(["sve", "skupo"]);
    expect(ogranicenjaZa("GET", "/api/top")).toEqual(["sve", "skupo"]);
    expect(ogranicenjaZa("GET", "/api/ime/predlog")).toEqual(["sve", "skupo"]);
    expect(ogranicenjaZa("GET", "/i/ABC123")).toEqual(["skupo"]);
    expect(ogranicenjaZa("GET", "/api/poruke")).toEqual(["sve"]);
    expect(ogranicenjaZa("GET", "/ws/ABC123")).toEqual(["sve"]);
  });
  it("početna, politika i .well-known nisu ograničeni", () => {
    for (const p of ["/", "/privacy", "/.well-known/assetlinks.json"]) expect(ogranicenjaZa("GET", p)).toEqual([]);
  });
});

describe("dozvoljeno", () => {
  it("broji po IP adresi i posle granice odbija", async () => {
    const sve = brojac(3);
    const env = { OGRANICI_SVE: sve };
    for (let i = 0; i < 3; i++) expect(await dozvoljeno(env, "GET", "/api/poruke", "1.2.3.4")).toBe(true);
    expect(await dozvoljeno(env, "GET", "/api/poruke", "1.2.3.4")).toBe(false);
    expect(await dozvoljeno(env, "GET", "/api/poruke", "5.6.7.8")).toBe(true);
    expect(sve.kljucevi[0]).toBe("sve:1.2.3.4");
  });
  it("novi nalozi imaju svoju, nižu granicu", async () => {
    const env = { OGRANICI_SVE: brojac(100), OGRANICI_SKUPO: brojac(100), OGRANICI_NALOZI: brojac(2) };
    expect(await dozvoljeno(env, "POST", "/api/igraci", "1.1.1.1")).toBe(true);
    expect(await dozvoljeno(env, "POST", "/api/igraci", "1.1.1.1")).toBe(true);
    expect(await dozvoljeno(env, "POST", "/api/igraci", "1.1.1.1")).toBe(false);
    expect(await dozvoljeno(env, "POST", "/api/sobe", "1.1.1.1")).toBe(true);
  });
  it("bez IP adrese, bez veze ili kad brojanje pukne, zahtev prolazi", async () => {
    expect(await dozvoljeno({ OGRANICI_SVE: brojac(0) }, "GET", "/api/poruke", null)).toBe(true);
    expect(await dozvoljeno({}, "POST", "/api/igraci", "1.1.1.1")).toBe(true);
    const puca: Ogranicivac = { limit: () => Promise.reject(new Error("x")) };
    expect(await dozvoljeno({ OGRANICI_SVE: puca }, "GET", "/api/poruke", "1.1.1.1")).toBe(true);
  });
});
