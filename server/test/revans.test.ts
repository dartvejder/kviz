import { describe, expect, it } from "vitest";
import { imaGlasanje, moderatorRevansa, novoStanje, stanjeGlasanja, type Igrac, type Stanje } from "../src/igra";

const igrac = (id: string, senka = false): Igrac => ({
  id,
  ime: id,
  avatar: "🦊",
  spreman: false,
  uIgri: true,
  poeni: 0,
  tacnih: 0,
  ...(senka ? { senka: true } : {}),
});

function soba(ids: string[]): Stanje {
  const s = novoStanje("ABCDEF", ids[0], 0);
  s.faza = "kraj";
  s.igraci = ids.map((id) => igrac(id));
  return s;
}

describe("glasanje za revanš", () => {
  it("postoji samo na kraju partije sa bar dva čoveka", () => {
    expect(imaGlasanje(soba(["a", "b"]))).toBe(true);
    expect(imaGlasanje(soba(["a"]))).toBe(false);
    const s = soba(["a", "b"]);
    s.faza = "cekaonica";
    expect(imaGlasanje(s)).toBe(false);
    const izazov = soba(["a", "b"]);
    izazov.izazov = "2026-12-05";
    expect(imaGlasanje(izazov)).toBe(false);
    const senka = soba(["a"]);
    senka.igraci.push(igrac("senka", true));
    expect(imaGlasanje(senka)).toBe(false);
  });

  it("troje ne čeka četvrtog koji je izašao", () => {
    const s = soba(["a", "b", "c", "d"]);
    s.glasovi = { a: true, b: true, c: true };
    const povezan = (id: string) => id !== "d";
    expect(stanjeGlasanja(s, povezan)).toEqual({ za: ["a", "b", "c"], sviZa: true });
    // Dok je d tu i nije se izjasnio, čeka se (ili moderator kreće sa onima koji su za).
    expect(stanjeGlasanja(s, () => true).sviZa).toBe(false);
  });

  it("ko kaže ne, nije za; sam igrač nije revanš", () => {
    const s = soba(["a", "b", "c"]);
    s.glasovi = { a: true, b: false, c: true };
    expect(stanjeGlasanja(s, () => true)).toEqual({ za: ["a", "c"], sviZa: false });
    s.glasovi = { a: true, b: false };
    expect(stanjeGlasanja(s, (id) => id !== "c").sviZa).toBe(false);
  });

  it("moderator nove sobe je neko ko je za", () => {
    const s = soba(["a", "b", "c"]);
    expect(moderatorRevansa(s, ["a", "c"])).toBe("a");
    expect(moderatorRevansa(s, ["b", "c"])).toBe("b");
    expect(moderatorRevansa(s, [])).toBe("a");
  });
});
