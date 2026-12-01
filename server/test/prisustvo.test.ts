import { describe, expect, it } from "vitest";
import { jedinstveni, podeliPrisutne, porukaTrazi, type Prisutan } from "../src/prisustvo";

const p = (id: string, dostupan: boolean, ime = `Ime ${id}`): Prisutan => ({
  id,
  ime,
  avatar: "🦊",
  nadimak: `Nadimak ${id}`,
  dostupan,
});

describe("prisustvo", () => {
  it("isti igrač na dva uređaja se broji jednom i dostupan je ako je bilo gde dostupan", () => {
    const r = jedinstveni([p("a", false), p("b", true), p("a", true)]);
    expect(r.map((x) => x.id).sort()).toEqual(["a", "b"]);
    expect(r.find((x) => x.id === "a")!.dostupan).toBe(true);
  });

  it("prijatelji sa imenom, nepoznati samo ako su dostupni i bez id-ja i imena", () => {
    const r = podeliPrisutne(
      [p("f", false, "Zoran"), p("g", true, "Ana"), p("x", true), p("y", false), p("z", true)],
      new Set(["f", "g"]),
      new Set(["z"]),
    );
    expect(r.prijatelji.map((x) => x.ime)).toEqual(["Ana", "Zoran"]);
    expect(r.ostali).toEqual([{ avatar: "🦊", nadimak: "Nadimak x" }]);
    expect(JSON.stringify(r.ostali)).not.toContain("Ime");
    expect(r.skriveni).toBe(1);
  });

  it("traži partiju šalje preostalo vreme, ne sat servera", () => {
    const m = porukaTrazi({ id: "a", k: "k1", avatar: "🦁", nadimak: "Hrabri Lav", do: 20_000 }, 12_000);
    expect(m).toEqual({ t: "trazi", k: "k1", avatar: "🦁", nadimak: "Hrabri Lav", za: 8_000 });
    expect(porukaTrazi({ id: "a", k: "k2", avatar: "", nadimak: "", do: 1 }, 5).za).toBe(0);
  });
});
