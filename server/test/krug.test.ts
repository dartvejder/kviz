import { describe, expect, it } from "vitest";
import { KRUG, LICNI_REGEX, inicijal, noviLicniKod, par, tekstJutarnje } from "../src/krug";

describe("krug prijatelja", () => {
  it("par je uvek poređan", () => {
    expect(par("b", "a")).toEqual(["a", "b"]);
    expect(par("a", "b")).toEqual(["a", "b"]);
  });

  it("lični kod ima 8 znakova bez O, 0, I, 1", () => {
    for (let i = 0; i < 200; i++) expect(noviLicniKod()).toMatch(LICNI_REGEX);
    expect(LICNI_REGEX.test("ABCDEFG0")).toBe(false);
  });

  it("upit kruga koristi samo numerisani parametar ?1", () => {
    expect(KRUG.replace(/\?1/g, "")).not.toContain("?");
    expect(KRUG).toContain("raskidi");
  });

  it("jutarnja poruka", () => {
    const novi = "Novi izazov te čeka!";
    expect(tekstJutarnje({ mesto: 1, od: 1 }, "12 poena", null).tekst).toBe(`Juče: jedini igrač izazova, 12 poena. ${novi}`);
    expect(tekstJutarnje({ mesto: 1, od: 23 }, "31 poen", { mesto: 1, od: 3, pobednik: "Ja" })).toEqual({
      naslov: "🏆 Pobeda u dnevnom izazovu!",
      tekst: `Juče: 1. mesto od 23, 31 poen. ${novi}`,
    });
    expect(tekstJutarnje({ mesto: 7, od: 23 }, "24 poena", null).tekst).toBe(`Juče: 7. mesto od 23, 24 poena. ${novi}`);
    expect(tekstJutarnje({ mesto: 3, od: 23 }, "28 poena", { mesto: 1, od: 4, pobednik: "Ja" })).toEqual({
      naslov: "🏆 Najbolji među prijateljima!",
      tekst: `Juče: 1. mesto među prijateljima (3. od 23 ukupno), 28 poena. ${novi}`,
    });
    expect(tekstJutarnje({ mesto: 9, od: 23 }, "20 poena", { mesto: 2, od: 4, pobednik: "Dart" }).tekst).toBe(
      `Juče: 2. mesto među prijateljima (9. od 23 ukupno), 20 poena. Pobednik: Dart. ${novi}`,
    );
  });

  it("prvo slovo imena", () => {
    expect(inicijal("marko")).toBe("M.");
    expect(inicijal("  Đorđe")).toBe("Đ.");
    expect(inicijal("😀 Ana")).toBe("😀.");
    expect(inicijal("")).toBe("?.");
  });

  it("partije iz brze igre ne prave prijateljstvo", () => {
    expect(KRUG).toContain("nasumicne_igre");
  });
});
