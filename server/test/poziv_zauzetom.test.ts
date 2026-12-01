import { describe, expect, it } from "vitest";
import {
  ishodPoziva,
  jedinstveni,
  naCekanje,
  NAJVISE_NA_CEKANJU,
  podeliPrisutne,
  slobodanZaBrzu,
  stanjeIz,
  type Prisutan,
} from "../src/prisustvo";
import { dodajPozvane, noviSlot, novoStanje, pregledSobe } from "../src/igra";
import { akuzativ, komeDativ, nabroj, stranicaPozivnice } from "../src/pozivnica";

const p = (id: string, stanje?: Prisutan["stanje"], dostupan = true): Prisutan => ({
  id,
  ime: `Ime ${id}`,
  avatar: "🦊",
  nadimak: `Nadimak ${id}`,
  dostupan,
  stanje,
});

describe("stanje igrača u aplikaciji", () => {
  it("stara aplikacija bez stanja je na početnom ekranu", () => {
    expect(stanjeIz(undefined)).toBe("pocetna");
    expect(stanjeIz("igra")).toBe("igra");
    expect(stanjeIz("<b>")).toBe("pocetna");
  });
  it("partija na bilo kom uređaju znači u partiji, inače početni ekran ima prednost", () => {
    expect(jedinstveni([p("a", "pocetna"), p("a", "igra")])[0].stanje).toBe("igra");
    expect(jedinstveni([p("a", "drugo"), p("a", "pocetna")])[0].stanje).toBe("pocetna");
    expect(jedinstveni([p("a", "drugo"), p("a", "drugo")])[0].stanje).toBe("drugo");
  });
  it("traži partiju dobija samo ko je na početnom ekranu i dostupan", () => {
    expect(slobodanZaBrzu(p("a"))).toBe(true);
    expect(slobodanZaBrzu(p("a", "igra"))).toBe(false);
    expect(slobodanZaBrzu(p("a", "drugo"))).toBe(false);
    expect(slobodanZaBrzu(p("a", "pocetna", false))).toBe(false);
  });
  it("prijatelji se vide sa stanjem, nepoznati samo sa početnog ekrana", () => {
    const r = podeliPrisutne([p("f", "igra"), p("x", "drugo"), p("y", "pocetna")], new Set(["f"]), new Set());
    expect(r.prijatelji).toEqual([{ id: "f", ime: "Ime f", avatar: "🦊", stanje: "igra" }]);
    expect(r.ostali.map((o) => o.nadimak)).toEqual(["Nadimak y"]);
    expect(r.skriveni).toBe(1);
  });
});

describe("poziv zauzetom prijatelju", () => {
  it("bez veze push, svi uređaji u partiji čekaju, inače stiže odmah", () => {
    expect(ishodPoziva([])).toBe("push");
    expect(ishodPoziva([{ stanje: "igra" }])).toBe("ceka");
    expect(ishodPoziva([{ stanje: "igra" }, { stanje: "drugo" }])).toBe("stiglo");
    expect(ishodPoziva([{}])).toBe("stiglo");
    expect(ishodPoziva([{ stari: true }])).toBe("push");
  });
  it("na čekanju: isti kod zamenjuje stari, najviše nekoliko", () => {
    let l = naCekanje(undefined, { kod: "AAAAAA", ime: "A", avatar: "🦊", vreme: 1 });
    l = naCekanje(l, { kod: "AAAAAA", ime: "A", avatar: "🦊", vreme: 2 });
    expect(l).toHaveLength(1);
    expect(l[0].vreme).toBe(2);
    for (let i = 0; i < 10; i++) l = naCekanje(l, { kod: `B${i}`, ime: "B", avatar: "🐼", vreme: i });
    expect(l).toHaveLength(NAJVISE_NA_CEKANJU);
    expect(JSON.stringify({ ...p("a"), cekaju: l }).length).toBeLessThan(2048);
  });
  it("pozvani: novi poziv zamenjuje stari, ko je već u sobi se ne dodaje", () => {
    const s = novoStanje("K7QX2M", "a", 0);
    s.igraci = [{ id: "a", ime: "Ana", avatar: "🦊", spreman: true, uIgri: false, poeni: 0, tacnih: 0 }];
    dodajPozvane(s, [
      { id: "b", ime: "Bojan", avatar: "🐼", stanje: "ceka", vreme: 1 },
      { id: "a", ime: "Ana", avatar: "🦊", stanje: "stiglo", vreme: 1 },
    ]);
    dodajPozvane(s, [{ id: "b", ime: "Bojan", avatar: "🐼", stanje: "stiglo", vreme: 2 }]);
    expect(s.pozvani).toEqual([{ id: "b", ime: "Bojan", avatar: "🐼", stanje: "stiglo", vreme: 2 }]);
  });
});

