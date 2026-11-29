import { describe, expect, it } from "vitest";
import { tagPoruke, upisiPoruke, zaAplikaciju, zaListu } from "../src/poruke";

const db = {
  prepare: (sql: string) => ({ bind: (...a: unknown[]) => ({ sql, a }) }),
} as unknown as D1Database;

describe("obaveštenja u aplikaciji", () => {
  it("čuvaju se samo događaji, ne jutarnji izazov", () => {
    expect(zaListu({ naslov: "x", tekst: "y", podaci: { tip: "poziv", kod: "ABCDEF" } })).toBe(true);
    expect(zaListu({ naslov: "x", tekst: "y", podaci: { tip: "izazov" } })).toBe(false);
    expect(zaListu({ naslov: "x", tekst: "y" })).toBe(false);
    expect(upisiPoruke(db, ["a"], { naslov: "x", tekst: "y", podaci: { tip: "izazov" } }, 1)).toEqual([]);
  });

  it("jedan upis po primaocu, sa tagom poruke", () => {
    const u = upisiPoruke(db, ["a", "b"], { naslov: "N", tekst: "T", podaci: { tip: "prijatelj" }, tag: "prijatelj-x" }, 5) as unknown as {
      sql: string;
      a: unknown[];
    }[];
    expect(u).toHaveLength(2);
    expect(u[1].a).toEqual(["b", "prijatelj-x", "N", "T", '{"tip":"prijatelj"}', 5]);
    expect(u[0].sql).toContain("procitano = 0");
    expect(tagPoruke({ naslov: "", tekst: "", podaci: { tip: "admin" } })).toBe("admin");
  });

  it("red za aplikaciju: novo dok nije pročitano, pokvaren JSON je prazan", () => {
    const r = { tag: "t", naslov: "N", tekst: "T", podaci: '{"tip":"soba","kod":"ABCDEF"}', vreme: 9, procitano: 0 };
    expect(zaAplikaciju(r)).toEqual({ tag: "t", naslov: "N", tekst: "T", podaci: { tip: "soba", kod: "ABCDEF" }, vreme: 9, novo: true });
    expect(zaAplikaciju({ ...r, procitano: 1, podaci: "{" })).toMatchObject({ podaci: {}, novo: false });
  });
});
