import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { Banka, jeTezine, uzorak, type Uspeh, type Zapis } from "../src/banka";
import { seme } from "../src/igra";
import { banka } from "../src/pitanja";

const z = (id: number, oblast: string): Zapis => [id, oblast, `Pitanje ${id}?`, "a", "b", "c", "d"];
const mala = new Banka([z(3, "Sport"), z(1, "Istorija"), z(2, "Sport"), z(4, "Film"), z(5, "Istorija"), z(6, "Sport")]);

describe("banka pitanja", () => {
  it("oblasti po azbučnom redu sa brojem pitanja", () => {
    expect(mala.oblasti).toEqual([
      { oblast: "Film", broj: 1 },
      { oblast: "Istorija", broj: 2 },
      { oblast: "Sport", broj: 3 },
    ]);
  });

  it("bira samo iz izabranih oblasti, bez ponavljanja", () => {
    const r = mala.izaberi(["Sport"], 3, "sve", new Set(), new Map());
    expect(r.map((x) => x.id).sort()).toEqual([2, 3, 6]);
  });

  it("prvo neviđena, pa tek onda već viđena", () => {
    const r = mala.izaberi(["Sport"], 3, "sve", new Set([2, 3]), new Map());
    expect(r[0].id).toBe(6);
    expect(r.map((x) => x.id).sort()).toEqual([2, 3, 6]);
  });

  it("težina: prvo pitanja te težine, pa ostala", () => {
    const uspeh: Uspeh = new Map([[2, [9, 10]], [3, [1, 10]]]);
    const r = mala.izaberi(["Sport"], 1, "lako", new Set(), uspeh);
    expect(r.map((x) => x.id)).toEqual([2]);
    expect(mala.izaberi(["Sport"], 1, "tesko", new Set(), uspeh).map((x) => x.id)).toEqual([3]);
    expect(mala.izaberi(["Sport"], 3, "lako", new Set(), uspeh)).toHaveLength(3);
  });

  it("jeTezine prati staro pravilo (bar 5 odgovora, 70% / 40%)", () => {
    expect(jeTezine(undefined, "srednje")).toBe(true);
    expect(jeTezine([4, 4], "lako")).toBe(false);
    expect(jeTezine([7, 10], "lako")).toBe(true);
    expect(jeTezine([3, 10], "tesko")).toBe(true);
    expect(jeTezine([5, 10], "srednje")).toBe(true);
    expect(jeTezine([9, 10], "srednje")).toBe(false);
  });

  it("uzorak ne ponavlja i ne prelazi dužinu", () => {
    expect(uzorak([1, 2, 3], 10).sort()).toEqual([1, 2, 3]);
    expect(new Set(uzorak([1, 2, 3, 4, 5], 3)).size).toBe(3);
  });

  it("dnevni izazov: isti redosled kao raniji SQL", () => {
    const k = 12345;
    const ocekivano = [...mala.zapisi]
      .sort((a, b) => ((a[0] * 2654435761 + k) % 1000003) - ((b[0] * 2654435761 + k) % 1000003) || a[0] - b[0])
      .slice(0, 4)
      .map((x) => x[0]);
    expect(mala.izazov(k, 4).map((x) => x.id)).toEqual(ocekivano);
  });

  it("sumnjiva pitanja: izazov ih preskače, ostali redosled isti", () => {
    const k = 12345;
    const svi = mala.izazov(k, 5).map((x) => x.id);
    expect(mala.izazov(k, 4, new Set([svi[1]])).map((x) => x.id)).toEqual([svi[0], ...svi.slice(2, 5)]);
  });

  it("sumnjiva pitanja dolaze tek kad drugih nema", () => {
    const sva = mala.zapisi.map((z) => z[0]);
    const izbegni = new Set(sva.slice(0, 2));
    const r = mala.izaberi([], sva.length - 2, "sve", new Set(), new Map(), Math.random, izbegni).map((x) => x.id);
    expect(r.some((id) => izbegni.has(id))).toBe(false);
    expect(mala.izaberi([], sva.length, "sve", new Set(), new Map(), Math.random, izbegni)).toHaveLength(sva.length);
  });
});

describe("prava banka (build/pitanja.json)", () => {
  it("ima sva pitanja sa jedinstvenim id-jem i 18 oblasti", () => {
    expect(banka.zapisi.length).toBeGreaterThan(9000);
    expect(banka.poId.size).toBe(banka.zapisi.length);
    expect(banka.oblasti.length).toBeGreaterThanOrEqual(12);
  });

  it("uvod u aplikaciji pominje tačan broj pitanja (zaokružen na hiljadu)", () => {
    // Posle svakog talasa novih pitanja osveži „Preko N.000 pitanja“ u app/lib/ekrani/uvod.dart
    // (i opis na Play-u). Ovaj test pada kad broj u uvodu zaostane.
    const uvod = readFileSync(new URL("../../app/lib/ekrani/uvod.dart", import.meta.url), "utf8");
    const pomenuto = [...uvod.matchAll(/Preko (\d+)\.000 pitanja/g)].map((m) => Number(m[1]) * 1000);
    expect(pomenuto.length).toBeGreaterThan(0);
    const ocekivano = Math.floor(banka.zapisi.length / 1000) * 1000;
    for (const n of pomenuto) expect(n).toBe(ocekivano);
  });

  it("id-jevi starih pitanja su isti kao u D1", () => {
    expect(banka.poId.get(1)?.[2]).toBe("Koje godine je počeo Prvi svetski rat?");
  });

  it("dnevni izazov je isti kao raniji SQL u D1 (provereno na bazi 2026-11-29)", () => {
    const k = (dan: string) => Math.floor(seme(`pitanja-${dan}`)() * 1_000_000) + 1;
    // Provereno na banci od 2026-11-29 (id do 9466); kasnije dodata pitanja se izostavljaju.
    // Izazov za dan se pri prvoj igri upisuje u izazov_pitanja, pa nova pitanja ne menjaju već odigran dan.
    const novija = new Set(banka.zapisi.map((z) => z[0]).filter((id) => id > 9466));
    expect(banka.izazov(k("2026-11-28"), 10, novija).map((p) => p.id)).toEqual([9200, 8646, 8092, 7538, 6984, 6430, 5876, 5322, 4768, 4214]);
    expect(banka.izazov(k("2026-11-29"), 10, novija).map((p) => p.id)).toEqual([1607, 1053, 499, 9176, 8622, 8068, 7514, 6960, 6406, 5852]);
  });
});
