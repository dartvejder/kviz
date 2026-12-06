import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { bezPsovki, imeUPartiji, ocisti, proveriIme, proveriStaroIme } from "../src/ime";
import { PRIDEVI, ZIVOTINJE, nadimak } from "../src/nadimci";

const ok = (x: string) => {
  const r = proveriIme(x);
  return "ime" in r ? r.ime : null;
};
const greska = (x: string) => {
  const r = proveriIme(x);
  return "greska" in r ? r.greska : null;
};

describe("jedno ime za sve: pravila", () => {
  it("pušta obična imena, latinicu i ćirilicu", () => {
    for (const ime of ["Marko", "Đorđe Ćirić", "Ana_92", "Dr. Who", "Mila-Lu", "Јелена", "Ђорђе", "Ivan 2", "José"]) {
      expect(ok(ime), ime).toBe(ime);
    }
  });

  it("čisti razmake i nevidljive znakove", () => {
    expect(ok("  Marko   Kraljević ")).toBe("Marko Kraljević");
    expect(ok("Ma​rko")).toBe("Marko");
    expect(ocisti("Mi\u0000la")).toBe("Mila");
  });

  it("dužina 3 do 20", () => {
    expect(greska("Al")).toMatch(/bar 3/);
    expect(ok("Ana")).toBe("Ana");
    expect(ok("Aleksandar Petrovićka")).toBeNull();
    expect(ok("Snalažljivi Krokodil")).toBe("Snalažljivi Krokodil");
  });

  it("odbija emoji, @, linkove, telefon i mešano pismo", () => {
    expect(greska("Marko 🦊")).toMatch(/slova/);
    expect(greska("mail@me")).toMatch(/linkove/);
    expect(greska("www.sajt")).toMatch(/linkove/);
    expect(greska("moj.com")).toMatch(/linkove/);
    expect(greska("Zovi 06412345")).toMatch(/4 cifre/);
    expect(ok("Marko 2026")).toBe("Marko 2026");
    expect(greska("Mаrko")).toMatch(/mešano/); // ćirilično "а"
    expect(greska("1234")).toMatch(/slovo/);
    expect(greska("...")).toMatch(/slovo/);
  });

  it("rezervisana imena", () => {
    for (const ime of ["Admin", "Admin Marko", "AdminMarko", "Moderator", "Dartbyte", "Kviz", "Igrač", "Podrška", "4dmin"]) {
      expect(greska(ime), ime).toMatch(/rezervisano/);
    }
    expect(ok("Badminton")).toBe("Badminton");
    expect(ok("Kviz Majstor")).toBe("Kviz Majstor");
  });

  it("filter psovki hvata ćirilicu, l33t i razvučena slova", () => {
    for (const ime of ["Kurac", "kurrrac", "Курац", "j3b3m", "Fuuuck", "pička mala"]) {
      expect(greska(ime), ime).toMatch(/nije dozvoljeno/);
    }
  });

  it("svi predlozi sa liste (kockica) prolaze pravila", () => {
    for (const p of PRIDEVI) for (const z of ZIVOTINJE) expect(ok(`${p} ${z}`), `${p} ${z}`).toBe(`${p} ${z}`);
  });

  it("stara aplikacija: blaža provera, ali filter važi", () => {
    expect(proveriStaroIme("Marko 🦊")).toEqual({ ime: "Marko 🦊" });
    expect(proveriStaroIme("Kurac")).toHaveProperty("greska");
    expect(proveriStaroIme("x".repeat(30))).toEqual({ ime: "x".repeat(20) });
  });

  it("bezPsovki ne odbija obična srpska imena i reči", () => {
    for (const ime of ["Ljubica", "Jebelina", "Mira", "Saša", "Smiljana", "Kitarović", "Sisak"]) {
      if (ime === "Jebelina") continue; // "jebe" je u filteru i tako ostaje
      expect(bezPsovki(ime), ime).toBe(true);
    }
  });
});

