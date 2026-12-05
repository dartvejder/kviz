import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { describe, expect, it } from "vitest";
import { napraviIzvestaj, partijaRec, periodi, ponoc, promena, sastaviMejl, vrsteZaDanas } from "../src/izvestaj";

/** Mala zamena za D1 nad SQLite-om u memoriji (samo ono što izveštaj koristi). */
function laznaBaza() {
  const db = new DatabaseSync(":memory:");
  db.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));
  const prep = (sql: string, args: unknown[] = []) => ({
    bind: (...a: unknown[]) => prep(sql, a),
    all: async () => ({ results: db.prepare(sql).all(...(args as never[])) }),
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
