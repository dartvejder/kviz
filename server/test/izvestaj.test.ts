import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { describe, expect, it } from "vitest";
import { napraviIzvestaj, partijaRec, periodi, ponoc, promena, sastaviMejl, vrsteZaDanas } from "../src/izvestaj";

/** Mala zamena za D1 nad SQLite-om u memoriji (samo ono što izveštaj koristi). */
function laznaBaza() {
  const db = new DatabaseSync(":memory:");
  db.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));
  const prep = (sql: string, args: unknown[] = []): { bind: (...a: unknown[]) => unknown; all: () => Promise<{ results: unknown[] }> } => ({
    bind: (...a: unknown[]) => prep(sql, a),
    all: async () => {
      const st = db.prepare(sql);
      // Upisi (INSERT ... ) nemaju kolone: izvrši ih umesto čitanja.
      if (st.columns().length === 0) {
        st.run(...(args as never[]));
        return { results: [] };
      }
      return { results: st.all(...(args as never[])) };
    },
  });
  const d1 = {
    prepare: (sql: string) => prep(sql),
    batch: async (upiti: ReturnType<typeof prep>[]) => Promise.all(upiti.map((u) => u.all())),
  };
  return { db, d1: d1 as unknown as D1Database };
}

// Ponedeljak 1. 3. 2027. u 8:00 u Beogradu (7:00 UTC): idu sva tri izveštaja.
const SAD = Date.UTC(2027, 2, 1, 7, 0);

describe("periodi izveštaja", () => {
  it("dnevni je juče, nedeljni prošla nedelja, mesečni prošli mesec", () => {
    expect(periodi("dnevni", SAD)).toEqual({ sada: { od: "2027-02-28", do: "2027-03-01" }, pre: { od: "2027-02-27", do: "2027-02-28" } });
    expect(periodi("nedeljni", SAD)).toEqual({ sada: { od: "2027-02-22", do: "2027-03-01" }, pre: { od: "2027-02-15", do: "2027-02-22" } });
    expect(periodi("mesecni", SAD)).toEqual({ sada: { od: "2027-02-01", do: "2027-03-01" }, pre: { od: "2027-01-01", do: "2027-02-01" } });
    expect(periodi("mesecni", Date.UTC(2027, 0, 1, 7)).sada).toEqual({ od: "2026-12-01", do: "2027-01-01" });
  });

  it("koje vrste idu kog dana", () => {
    expect(vrsteZaDanas(SAD)).toEqual(["dnevni", "nedeljni", "mesecni"]);
    expect(vrsteZaDanas(Date.UTC(2026, 11, 2, 7))).toEqual(["dnevni"]); // sreda
    expect(vrsteZaDanas(Date.UTC(2026, 10, 30, 7))).toEqual(["dnevni", "nedeljni"]); // ponedeljak
  });

  it("ponoć po beogradskom vremenu, zimi i leti", () => {
    expect(ponoc("2026-11-29")).toBe(Date.UTC(2026, 10, 28, 23));
    expect(ponoc("2026-07-01")).toBe(Date.UTC(2026, 5, 30, 22));
  });

  it("promena i reči", () => {
    expect(promena(12, 10)).toBe("+2 (+20%)");
    expect(promena(5, 10)).toBe("−5 (−50%)");
    expect(promena(3, 0)).toBe("+3");
    expect(promena(4, 4)).toBe("isto");
    expect([1, 2, 5, 12, 22].map(partijaRec)).toEqual(["1 partija", "2 partije", "5 partija", "12 partija", "22 partije"]);
  });
});

