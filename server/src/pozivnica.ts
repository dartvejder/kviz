// Pozivnice: stranica /i/KOD (ili /i/KOD/S, S = ko je podelio) i fajlovi koji telefonu kažu da taj link
// otvara aplikaciju (Android App Links i iPhone Universal Links).
import { emojiAvatara } from "./avatari";
import { KOD_REGEX, SLOT_REGEX } from "./igra";
import { LICNI_REGEX } from "./krug";

const PAKET = "rs.kviz.app";
const APPLE_TIM = "R3UC6PN8CF";

// Google Play potpisuje aplikaciju svojim ključem, a mi otpremamo svojim.
const OTISCI = [
  "25:F7:98:E0:1E:AE:6B:B3:17:91:6F:47:95:E9:34:73:DF:F0:A4:3C:4D:26:7A:DE:FA:4E:25:E7:60:5C:AC:54", // Play
  "40:41:AA:EE:36:72:60:96:4E:3C:6F:DA:42:1F:1B:39:19:C2:AB:8E:00:9A:81:BA:A1:9F:3B:F0:86:8D:F6:67", // naš ključ
];

/** Stari domen: svaka verzija aplikacije ga otvara (Android App Links, iPhone Universal Links). */
export const STARI_DOMEN = "kviz.dartchat.trade";
/** Novi domen studija Dartbyte: linkovi koje nove verzije aplikacije dele. */
export const NOVI_DOMEN = "kviz.dartbyte.app";

/** Domen za linkove u odgovoru servera: isti onaj na koji je aplikacija poslala zahtev
 *  (stare verzije aplikacije prepoznaju samo stari domen). */
export const domenZa = (host: string) => (host === NOVI_DOMEN ? NOVI_DOMEN : STARI_DOMEN);

const PLAY = `https://play.google.com/store/apps/details?id=${PAKET}`;
// Dok je igra u testiranju: Play prijava za testere (samo za mejlove sa spiska) i javni TestFlight link.
const PLAY_TESTERI = `https://play.google.com/apps/testing/${PAKET}`;
const TESTFLIGHT = "https://testflight.apple.com/join/wsu5cUPK";

/** Ko zove i šta je sa sobom (Worker pita sobu pre crtanja stranice /i/KOD). */
export interface InfoPoziva {
  /** Ko je podelio link (ili moderator); null kad se ne zna. */
  od?: { ime: string; avatar: string } | null;
  /** Ko već čeka u sobi. */
  ceka?: { ime: string; avatar: string }[];
  /** null: soba više ne postoji. */
  faza?: "cekaonica" | "igra" | "kraj" | null;
  /** Lični kod onoga ko zove (za "Dodaj za prijatelja" kad je partija već počela). */
  licniOd?: string | null;
}

/** Imena dolaze od igrača: u stranici samo kao tekst. */
export const esc = (t: string) =>
  t.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

/** "Marko", "Marko i Jelena", "Marko, Jelena i Ana" */
export function nabroj(imena: string[]): string {
  if (imena.length <= 1) return imena[0] ?? "";
  return `${imena.slice(0, -1).join(", ")} i ${imena[imena.length - 1]}`;
}

/** Ime u dativu za "Pošalji Marku": jednostavno pravilo, a kad nije sigurno, ostaje "onome ko te zove". */
export function komeDativ(ime: string): string {
  const i = ime.trim();
  if (!/^[A-ZČĆŽŠĐ][a-zčćžšđ]{1,15}$/.test(i) || /[eiu]$/.test(i)) return "onome ko te zove";
  if (i.endsWith("a")) return i.slice(0, -1) + "i";
  if (i.endsWith("o")) return i.slice(0, -1) + "u";
  return i + "u";
}

/** "Dodaj Marka / Jelenu / Stefana"; null kad pravilo nije sigurno. */
export function akuzativ(ime: string): string | null {
  const i = ime.trim();
  if (!/^[A-ZČĆŽŠĐ][a-zčćžšđ]{1,15}$/.test(i) || /[eiu]$/.test(i)) return null;
  if (i.endsWith("a")) return i.slice(0, -1) + "u";
  if (i.endsWith("o")) return i.slice(0, -1) + "a";
  return i + "a";
}

