import { describe, expect, it } from "vitest";
import { napraviPitanje, odgovorSenke, originalniOdgovor, poeniBezBonusa, porukaDuela, seme } from "../src/igra";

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

describe("duel sa prijateljem", () => {
  it("poeni snimka bez bonusa za brzinu: tačan +3, netačan −1, bez odgovora 0", () => {
    expect(poeniBezBonusa(JSON.stringify([[0, 1200], [2, 3000], [-1, 0], [0, 800]]))).toBe(5);
  });
  it("push izazivaču: pobeda, poraz i nerešeno bez roda", () => {
    const ana = { id: "a", ime: "Ana", avatar: "🐼", poeni: 30 };
    expect(porukaDuela(ana, 24, 7).naslov).toBe("Poraz u duelu");
    expect(porukaDuela(ana, 24, 7).tekst).toBe("🐼 Ana 30 : 24 ti. Vreme je za revanš?");
    expect(porukaDuela({ ...ana, poeni: 20 }, 24, 7).naslov).toBe("Pobeda u duelu! 🏆");
    expect(porukaDuela({ ...ana, poeni: 24 }, 24, 7).naslov).toBe("Nerešen duel");
    expect(porukaDuela(ana, 24, 7).podaci).toEqual({ tip: "dueli", snimak: "7" });
  });
});
