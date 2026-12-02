import { describe, expect, it } from "vitest";
import { RAZMAK_ULASKA, komeJavitiUlazak, listaIdova, pushUlaska } from "../src/prisustvo";

describe("push kad prijatelj uđe u Kviz", () => {
  const sad = 10 * RAZMAK_ULASKA;
  it("samo onima sa liste kojima je u krugu, ne sebi", () => {
    const krug = new Set(["admin"]);
    expect(komeJavitiUlazak("f", ["admin", "drugi"], (ko) => krug.has(ko), () => undefined, sad)).toEqual(["admin"]);
    expect(komeJavitiUlazak("admin", ["admin"], () => true, () => undefined, sad)).toEqual([]);
  });

  it("najviše jednom u 3 sata po prijatelju", () => {
    expect(komeJavitiUlazak("f", ["admin"], () => true, () => sad - RAZMAK_ULASKA + 1, sad)).toEqual([]);
    expect(komeJavitiUlazak("f", ["admin"], () => true, () => sad - RAZMAK_ULASKA, sad)).toEqual(["admin"]);
  });

  it("poruka otvara Prijatelje i zamenjuje staru za istog prijatelja", () => {
    const p = pushUlaska({ id: "f", ime: "Marko", avatar: "🦊" });
    expect(p.naslov).toBe("🦊 Marko je u Kvizu");
    expect(p.podaci.tip).toBe("prijatelj");
    expect(p.tag).toBe("usao-f");
  });

  it("lista naloga iz podešavanja", () => {
    expect(listaIdova(" a, b ,,")).toEqual(["a", "b"]);
    expect(listaIdova(undefined)).toEqual([]);
  });
});