describe("sadržaj izveštaja", () => {
  it("broji igrače, partije, izazov i ne računa robote", async () => {
    const { db, d1 } = laznaBaza();
    const juce = Date.UTC(2027, 1, 28, 18); // 28. 2. u 19:00 Beograd
    const ins = (sql: string, ...a: unknown[]) => db.prepare(sql).run(...(a as never[]));
    for (const [id, ime, kad] of [["a", "Ana", juce], ["b", "Boban", juce - 40 * 86400000], ["r", "Robot", juce], ["c", "Ceca", juce]] as const) {
      ins("INSERT INTO igraci (id, token_hash, ime, avatar, napravljen) VALUES (?, 'h', ?, '🦊', ?)", id, ime, kad);
    }
    ins("INSERT INTO roboti (igrac_id, vreme) VALUES ('r', 0)");
    // Zajednička partija a+b, brza igra a+c, solo b, robot solo.
    ins("INSERT INTO igre (id, soba, pocetak, kraj, broj_pitanja) VALUES ('g1', 'S1', ?, ?, 10)", juce, juce);
    ins("INSERT INTO igre (id, soba, pocetak, kraj, broj_pitanja) VALUES ('g2', 'S2', ?, ?, 5)", juce, juce + 1);
    ins("INSERT INTO igre (id, soba, pocetak, kraj, broj_pitanja) VALUES ('g3', 'S3', ?, ?, 10)", juce, juce + 2);
    ins("INSERT INTO igre (id, soba, pocetak, kraj, broj_pitanja) VALUES ('g4', 'S4', ?, ?, 10)", juce, juce + 3);
    ins("INSERT INTO nasumicne_igre (igra_id) VALUES ('g2')");
    for (const [g, i, p] of [["g1", "a", 50], ["g1", "b", 30], ["g2", "a", 20], ["g2", "c", 25], ["g3", "b", 35], ["g4", "r", 99]] as const) {
      ins("INSERT INTO rezultati (igra_id, igrac_id, poeni, tacnih, kraj) VALUES (?, ?, ?, 3, ?)", g, i, p, juce);
    }
    // Prekjuče: samo b, pa se b "vratio".
    ins("INSERT INTO rezultati (igra_id, igrac_id, poeni, tacnih, kraj) VALUES ('g0', 'b', 10, 1, ?)", juce - 86400000);
    ins("INSERT INTO izazov (igrac_id, dan, poeni, tacnih, kraj) VALUES ('a', '2027-02-28', 70, 7, ?)", juce);
    ins("INSERT INTO izazov (igrac_id, dan, poeni, tacnih, kraj) VALUES ('c', '2027-02-28', 40, 4, ?)", juce);
    ins("INSERT INTO push_kljucevi (token, igrac_id, platforma, azuriran) VALUES ('t1', 'a', 'android', ?)", juce);
    ins("INSERT INTO push_kljucevi (token, igrac_id, platforma, azuriran) VALUES ('t2', 'b', 'ios', ?)", juce);
    ins("INSERT INTO veze_naloga (provajder, sub, igrac_id, povezan) VALUES ('google', 's1', 'a', ?)", juce);
    ins("INSERT INTO prijave (pitanje_id, igrac_id, razlog, napomena, vreme) VALUES (5, 'a', 'netacno', '', ?)", juce);
    ins("INSERT INTO statistika (igrac_id, oblast, tacnih, ukupno) VALUES ('a', 'Istorija', 5, 8)");

    const iz = await napraviIzvestaj({ DB: d1 }, "dnevni", SAD);
    expect(iz.sada).toEqual({
      aktivnih: 3, novih: 2, novihIgralo: 2, partija: 3, zajedno: 2, solo: 1, nasumicnih: 1, ucesca: 5, pitanja: 40, izazovUcesca: 2,
    });
    expect(iz.pre.aktivnih).toBe(1);
    expect(iz.detalji.vratilo).toEqual({ bilo: 1, vratilo: 1 });
    expect(iz.detalji.top[0]).toEqual({ ime: "Ana", poeni: 70, partija: 2 });
    expect(iz.detalji.izazov.najbolji).toEqual({ ime: "Ana", poeni: 70 });
    expect(iz.detalji.platforme).toEqual([
      { platforma: "android", aktivnih: 1, uredjaja: 1 },
      { platforma: "ios", aktivnih: 1, uredjaja: 1 },
    ]);
    expect(iz.detalji.raspored).toEqual([{ kljuc: "19", partija: 3, aktivnih: 3 }]);
    expect(iz.detalji.moderacija.pitanja).toBe(1);
    expect(iz.detalji.ukupnoIgraca).toBe(3);

    const mejl = sastaviMejl(iz);
    expect(mejl.naslov).toBe("Kviz: dnevna statistika (ned, 28. 2. 2027.)");
    expect(mejl.html).toContain("Ana");
    expect(mejl.tekst).toContain("Aktivnih igrača: 3 (+2 (+200%))");

    const ned = await napraviIzvestaj({ DB: d1 }, "nedeljni", SAD);
    expect(ned.detalji.raspored).toEqual([
      { kljuc: "2027-02-27", partija: 1, aktivnih: 1 },
      { kljuc: "2027-02-28", partija: 3, aktivnih: 3 },
    ]);
    const mes = await napraviIzvestaj({ DB: d1 }, "mesecni", SAD);
    expect(mes.detalji.oblasti).toEqual([{ oblast: "Istorija", ukupno: 8, tacnih: 5 }]);
    expect(sastaviMejl(mes).naslov).toBe("Kviz: mesečna statistika (februar 2027.)");
  });
});