/**
 * Kako se instalira igra; telefon vidi samo svoj deo. Dok traje testiranje (javno = false),
 * Android ide preko spiska testera (Gmail onome ko zove), a iPhone preko TestFlight-a.
 */
function instalacija(kome: string, javno: boolean, posle: string): string {
  if (javno) {
    return `<div class="kartica a i">
<h2>Još nemaš Kviz?</h2>
<p class="napomena">Besplatno, za Android i iPhone.</p>
<a class="dugme sporedno a" href="${PLAY}">Preuzmi sa Google Play-a</a>
<a class="dugme sporedno i" href="${TESTFLIGHT}">Instaliraj Kviz</a>
<p class="napomena">${posle}</p>
</div>${RACUNAR}`;
  }
  return `<div class="kartica a">
<h2>Još nemaš Kviz?</h2>
<p class="napomena">Dok traje testiranje, igra je samo za testere. Traje oko 2 minuta.</p>
<div class="korak"><div class="br">1</div><div><b>Pošalji ${esc(kome)} svoj Gmail</b><small>Onaj sa kojim ulaziš na Google Play. Taj nalog se dodaje na spisak testera.</small>
<a class="dugme sporedno" id="gmail" href="sms:?body=${encodeURIComponent(PORUKA_GMAIL)}">Pošalji poruku</a></div></div>
<div class="korak"><div class="br">2</div><div><b>Postani tester</b><small>Kad ti jave da si na spisku.</small>
<a class="dugme sporedno" href="${PLAY_TESTERI}">Postani tester</a></div></div>
<div class="korak"><div class="br">3</div><div><b>Instaliraj Kviz</b><small>${posle}</small>
<a class="dugme sporedno" href="${PLAY}">Google Play</a></div></div>
</div>
<div class="kartica i">
<h2>Još nemaš Kviz?</h2>
<p class="napomena">Dok traje testiranje, iPhone verzija ide preko Apple-ove aplikacije TestFlight.</p>
<div class="korak"><div class="br">1</div><div><b>Instaliraj TestFlight i Kviz</b><small>Jedno dugme, dalje vodi Apple.</small>
<a class="dugme sporedno" href="${TESTFLIGHT}">Instaliraj Kviz</a></div></div>
<div class="korak"><div class="br">2</div><div><b>Ponovo dodirni ovaj link</b><small>${posle}</small></div></div>
</div>${RACUNAR}`;
}

const PORUKA_GMAIL = "Zdravo! Dodaj me među testere Kviza opšte kulture, moj Gmail je: ";
const RACUNAR = `<div class="r"><p class="pod">Kviz se igra na telefonu. Otvori ovaj link na Android telefonu ili iPhone-u.</p></div>`;

