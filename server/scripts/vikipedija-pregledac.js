// Pravi server/vikipedija.json: za svako pitanje 1–2 proverene stranice na sr.wikipedia
// (glavna tema pitanja, pa tačan odgovor). Aplikacija ih prikazuje u pregledu partije;
// pitanje bez stranica i dalje otvara pretragu Vikipedije.
//
// Pokreće se u konzoli pregledača na https://sr.wikipedia.org (isto poreklo, bez CORS-a);
// iz oblaka Vikipedija nije dostupna. Traje oko pola sata za ~9.500 pitanja.
// Na kraju: copy(JSON.stringify(REZ)) i sačuvaj kao server/vikipedija.json.
// Posle toga su ručno izbačene preopšte stranice kao prva tema kad postoji i odgovor
// (Reka, Vulkan, Srbija, Pita...), a „Zemlja”, „Glavni grad”, „Grad”, „Slava” i „Znak et”
// i kad su jedine (vodile su na pogrešno: „Koja zemlja…” → planeta Zemlja).
//
// Pravila (da ne bi vodilo na nepovezane stranice):
//  - naslov u navodnicima („...”) iz pitanja: tačan naslov ako stranica postoji;
//  - inače pretraga po tekstu pitanja, prihvata se prvi rezultat čije su sve reči (koren od
//    4–5 slova) iz pitanja ili odgovora, a bar jedna iz pitanja;
//  - odgovor: tačan naslov, ili rezultat pretrage koji sadrži sve reči odgovora;
//  - preskaču se višeznačne odrednice, grbovi, spiskovi i slično.

const C = { а: "a", б: "b", в: "v", г: "g", д: "d", ђ: "dj", е: "e", ж: "z", з: "z", и: "i", ј: "j", к: "k", л: "l", љ: "lj", м: "m", н: "n", њ: "nj", о: "o", п: "p", р: "r", с: "s", т: "t", ћ: "c", у: "u", ф: "f", х: "h", ц: "c", ч: "c", џ: "dz", ш: "s" };
const norm = (s) => [...s.toLowerCase()].map((c) => C[c] ?? c).join("").replace(/đ/g, "dj").normalize("NFD").replace(/[̀-ͯ]/g, "");
const STOP = new Set("koji koja koje kojo kojem kojim kojih kome kako zove zovu godi nazi pozn zvao zvan kada koli gde ciji cija cije sta znac prip nala najv izme jedn dobi bila bio bilo bili sluz kroz pore posl oko kao ili kod kom sta ima ako jos vec ali dok sve sam svi nas vas sto pod nad bez the and".split(" "));
const TIP = ["film", "roman", "pesm", "serij", "grad", "reka", "album", "knjig", "grup", "bend", "opera", "drama", "igra", "muzik", "pevac", "glumi", "sport", "biljk", "zivot", "jezik", "mitol", "lik", "knjiz", "strip", "crtan"];
const LOSE = /^(Грб|ОШ|Списак|Застава|Химна|Категорија|Шаблон|Филмографија|Дискографија)\b/;

const stems = (s) => {
  const out = [];
  for (const w of norm(s).split(/[^a-z0-9]+/)) {
    if (w.length < 3 || /^\d+$/.test(w)) continue;
    const st = w.slice(0, w.length >= 6 ? 5 : 4);
    if (STOP.has(st) || STOP.has(st.slice(0, 4))) continue;
    out.push(st);
  }
  return [...new Set(out)];
};

const pasuje = (t, qs, as, minQ) => {
  if (LOSE.test(t)) return false;
  const glavni = stems(t.replace(/\(.*?\)/g, ""));
  if (!glavni.length || /^\d/.test(t)) return false;
  const zag = (t.match(/\((.*?)\)/) || [])[1];
  const dod = zag ? stems(zag).filter((x) => !TIP.some((p) => x.startsWith(p))) : [];
  if (![...glavni, ...dod].every((x) => qs.includes(x) || as.includes(x))) return false;
  return glavni.filter((x) => qs.includes(x)).length >= minQ;
};

