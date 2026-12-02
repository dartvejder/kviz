import { describe, expect, it } from "vitest";
import { NE_ZNAM, bodujPitanje, novoStanje, primeniDupli, zapamtiOdgovore, type Igrac } from "../src/igra";

describe("Ne znam", () => {
  it("donosi 0 poena (i sa Duplim), dok netačan odgovor nosi minus", () => {
    const d = bodujPitanje(2, { a: { izbor: NE_ZNAM, vreme: 1000 }, b: { izbor: 1, vreme: 2000 }, c: { izbor: 2, vreme: 3000 } });
    expect(d.a).toBe(0);
    expect(d.b).toBeLessThan(0);
    expect(d.c).toBeGreaterThan(0);
    expect(primeniDupli(d, { a: true }).a).toBe(0);
  });

  it("u istoriji je kao bez odgovora", () => {
    const s = novoStanje("ABCDEF", "a", 0);
    s.igraci = [{ id: "a", ime: "a", avatar: "🙂", spreman: true, uIgri: true, poeni: 0, tacnih: 0 } satisfies Igrac];
    s.odgovori = { a: { izbor: NE_ZNAM, vreme: 500 } };
    zapamtiOdgovore(s);
    expect(s.istorija!.a[0]).toBeNull();
  });
});