const STIL = `*{box-sizing:border-box}
body{margin:0;font-family:system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#fff;min-height:100vh;background:radial-gradient(ellipse at 50% -10%,#3b4fc4 0,#14247a 45%,#0a1150 100%)}
main{max-width:420px;margin:0 auto;padding:18px 20px 28px}
.vrh{display:flex;align-items:center;gap:10px;font-weight:800;font-size:15px;letter-spacing:.5px}
.vrh span{width:34px;height:34px;border-radius:9px;background:#1d2c86;border:2px solid #FFD34D;display:flex;align-items:center;justify-content:center;color:#FFD34D;font-size:20px}
.av{width:92px;height:92px;margin:26px auto 0;border-radius:50%;background:#1d2c86;border:3px solid #FFD34D;display:flex;align-items:center;justify-content:center;font-size:50px;box-shadow:0 0 24px rgba(255,211,77,.35)}
h1{font-size:26px;line-height:1.2;margin:14px 0 6px;text-align:center}
.pod{text-align:center;opacity:.85;font-size:15px;margin:0 0 6px}
.cekaju{text-align:center;margin:12px 0 18px;font-size:14px;opacity:.9}
.cekaju span{font-size:22px;margin-right:6px;vertical-align:middle}
a.dugme{display:block;text-align:center;background:#FFD34D;color:#0F1E6E;font-weight:700;font-size:18px;padding:15px;border-radius:16px;text-decoration:none;margin:10px 0}
a.sporedno{background:transparent;color:#fff;border:2px solid rgba(255,211,77,.85);padding:11px;font-size:16px;margin:8px 0 0}
.kartica{background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.12);border-radius:18px;padding:14px 14px 8px;margin-top:18px}
.kartica h2{font-size:17px;margin:0 0 2px}
.napomena{font-size:13px;opacity:.75;margin:0 0 10px}
.korak{display:flex;gap:12px;padding:10px 0;border-top:1px solid rgba(255,255,255,.08)}
.korak>div:last-child{flex:1}
.br{flex:none;width:28px;height:28px;border-radius:50%;background:#FFD34D;color:#0F1E6E;font-weight:700;display:flex;align-items:center;justify-content:center}
.korak b{display:block;font-size:15.5px}
.korak small{display:block;font-size:13px;opacity:.75;margin-top:2px}
.kod{text-align:center;font-size:13px;opacity:.75;margin-top:16px}
.kod b{letter-spacing:3px;color:#FFD34D}
.a,.i,.r{display:none} [data-v=a] .a,[data-v=i] .i,[data-v=r] .r{display:block}`;

// Uključi deo stranice za ovaj telefon; "Otvori Kviz" samo na Androidu (na iPhone-u link sam otvara
// aplikaciju kad je instalirana). "Pošalji poruku" na Androidu otvara meni za deljenje (Viber, SMS...).
const SKRIPTA = `<script>var u=navigator.userAgent,a=/Android/i.test(u),i=/iPhone|iPad|iPod/i.test(u)||(/Macintosh/.test(u)&&navigator.maxTouchPoints>1);
document.documentElement.dataset.v=a?'a':i?'i':'r';
var g=document.getElementById('gmail');if(g&&navigator.share)g.onclick=function(e){e.preventDefault();navigator.share({text:${JSON.stringify(PORUKA_GMAIL)}}).catch(function(){})}</script>`;

/** Ceo HTML stranice pozivnice. */
function strana(o: { naslov: string; opis: string; telo: string }): Response {
  const html = `<!doctype html>
<html lang="sr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${o.naslov}</title>
<meta property="og:title" content="${o.naslov}">
<meta property="og:description" content="${o.opis}">
<meta property="og:site_name" content="Kviz opšte kulture">
<style>${STIL}</style></head><body><main>
<div class="vrh"><span>?</span>KVIZ OPŠTE KULTURE</div>
${o.telo}
</main>
${SKRIPTA}
</body></html>`;
  return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
}

const jsonOdgovor = (data: unknown) =>
  new Response(JSON.stringify(data), {
    headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" },
  });

export function wellKnown(put: string): Response | null {
  if (put === "/.well-known/assetlinks.json") {
    return jsonOdgovor([
      {
        relation: ["delegate_permission/common.handle_all_urls"],
        target: { namespace: "android_app", package_name: PAKET, sha256_cert_fingerprints: OTISCI },
      },
    ]);
  }
  if (put === "/.well-known/apple-app-site-association") {
    return jsonOdgovor({
      applinks: { details: [{ appIDs: [`${APPLE_TIM}.${PAKET}`], components: [{ "/": "/i/*" }, { "/": "/p/*" }, { "/": "/d/*" }] }] },
    });
  }
  return null;
}

