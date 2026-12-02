import { describe, expect, it } from "vitest";
import { moderatorKljucOk, mojePrijave, type RedPrijave } from "../src/prijave";

const red = (x: Partial<RedPrijave>): RedPrijave => ({
  vrsta: "pitanje",
  cilj: "1",
  razlog: "netacan",
  napomena: "",
  vreme: 100,
  naslov: "Koji je glavni grad Srbije?",
  stanje: null,
  komentar: null,
  tekst: null,
  odluka_vreme: null,
  ...x,
});

describe("moje prijave", () => {
  it("bez odluke je na čekanju", () => {
    const [p] = mojePrijave([red({})]);
    expect(p.stanje).toBe("ceka");
    expect(p.komentar).toBe("");
    expect(p.odluka_vreme).toBeUndefined();
  });

  it("prikazuje odluku i komentar moderatora", () => {
    const [p] = mojePrijave([red({ stanje: 1, komentar: "Ispravljeno, hvala!", odluka_vreme: 200 })]);
    expect(p).toMatchObject({ stanje: "prihvacena", komentar: "Ispravljeno, hvala!", odluka_vreme: 200 });
    expect(mojePrijave([red({ stanje: 2, komentar: "Odgovor je tačan.", odluka_vreme: 200 })])[0].stanje).toBe("odbijena");
  });

  it("nova prijava posle odluke je opet na čekanju", () => {
    const [p] = mojePrijave([red({ vreme: 300, stanje: 2, komentar: "staro", odluka_vreme: 200 })]);
    expect(p.stanje).toBe("ceka");
    expect(p.komentar).toBe("");
  });

  it("izmenjeno pitanje pokazuje sačuvani stari tekst", () => {
    expect(mojePrijave([red({ naslov: null, tekst: "Staro pitanje?", stanje: 1, odluka_vreme: 200 })])[0].naslov).toBe(
      "Staro pitanje?",
    );
    expect(mojePrijave([red({ naslov: null })])[0].naslov).toBe("Pitanje je u međuvremenu izmenjeno");
  });

  it("prijava igrača nosi ime i avatar, najnovije prvo", () => {
    const l = mojePrijave([
      red({ vreme: 100 }),
      red({ vrsta: "igrac", cilj: "x", razlog: "ime", naslov: "Pera", avatar: "🦊", vreme: 150 }),
    ]);
    expect(l[0]).toMatchObject({ vrsta: "igrac", naslov: "Pera", avatar: "🦊" });
    expect(l[1].vrsta).toBe("pitanje");
  });
});

describe("ključ moderatora", () => {
  const tajna = "a".repeat(40);
  it("prolazi samo tačan ključ", () => {
    expect(moderatorKljucOk(tajna, tajna)).toBe(true);
    expect(moderatorKljucOk("a".repeat(39) + "b", tajna)).toBe(false);
    expect(moderatorKljucOk(null, tajna)).toBe(false);
    expect(moderatorKljucOk("", tajna)).toBe(false);
  });
  it("bez tajne ili sa kratkom tajnom je isključen", () => {
    expect(moderatorKljucOk("", undefined)).toBe(false);
    expect(moderatorKljucOk("x", "")).toBe(false);
    expect(moderatorKljucOk("kratko", "kratko")).toBe(false);
  });
});
