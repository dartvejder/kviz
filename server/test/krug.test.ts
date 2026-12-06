import { describe, expect, it } from "vitest";
import { cistaOznaka, KRUG, LICNI_REGEX, noviLicniKod, par, tekstJutarnje } from "../src/krug";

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

  it("prijatelj je samo onaj iz tabele prijateljstva (zajednička partija ne pravi prijatelja)", () => {
    expect(KRUG).toContain("prijateljstva");
    expect(KRUG).not.toContain("rezultati");
  });

  it("privatni nadimak: skraćen na 20 znakova, bez kontrolnih znakova", () => {
    expect(cistaOznaka("  Ana \n sestra ")).toBe("Ana sestra");
    expect(cistaOznaka("x".repeat(30))).toBe("x".repeat(20));
    expect(cistaOznaka("")).toBe("");
    expect(cistaOznaka(5)).toBeNull();
  });
});