/** Stranica za onoga ko nema aplikaciju (ili ko otvori link u pregledaču). */
export function stranicaPozivnice(
  put: string,
  upit = "",
  info: InfoPoziva = {},
  javno = false,
  nov = false,
): Response | null {
  const l = put.match(/^\/p\/([A-Za-z0-9]{8})\/?$/);
  if (l) return licniLink(l[1].toUpperCase(), javno, nov);
  const d = put.match(/^\/d\/(\d{1,12})\/?$/);
  if (d) return duelStrana(d[1], upitPoziva(upit), javno, nov);
  const m = put.match(/^\/i\/([A-Za-z0-9]{6})(?:\/([A-Za-z0-9]))?\/?$/);
  if (!m) return null;
  const kod = m[1].toUpperCase();
  const slot = m[2]?.toUpperCase() ?? "";
  if (!KOD_REGEX.test(kod) || (slot && !SLOT_REGEX.test(slot))) return null;
  // Na Androidu "intent:" otvara aplikaciju ako je instalirana, a inače vodi na Play.
  // Slovo posle koda (ili od i l u starim linkovima) kaže aplikaciji ko je podelio link.
  const put2 = `/i/${kod}${slot ? `/${slot}` : ""}${upitPoziva(upit)}`;
  const ime = info.od?.ime ?? "";
  const ko = ime ? esc(ime) : "Prijatelj";
  const avatar = esc(info.od?.avatar ? emojiAvatara(info.od.avatar) : "🧠");
  if (info.faza === "igra" || info.faza === "kraj" || info.faza === null) {
    // Partija je počela ili soba više ne postoji: ostaje prijateljstvo (ako se zna ko zove).
    const dugme = akuzativ(ime) ? `Dodaj ${esc(akuzativ(ime)!)} za prijatelja` : "Dodaj za prijatelja";
    const dodaj = info.licniOd
      ? `<a class="dugme a" href="${intent(`/p/${info.licniOd}`)}">${dugme}</a>
<a class="dugme i" href="https://${STARI_DOMEN}/p/${info.licniOd}">${dugme}</a>
<p class="pod" style="font-size:13px">Otvara Kviz. Posle se zovete u igru jednim dodirom.</p>`
      : "";
    return strana({
      naslov: info.faza === null ? "Ovaj poziv je istekao" : "Ova partija je već počela",
      opis: "Kviz opšte kulture",
      telo: `<div class="av">${avatar}</div>
<h1>${info.faza === null ? "Ovaj poziv je istekao" : info.faza === "kraj" ? "Ova partija je završena" : "Ova partija je već počela"}</h1>
<p class="pod">${ime ? `Ali ${ko} i dalje želi da igrate zajedno.` : "Napravi svoju sobu i pozovi prijatelje."}</p>
${dodaj}
${instalacija(komeDativ(ime), javno, "Pa ponovo dodirni ovaj link.")}`,
    });
  }
  const ceka = info.ceka ?? [];
  const cekaRed = ceka.length
    ? `<div class="cekaju"><span>${ceka.map((c) => esc(emojiAvatara(c.avatar))).join("")}</span>${esc(nabroj(ceka.map((c) => c.ime)))} ${ceka.length === 1 ? "čeka" : "čekaju"} u sobi</div>`
    : "";
  const naslov = `${ime ? `${esc(ime)} te zove` : "Pozvan si"} na kviz!`;
  return strana({
    naslov,
    opis: ceka.length ? `${esc(nabroj(ceka.map((c) => c.ime)))} ${ceka.length === 1 ? "čeka" : "čekaju"} u sobi · 10 pitanja, ko zna više?` : "10 pitanja iz opšte kulture. Ko zna više?",
    telo: `<div class="av">${avatar}</div>
<h1>${naslov}</h1>
<p class="pod">Pitanja iz opšte kulture. Ko zna više?</p>
${cekaRed}
<a class="dugme a" href="${intent(put2)}">Otvori Kviz</a>
${iphoneOtvori(put2, nov)}
${instalacija(komeDativ(ime), javno, "Pa ponovo dodirni ovaj link: soba te čeka.")}
<div class="kod a i">Ako se ništa ne otvori: u Kvizu „Uđi kodom” <b>${kod}</b></div>`,
  });
}