describe("kratak link pozivnice", () => {
  it("svaki igrač u sobi dobija svoje slovo", () => {
    expect(noviSlot([])).toBe("A");
    expect(noviSlot([{ s: "A" }, { s: "C" }])).toBe("B");
    expect(noviSlot([{}, { s: "A" }])).toBe("B");
  });
  it("pregled sobe kaže ko je podelio link i ko čeka", () => {
    const s = novoStanje("K7QX2M", "a", 0);
    s.igraci = [
      { id: "a", s: "A", ime: "Marko", avatar: "🦊", spreman: true, uIgri: false, poeni: 0, tacnih: 0 },
      { id: "b", s: "B", ime: "Jelena", avatar: "🐼", spreman: true, uIgri: false, poeni: 0, tacnih: 0 },
    ];
    const r = pregledSobe(s, "", 10, "B");
    expect(r.odSlota).toBe("b");
    expect(r.ceka.map((c) => c.ime)).toEqual(["Marko", "Jelena"]);
    expect(pregledSobe(s, "", 10, "Z").odSlota).toBeNull();
    s.nasumicna = true;
    expect(pregledSobe(s, "", 10, "B")).toMatchObject({ odSlota: null, ceka: [] });
  });
  it("stranica: ko zove, ko čeka, intent sa slovom", async () => {
    const t = await stranicaPozivnice("/i/k7qx2m/b", "", {
      od: { ime: "Marko", avatar: "🦊" },
      ceka: [
        { ime: "Marko", avatar: "🦊" },
        { ime: "Jelena", avatar: "🐼" },
      ],
      faza: "cekaonica",
    })!.text();
    expect(t).toContain("Marko te zove na kviz!");
    expect(t).toContain("Marko i Jelena čekaju u sobi");
    expect(t).toContain("intent://kviz.dartchat.trade/i/K7QX2M/B#Intent");
    expect(t).toContain("Pošalji Marku svoj Gmail");
    expect(t).toContain("https://testflight.apple.com/join/wsu5cUPK");
  });
  it("ime iz sobe se ne izvršava kao HTML", async () => {
    const t = await stranicaPozivnice("/i/K7QX2M", "", { od: { ime: "<script>x</script>", avatar: "🦊" }, faza: "cekaonica" })!.text();
    expect(t).not.toContain("<script>x");
    expect(t).toContain("&lt;script&gt;");
  });
  it("partija počela: dodavanje za prijatelja; soba istekla: istekao poziv", async () => {
    const t = await stranicaPozivnice("/i/K7QX2M", "", { od: { ime: "Marko", avatar: "🦊" }, faza: "kraj", licniOd: "ABCD2345" })!.text();
    expect(t).toContain("Ova partija je završena");
    expect(t).toContain("Dodaj Marka za prijatelja");
    expect(t).toContain("intent://kviz.dartchat.trade/p/ABCD2345");
    expect(await stranicaPozivnice("/i/K7QX2M", "", { faza: null })!.text()).toContain("Ovaj poziv je istekao");
  });
  it("posle javnog izdanja samo preuzimanje, bez koraka za testere", async () => {
    const t = await stranicaPozivnice("/i/K7QX2M", "", { faza: "cekaonica" }, true)!.text();
    expect(t).not.toContain("apps/testing");
    expect(t).toContain("Preuzmi sa Google Play-a");
  });
  it("loše slovo nije stranica", () => {
    expect(stranicaPozivnice("/i/K7QX2M/1")).toBeNull();
    expect(stranicaPozivnice("/i/K7QX2M/AB")).toBeNull();
  });
  it("padeži imena, a kad nije sigurno, opšti tekst", () => {
    expect(komeDativ("Marko")).toBe("Marku");
    expect(komeDativ("Jelena")).toBe("Jeleni");
    expect(komeDativ("Stefan")).toBe("Stefanu");
    expect(komeDativ("Đole 🦊")).toBe("onome ko te zove");
    expect(akuzativ("Marko")).toBe("Marka");
    expect(akuzativ("Jelena")).toBe("Jelenu");
    expect(akuzativ("Stefan")).toBe("Stefana");
    expect(akuzativ("Mile")).toBeNull();
    expect(nabroj(["A", "B", "C"])).toBe("A, B i C");
  });
});