const cekaj = (ms) => new Promise((z) => setTimeout(z, ms));
async function api(p) {
  for (let i = 0; i < 8; i++) {
    try {
      const r = await fetch("/w/api.php?format=json&formatversion=2&maxlag=5&" + p);
      if (!r.ok) { await cekaj(2000 * (i + 1)); continue; }
      const j = await r.json();
      if (j.error) { await cekaj(3000 * (i + 1)); continue; }
      return j;
    } catch { await cekaj(2000 * (i + 1)); }
  }
  return {};
}
async function naslov(t) {
  const j = await api("action=query&converttitles=1&redirects=1&prop=pageprops&ppprop=disambiguation&titles=" + encodeURIComponent(t));
  const p = j.query?.pages?.[0];
  if (!p || p.missing || p.invalid || p.pageprops?.disambiguation !== undefined) return null;
  return p.title;
}
const pretraga = async (q, n) => ((await api("action=query&list=search&srprop=&srlimit=" + n + "&srsearch=" + encodeURIComponent(q))).query?.search || []).map((x) => x.title);
const visezn = async (t) => (await api("action=query&prop=pageprops&ppprop=disambiguation&titles=" + encodeURIComponent(t))).query?.pages?.[0]?.pageprops?.disambiguation !== undefined;

async function obradi([, , tekst, odg]) {
  const res = [];
  const qs = stems(tekst);
  const c = /\p{L}{3,}/u.test(odg) ? odg.replace(/\(.*?\)/g, "").split(/,| \/ | ili /)[0].replace(/[.„”"]/g, "").trim() : "";
  const as = c ? stems(c) : [];
  for (const m of tekst.matchAll(/„([^”"]+)[”"]/g)) {
    const t = await naslov(m[1].trim());
    if (t && (pasuje(t, qs, as, 1) || !stems(t).length)) { res.push(t); break; }
  }
  if (!res.length && qs.length) {
    for (const t of await pretraga(tekst.replace(/[?„”"()]/g, " "), 5)) {
      if (pasuje(t, qs, as, 1)) { if (!(await visezn(t))) res.push(t); break; }
    }
  }
  if (c) {
    let t = c.length >= 5 ? await naslov(c) : null;
    if (t && !pasuje(t, qs, as, 0)) t = null;
    if (!t && as.length) {
      for (const s of await pretraga(c, 3)) {
        if (pasuje(s, qs, as, 0) && as.every((x) => stems(s).includes(x))) { if (!(await visezn(s))) t = s; break; }
      }
    }
    if (t && !res.includes(t)) res.push(t);
  }
  return res;
}

// Pitanja sa istim id-jevima kao u Workeru (vidi scripts/pitanja.mjs).
const izvor = "https://raw.githubusercontent.com/dartvejder/kviz/main/";
const BANK = new Function((await fetch(izvor + "questions.js").then((r) => r.text())) + "\nreturn BANK;")();
const mapa = await fetch(izvor + "server/pitanja-id.json").then((r) => r.json());
const kljuc = (t) => t.toLowerCase().normalize("NFC").replace(/\s+/g, " ").replace(/[„”“"?.!,]/g, "").trim();
const otisak = async (s) => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)))].map((b) => b.toString(16).padStart(2, "0")).join("").slice(0, 12);
const PIT = [];
const vidjeni = new Set();
for (const q of BANK) {
  const id = mapa[await otisak(kljuc(q[1]))];
  if (id === undefined || vidjeni.has(id)) continue;
  vidjeni.add(id);
  PIT.push([id, q[0], q[1], q[2]]);
}

// Tri zahteva istovremeno, da ne opteretimo Vikipediju.
window.REZ = {};
let k = 0;
await Promise.all([0, 1, 2].map(async () => {
  while (k < PIT.length) {
    const q = PIT[k++];
    const r = await obradi(q);
    if (r.length) REZ[q[0]] = r;
  }
}));
console.log(Object.keys(REZ).length, "od", PIT.length, "pitanja ima stranicu");
