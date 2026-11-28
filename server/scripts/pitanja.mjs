// Pitanja za Worker: iz questions.js pravi build/pitanja.json, koji se ugrađuje u server
// (pitanja se više ne čitaju iz D1, vidi src/banka.ts).
//
// Id pitanja mora ostati isti zauvek: za njega su vezani "odigrano", pitanja_stat i prijave.
// Zato se id čuva u pitanja-id.json (otisak normalizovanog teksta → id). Novo pitanje
// dobija sledeći slobodan id.
//
//   node scripts/pitanja.mjs            napravi build/pitanja.json i dopiši nove id-jeve
//   node scripts/pitanja.mjs --provera  isto, ali pukne ako neko pitanje nema id
//                                       (postavljanje: pitanja-id.json mora biti u gitu)
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { createHash } from "node:crypto";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const koren = join(dirname(fileURLToPath(import.meta.url)), "..");
const ULAZ = join(koren, "..", "questions.js");
const MAPA = join(koren, "pitanja-id.json");
const IZLAZ = join(koren, "build", "pitanja.json");
const provera = process.argv.includes("--provera");

// Isti ključ kao ranije u D1 (kolona pitanja.kljuc), da stari id-jevi ostanu.
export const kljuc = (t) => t.toLowerCase().normalize("NFC").replace(/\s+/g, " ").replace(/[„”“"?.!,]/g, "").trim();
const otisak = (k) => createHash("sha256").update(k).digest("hex").slice(0, 12);

const BANK = new Function(readFileSync(ULAZ, "utf8") + "\nreturn BANK;")();
const mapa = JSON.parse(readFileSync(MAPA, "utf8"));
let sledeci = Math.max(0, ...Object.values(mapa)) + 1;

const vidjeni = new Set();
const pitanja = [];
const nova = [];
for (const q of BANK) {
  if (!Array.isArray(q) || q.length !== 6 || q.some((x) => typeof x !== "string" || !x)) {
    throw new Error("Loše pitanje: " + JSON.stringify(q));
  }
  const o = otisak(kljuc(q[1]));
  if (vidjeni.has(o)) continue;
  vidjeni.add(o);
  if (mapa[o] === undefined) {
    if (provera) nova.push(q[1]);
    else mapa[o] = sledeci++;
  }
  pitanja.push([mapa[o], ...q]);
}
if (nova.length) {
  console.error(`${nova.length} pitanja nema id (npr. "${nova[0]}").`);
  console.error("Pokreni: cd server && npm run pitanja, pa uključi pitanja-id.json u commit.");
  process.exit(1);
}
const ids = new Set(pitanja.map((p) => p[0]));
if (ids.size !== pitanja.length) throw new Error("Dva pitanja imaju isti id.");

pitanja.sort((a, b) => a[0] - b[0]);
mkdirSync(dirname(IZLAZ), { recursive: true });
writeFileSync(IZLAZ, JSON.stringify(pitanja));
if (!provera) {
  const sortirano = Object.fromEntries(Object.entries(mapa).sort((a, b) => a[1] - b[1]));
  writeFileSync(MAPA, JSON.stringify(sortirano, null, 0).replace(/,"/g, ',\n"') + "\n");
}
console.log(`${pitanja.length} pitanja → build/pitanja.json`);
