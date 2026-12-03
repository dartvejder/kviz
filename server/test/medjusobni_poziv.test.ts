import { describe, expect, it } from "vitest";
import { NedavniPozivi, ROK_MEDJUSOBNOG } from "../src/prisustvo";

describe("pozvali su jedno drugo u isto vreme", () => {
  it("drugi poziv vidi raniji: važi soba onoga ko je prvi pozvao", () => {
    const n = new NedavniPozivi();
    n.zapamti("marko", "ana", "AAAAAA", 1000);
    expect(n.obrnut("ana", "marko", "BBBBBB", 1500)).toBe("AAAAAA");
    // Marko nije pozvan od Ane, pa njegov poziv nije "već pozvan".
    expect(n.obrnut("marko", "ana", "AAAAAA", 1500)).toBeNull();
  });
  it("poziv u istu sobu i stari poziv se ne računaju", () => {
    const n = new NedavniPozivi();
    n.zapamti("marko", "ana", "AAAAAA", 1000);
    expect(n.obrnut("ana", "marko", "AAAAAA", 1500)).toBeNull();
    expect(n.obrnut("ana", "marko", "BBBBBB", 1000 + ROK_MEDJUSOBNOG + 1)).toBeNull();
  });
});