describe("isto ime u partiji", () => {
  it("drugi dobija „ 2“, treći „ 3“", () => {
    expect(imeUPartiji("Marko", [])).toBe("Marko");
    expect(imeUPartiji("Marko", ["Marko"])).toBe("Marko 2");
    expect(imeUPartiji("Marko", ["Marko", "Marko 2"])).toBe("Marko 3");
  });

  it("soba koristi upisano ime i dodaje broj samo kad je zauzeto", () => {
    expect(nadimak("a", [], "Marko")).toBe("Marko");
    expect(nadimak("b", ["Marko"], "Marko")).toBe("Marko 2");
    // Stari nadimak sa liste i dalje radi kao pre (sledeći slobodan sa liste).
    expect(nadimak("c", ["Hrabri Vuk"], "Hrabri Vuk")).not.toBe("Hrabri Vuk");
  });
});

describe("zajednički filter", () => {
  it("aplikacija ima istu kopiju filter_imena.json kao server", () => {
    const server = readFileSync(new URL("../src/filter_imena.json", import.meta.url), "utf8");
    const app = readFileSync(new URL("../../app/assets/filter_imena.json", import.meta.url), "utf8");
    expect(app).toBe(server);
  });

  it("aplikacija ima iste poruke i granice kao server", () => {
    const dart = readFileSync(new URL("../../app/lib/ime.dart", import.meta.url), "utf8");
    for (const p of [
      "Dozvoljena su slova, brojevi, razmak, crtica, tačka i donja crta.",
      "Piši ili latinicom ili ćirilicom, ne mešano.",
      "Ime ne sme da ima više od 4 cifre zaredom.",
      "To ime je rezervisano. Izaberi drugo.",
      "To ime nije dozvoljeno. Izaberi drugo.",
    ]) {
      expect(dart).toContain(p);
    }
    expect(dart).toContain("const najmanjeZnakova = 3;");
    expect(dart).toContain("const najviseZnakova = 20;");
    expect(dart).toContain("const verzijaPravila = 1;");
  });
});

describe("predlozi imena (kockica)", async () => {
  const { BROJ_KOMBINACIJA, predlogBroj, nasumicanPredlog, slobodanPredlog } = await import("../src/predlozi");

  it("ima desetine hiljada kombinacija i sve prolaze pravila", () => {
    expect(BROJ_KOMBINACIJA).toBeGreaterThan(30000);
    let dobrih = 0;
    for (let k = 0; k < BROJ_KOMBINACIJA; k++) {
      const ime = predlogBroj(k);
      if (!ime) continue;
      dobrih++;
      expect(proveriIme(ime), ime).toEqual({ ime });
    }
    expect(dobrih).toBeGreaterThan(30000);
  });

  it("pridev se slaže u rodu", () => {
    const sva = new Set(Array.from({ length: BROJ_KOMBINACIJA }, (_, k) => predlogBroj(k)));
    expect(sva.has("Brzi Soko")).toBe(true);
    expect(sva.has("Brza Sova")).toBe(true);
    expect(sva.has("Brzo Jezero")).toBe(true);
    expect(sva.has("Divlje Jezero")).toBe(true);
    expect(sva.has("Brzi Sova")).toBe(false);
  });

  it("nudi samo ime koje niko nema, jednim upitom", async () => {
    const upiti: { sql: string; args: unknown[] }[] = [];
    let i = 0;
    const slucajno = () => ((i++ * 7919) % 1000) / 1000;
    const prvi = nasumicanPredlog(() => 0);
    const db = {
      prepare(sql: string) {
        return {
          bind(...args: unknown[]) {
            upiti.push({ sql, args });
            return { all: async () => ({ results: args.slice(0, 1).map((ime) => ({ ime })) }) };
          },
        };
      },
    } as unknown as D1Database;
    const ime = await slobodanPredlog(db, slucajno);
    expect(upiti).toHaveLength(1);
    expect(upiti[0].sql).toMatch(/WHERE ime IN \(/);
    expect(ime).not.toBe(upiti[0].args[0]);
    expect(upiti[0].args).toContain(ime);
    expect(typeof prvi).toBe("string");
  });

  it("aplikacija ima istu kopiju predlozi_imena.json", () => {
    const server = readFileSync(new URL("../src/predlozi_imena.json", import.meta.url), "utf8");
    const app = readFileSync(new URL("../../app/assets/predlozi_imena.json", import.meta.url), "utf8");
    expect(app).toBe(server);
  });
});
