import { describe, expect, it } from "vitest";
import { napraviPitanje, novoStanje, seme, type Igrac } from "../src/igra";
import { banka } from "../src/pitanja";
import { uRed } from "../src/banka";
import {
  mesto,
  odgovoriZaIstoriju,
  pitanjaIstorije,
  pitanjaZaIstoriju,
  podaciZaIstoriju,
  ucesnici,
  vrstaPartije,
} from "../src/istorija";

const igrac = (id: string, poeni = 0): Igrac => ({ id, ime: id, avatar: "🙂", spreman: true, uIgri: true, poeni, tacnih: 0 });

function partija() {
  const s = novoStanje("ABCDEF", "a", 0);
  s.pitanja = banka.zapisi.slice(0, 3).map((z, k) => napraviPitanje(uRed(z), seme(`x${k}`)));
  s.igraci = [igrac("a", 6), igrac("b", 2)];
  s.istorija = { a: [s.pitanja[0].tacan, null, (s.pitanja[2].tacan + 1) % 4], b: [null, s.pitanja[1].tacan, null] };
  return s;
}

describe("istorija partija", () => {
  it("vrsta partije", () => {
    const s = partija();
    expect(vrstaPartije(s, 2)).toBe("soba");
    expect(vrstaPartije(s, 1)).toBe("sam");
    s.nasumicna = true;
    expect(vrstaPartije(s, 2)).toBe("brza");
    s.senka = { id: 1, nadimak: "Soko", avatar: "🦅", pitanja: [], odgovori: [], vreme: 15, duel: { igracId: "c", ime: "Ceca", poeni: 9 } };
    expect(vrstaPartije(s, 1)).toBe("duel");
    s.izazov = "2026-12-02";
    expect(vrstaPartije(s, 1)).toBe("izazov");
  });

  it("pitanja i izbori se vraćaju isto kao u partiji", () => {
    const s = partija();
    const zapis = JSON.stringify(pitanjaZaIstoriju(s));
    const odg = { a: odgovoriZaIstoriju(s, "a"), b: odgovoriZaIstoriju(s, "b") };
    expect(odg.b[0]).toBe("-");
    const nazad = pitanjaIstorije(zapis, odg)!;
    expect(nazad).toHaveLength(3);
    nazad.forEach((p, k) => {
      expect(p.opcije).toEqual(s.pitanja[k].opcije);
      expect(p.tacan).toBe(s.pitanja[k].tacan);
      expect(p.tekst).toBe(s.pitanja[k].tekst);
      expect(p.odgovori.a).toBe(s.istorija!.a[k]);
      expect(p.odgovori.b).toBe(s.istorija!.b[k]);
    });
  });

  it("pitanje kog više nema u banci se preskače, stara partija nema pitanja", () => {
    expect(pitanjaIstorije(JSON.stringify([[99999999, "0123"]]), {})).toEqual([]);
    expect(pitanjaIstorije(null, {})).toBeNull();
  });

  it("brza igra: nadimci umesto imena, senka u poretku", () => {
    const s = partija();
    s.nasumicna = true;
    s.igraci[1].nadimak = "Hitri Jež";
    const senka = { ...igrac("senka", 4), senka: true };
    s.senka = { id: 1, nadimak: "Soko", avatar: "🦅", pitanja: [], odgovori: [], vreme: 15 };
    s.igraci.push(senka);
    s.istorija!.senka = [null, null, null];
    const podaci = podaciZaIstoriju(s, s.igraci.slice(0, 2));
    expect(podaci.nadimci).toEqual({ a: expect.any(String), b: "Hitri Jež" });
    expect(podaci.senka).toMatchObject({ ime: "Soko", poeni: 4, odgovori: "---" });
    const lista = ucesnici(
      [
        { igrac_id: "a", poeni: 6, tacnih: 2, ime: "Ana", avatar: "🐼" },
        { igrac_id: "b", poeni: 2, tacnih: 1, ime: "Pravo Ime", avatar: "🦔" },
      ],
      podaci,
      "a",
      "brza",
    );
    expect(lista.map((u) => u.ime)).toEqual(["Ana", "Soko", "Hitri Jež"]);
    expect(mesto(lista, 2)).toBe(3);
    expect(mesto(lista, 6)).toBe(1);
  });
});