describe("rast i zadržavanje", () => {
  it("broji događaje, otvaranja i D1/D7 zadržavanje (bez robota)", async () => {
    const { db, d1 } = laznaBaza();
    const ins = (sql: string, ...a: unknown[]) => db.prepare(sql).run(...(a as never[]));
    const dan = (d: string) => ponoc(d) + 10 * 3600000; // 10:00 Beograd tog dana
    // Napravljeni 27. 2. (D1 kohorta za izveštaj o 28. 2.) i 21. 2. (D7 kohorta).
    for (const [id, kad] of [["n1", dan("2027-02-27")], ["n2", dan("2027-02-27")], ["n3", dan("2027-02-27")], ["s1", dan("2027-02-21")], ["r", dan("2027-02-27")]] as const) {
      ins("INSERT INTO igraci (id, token_hash, ime, avatar, napravljen) VALUES (?, 'h', ?, '🦊', ?)", id, id, kad);
    }
    ins("INSERT INTO roboti (igrac_id, vreme) VALUES ('r', 0)");
    // n1 samo otvorio aplikaciju 28. 2., n2 odigrao partiju 28. 2., n3 nije se vratio; s1 se vratio posle 7 dana.
    ins("UPDATE igraci SET zemlja = 'RS' WHERE id IN ('n1', 'n2')");
    ins("UPDATE igraci SET zemlja = 'DE' WHERE id = 'n3'");
    ins("INSERT INTO aktivnost (igrac_id, dan, platforma, zemlja) VALUES ('n1', '2027-02-28', 'android', 'RS')");
    ins("INSERT INTO aktivnost (igrac_id, dan, platforma) VALUES ('s1', '2027-02-28', 'ios')");
    ins("INSERT INTO aktivnost (igrac_id, dan, platforma) VALUES ('r', '2027-02-28', 'android')");
    ins("INSERT INTO rezultati (igra_id, igrac_id, poeni, tacnih, kraj) VALUES ('g', 'n2', 10, 1, ?)", dan("2027-02-28"));
    const { upisiAnalitike } = await import("../src/analitika");
    const telo = { platforma: "android", dogadjaji: ["prvo_pokretanje", "deljenje_soba", "nepoznat", 5], dnevno: true };
    for (const u of upisiAnalitike(d1, telo, "n3", dan("2027-02-28"), "DE")) await (u as unknown as { all: () => Promise<unknown> }).all();
    ins("INSERT INTO dogadjaji (dan, ime, platforma, broj) VALUES ('2027-02-28', 'poseta_i', '', 4)");

    const iz = await napraviIzvestaj({ DB: d1 }, "dnevni", SAD);
    expect(iz.rast.otvorili).toBe(3); // n1, s1, n3 (robot ne)
    expect(iz.rast.dogadjaji).toEqual({ prvo_pokretanje: 1, deljenje_soba: 1, poseta_i: 4 });
    expect(iz.rast.zadrzavanje).toEqual([
      { k: 1, novih: 3, vratilo: 3 },
      { k: 7, novih: 1, vratilo: 1 },
      { k: 30, novih: 0, vratilo: 0 },
    ]);
    // 27. 2. su napravljeni (prethodni dan), pa u izveštaju o 28. 2. nisu "novi"; aktivni: n1 RS, n3 DE, s1 bez zemlje.
    expect(iz.rast.zemlje).toEqual([
      { zemlja: "", novih: 0, aktivnih: 1 },
      { zemlja: "DE", novih: 0, aktivnih: 1 },
      { zemlja: "RS", novih: 0, aktivnih: 1 },
    ]);
    expect(iz.rastPre.zemlje).toEqual([
      { zemlja: "RS", novih: 2, aktivnih: 0 },
      { zemlja: "DE", novih: 1, aktivnih: 0 },
    ]);
    const mejl = sastaviMejl(iz);
    expect(mejl.tekst).toContain("Vratilo se sutradan (D1): 3 od 3 (100%)");
    expect(mejl.tekst).toContain("ZEMLJE");
    expect(mejl.tekst).toContain("Otvorenih linkova u pregledaču: 4");
  });

  it("aplikacija ne može da upiše nepoznat događaj, a dan aktivnosti samo sa nalogom", async () => {
    const { upisiAnalitike } = await import("../src/analitika");
    const { d1 } = laznaBaza();
    expect(upisiAnalitike(d1, { dogadjaji: ["x", "uvod_zavrsen"], dnevno: true }, null)).toHaveLength(1);
    expect(upisiAnalitike(d1, { dogadjaji: "uvod_zavrsen" }, "a")).toHaveLength(0);
    expect(upisiAnalitike(d1, { dogadjaji: Array(20).fill("uvod_zavrsen") }, null)).toHaveLength(10);
  });
});

