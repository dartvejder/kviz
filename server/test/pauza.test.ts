import { describe, expect, it } from "vitest";
import { nastavi, novoStanje, pauziraj, type Igrac } from "../src/igra";

const igrac = (id: string): Igrac => ({ id, ime: id, avatar: "🙂", spreman: true, uIgri: true, poeni: 0, tacnih: 0 });

function solo() {
  const s = novoStanje("ABCDEF", "a", 0);
  s.igraci = [igrac("a")];
  s.faza = "pitanje";
  s.pocetakPitanja = 1_000;
  s.krajPitanja = 21_000;
  return s;
}

describe("pauza kad igra sam", () => {
  it("sat stoji dok je aplikacija u pozadini, pa pitanje dobija preostalo vreme", () => {
    const s = solo();
    expect(pauziraj(s, 8_000)).toBe(true);
    expect(pauziraj(s, 9_000)).toBe(false);
    expect(nastavi(s, 68_000)).toBe(true);
    expect(s.krajPitanja - 68_000).toBe(13_000);
    expect(s.pocetakPitanja).toBe(61_000);
    expect(s.pauzaOd).toBe(0);
    expect(nastavi(s, 70_000)).toBe(false);
  });

  it("dnevni izazov, brza igra, senka i sobe sa više igrača se ne pauziraju", () => {
    const izazov = { ...solo(), izazov: "2026-12-01" };
    const brza = { ...solo(), nasumicna: true };
    const vise = solo();
    vise.igraci.push(igrac("b"));
    const cekaonica = { ...solo(), faza: "cekaonica" as const };
    for (const s of [izazov, brza, vise, cekaonica]) expect(pauziraj(s, 5_000)).toBe(false);
  });
});