/** Android: otvori aplikaciju, a bez nje Google Play. Stari domen, jer ga otvara svaka verzija aplikacije. */
const intent = (put: string) =>
  `intent://${STARI_DOMEN}${put}#Intent;scheme=https;package=${PAKET};S.browser_fallback_url=${encodeURIComponent(PLAY)};end`;

/**
 * iPhone na novom domenu: starije verzije aplikacije ne znaju za kviz.dartbyte.app, a link na drugi
 * domen (stari) otvara aplikaciju iz Safarija. Na starom domenu nema dugmeta (link na isti domen
 * ne otvara aplikaciju).
 */
const iphoneOtvori = (put: string, nov: boolean) =>
  nov ? `<a class="dugme i" href="https://${STARI_DOMEN}${put}">Otvori Kviz</a>` : "";

/** Samo poznati parametri poziva (od, l), bezbedno za link u stranici. */
export function upitPoziva(upit: string): string {
  const u = new URLSearchParams(upit);
  const od = u.get("od"), l = u.get("l");
  const delovi: string[] = [];
  if (od && /^[\w-]{1,64}$/.test(od)) delovi.push(`od=${od}`);
  if (l && LICNI_REGEX.test(l.toUpperCase())) delovi.push(`l=${l.toUpperCase()}`);
  return delovi.length ? `?${delovi.join("&")}` : "";
}

/** Stranica ličnog linka "Dodaj me u Kviz" za onoga ko nema aplikaciju. */
function licniLink(kod: string, javno: boolean, nov: boolean): Response | null {
  if (!LICNI_REGEX.test(kod)) return null;
  return strana({
    naslov: "Dodaj me za prijatelja u Kvizu opšte kulture!",
    opis: "Igraćemo zajedno i takmičiti se na top listi prijatelja.",
    telo: `<div class="av">🤝</div>
<h1>Postani mi prijatelj u Kvizu!</h1>
<p class="pod">Zovemo se u igru jednim dodirom i takmičimo na top listi prijatelja.</p>
<a class="dugme a" href="${intent(`/p/${kod}`)}">Otvori Kviz</a>
${iphoneOtvori(`/p/${kod}`, nov)}
${instalacija("onome ko te zove", javno, "Pa ponovo dodirni ovaj link.")}
<div class="kod a i">Ili u Kvizu „Uđi kodom” upiši <b>${kod}</b></div>`,
  });
}

/** Stranica duela "Pobedi moj rezultat" za onoga ko otvori link u pregledaču. */
function duelStrana(id: string, dalje: string, javno: boolean, nov: boolean): Response {
  return strana({
    naslov: "Pobedi moj rezultat u Kvizu opšte kulture! ⚔️",
    opis: "Ista pitanja, isto vreme. Videćeš moje odgovore uživo.",
    telo: `<div class="av">⚔️</div>
<h1>Izazvan si na duel!</h1>
<p class="pod">Ista pitanja i isto vreme kao u mojoj partiji. Dok igraš, vidiš kad sam ja odgovorio.</p>
<a class="dugme a" href="${intent(`/d/${id}${dalje}`)}">Otvori Kviz</a>
${iphoneOtvori(`/d/${id}${dalje}`, nov)}
${instalacija("onome ko te zove", javno, "Pa ponovo dodirni ovaj link: duel te čeka.")}`,
  });
}

/** Početna kviz.dartbyte.app: šta je Kviz i odakle se instalira. */
export function pocetna(javno: boolean): Response {
  return strana({
    naslov: "Kviz opšte kulture",
    opis: "Pitanja iz opšte kulture za društvo i prijatelje. Ko zna više?",
    telo: `<div class="av">🧠</div>
<h1>Kviz opšte kulture</h1>
<p class="pod">Igraj sa prijateljima ili sa nepoznatima. Ko zna više?</p>
${instalacija("prijatelju koji igra Kviz", javno, "Zatim otvori Kviz i igraj.")}
<p class="pod" style="font-size:13px;margin-top:18px"><a href="/privacy" style="color:#FFD34D">Politika privatnosti</a> · Dartbyte</p>`,
  });
}