describe("zemlje", () => {
  it("ime zemlje ili kod", async () => {
    const { imeZemlje } = await import("../src/izvestaj");
    expect(imeZemlje("")).toBe("Nepoznato");
    expect(imeZemlje("RS")).toMatch(/RS/);
  });
});

describe("mejl", () => {
  it("MIME sa UTF-8 naslovom i oba dela", async () => {
    const { mime } = await import("../src/izvestaj");
    const m = mime("kviz@dartchat.trade", "x@example.com", "Kviz: mesečna statistika", "čćž", "<b>čćž</b>", Date.UTC(2027, 2, 1, 7));
    expect(m).toContain("Subject: =?UTF-8?B?");
    expect(m).toContain("Content-Type: text/html; charset=UTF-8");
    const delovi = m.split("\r\n\r\n");
    expect(new TextDecoder().decode(Uint8Array.from(atob(delovi[2].split("\r\n")[0]), (c) => c.charCodeAt(0)))).toBe("čćž");
  });
});

describe("novo ime i avatar", () => {
  it("broji ko je potvrdio ime i ima novu sliku, i nabraja ih za period (bez robota)", async () => {
    const { db, d1 } = laznaBaza();
    const ins = (sql: string, ...a: unknown[]) => db.prepare(sql).run(...(a as never[]));
    const juce = ponoc("2027-02-28") + 11 * 3600000 + 42 * 60000; // 28. 2. u 11:42 Beograd
    for (const [id, ime, avatar, kad] of [
      ["a", "Dart", "dinosaurus.6", juce - 50 * 86400000],
      ["b", "Aca", "🦊", juce - 50 * 86400000],
      ["c", "Ceca", "🦉", juce - 50 * 86400000],
      ["n", "Hitri Svitac", "lisica.0", juce],
      ["r", "Robot", "lisica.1", juce],
    ] as const) {
      ins("INSERT INTO igraci (id, token_hash, ime, avatar, napravljen) VALUES (?, 'h', ?, ?, ?)", id, ime, avatar, kad);
    }
    ins("UPDATE igraci SET zemlja = 'US' WHERE id = 'n'");
    ins("INSERT INTO roboti (igrac_id, vreme) VALUES ('r', 0)");
    for (const [id, kad] of [["a", juce], ["b", juce - 3 * 86400000], ["n", juce], ["r", juce]] as const) {
      ins("INSERT INTO imena (igrac_id, pravila, potvrdjeno, promena) VALUES (?, 1, ?, 0)", id, kad);
    }
    ins("INSERT INTO rezultati (igra_id, igrac_id, poeni, tacnih, kraj, platforma, build) VALUES ('g', 'a', 10, 1, ?, 'android', 2188)", juce);

    const iz = await napraviIzvestaj({ DB: d1 }, "dnevni", SAD);
    expect([iz.imena.ukupno, iz.imena.imena, iz.imena.slika]).toEqual([4, 3, 2]);
    expect(iz.imena.lista.map((x) => [x.ime, x.verzija])).toEqual([["Dart", "android 2188"], ["Hitri Svitac", null]]);
    const t = sastaviMejl(iz).tekst;
    expect(t).toContain("Novo ime (potvrdili javno ime): 3 od 4");
    expect(t).toContain("Nova slika (nacrtani avatar): 2 od 4");
    expect(t).toContain("Dart: dinosaurus, 28. 2. 11:42");
    expect(t).toContain("Android 2188");
    expect(t).toContain("Hitri Svitac (novi nalog): lisica");
    expect(t).not.toContain("Robot");
  });
});
