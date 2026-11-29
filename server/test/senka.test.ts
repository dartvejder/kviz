import { describe, expect, it } from "vitest";
import { napraviPitanje, odgovorSenke, originalniOdgovor, seme } from "../src/igra";

const red = { id: 1, oblast: "Istorija", tekst: "?", tacan: "A", netacan1: "B", netacan2: "C", netacan3: "D" };
const poredak = ["A", "B", "C", "D"];

describe("senka", () => {
  it("isti tekst odgovora i kad su odgovori drugačije izmešani", () => {
    const prva = napraviPitanje(red, seme("prva"));
    const druga = napraviPitanje(red, seme("druga"));
    for (let izbor = 0; izbor < 4; izbor++) {
      const original = originalniOdgovor(prva, izbor, poredak);
      const k = odgovorSenke(druga, original, poredak);
      expect(druga.opcije[k!]).toBe(prva.opcije[izbor]);
    }
  });
  it("bez odgovora ostaje bez odgovora", () => {
    const p = napraviPitanje(red, seme("x"));
    expect(originalniOdgovor(p, null, poredak)).toBe(-1);
    expect(odgovorSenke(p, -1, poredak)).toBeNull();
  });
  it("tačan odgovor je original 0", () => {
    const p = napraviPitanje(red, seme("y"));
    expect(originalniOdgovor(p, p.tacan, poredak)).toBe(0);
  });
});
