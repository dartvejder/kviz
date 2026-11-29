import { describe, expect, it } from "vitest";
import { PRIDEVI, ZIVOTINJE, nadimak } from "../src/nadimci";

describe("nadimci za brzu igru", () => {
  it("lista nema duplikata", () => {
    expect(new Set(PRIDEVI).size).toBe(PRIDEVI.length);
    expect(new Set(ZIVOTINJE).size).toBe(ZIVOTINJE.length);
  });

  it("isti igrač uvek dobija isti nadimak sa liste", () => {
    const n = nadimak("0c5ad97b-bda2-48ee-b687-0dc8bd195008");
    expect(nadimak("0c5ad97b-bda2-48ee-b687-0dc8bd195008")).toBe(n);
    const [p, z] = n.split(" ");
    expect(PRIDEVI).toContain(p);
    expect(ZIVOTINJE).toContain(z);
  });

  it("u jednoj sobi nikad dva ista nadimka", () => {
    const zauzeti: string[] = [];
    for (let i = 0; i < 30; i++) zauzeti.push(nadimak(`igrac-${i}`, zauzeti));
    expect(new Set(zauzeti).size).toBe(30);
    // Čak i kad je nečiji nadimak već zauzet, dobija drugi.
    const prvi = nadimak("x");
    expect(nadimak("x", [prvi])).not.toBe(prvi);
  });
});
