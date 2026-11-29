// Pozivnice: stranica /i/KOD i fajlovi koji telefonu kažu da taj link
// otvara aplikaciju (Android App Links i iPhone Universal Links).
import { KOD_REGEX } from "./igra";
import { LICNI_REGEX } from "./krug";

const PAKET = "rs.kviz.app";
const APPLE_TIM = "R3UC6PN8CF";

// Google Play potpisuje aplikaciju svojim ključem, a mi otpremamo svojim.
const OTISCI = [
  "25:F7:98:E0:1E:AE:6B:B3:17:91:6F:47:95:E9:34:73:DF:F0:A4:3C:4D:26:7A:DE:FA:4E:25:E7:60:5C:AC:54", // Play
  "40:41:AA:EE:36:72:60:96:4E:3C:6F:DA:42:1F:1B:39:19:C2:AB:8E:00:9A:81:BA:A1:9F:3B:F0:86:8D:F6:67", // naš ključ
];

const PLAY = `https://play.google.com/store/apps/details?id=${PAKET}`;
// Dok je igra u testiranju: Play prijava za testere (samo za mejlove sa spiska) i javni TestFlight link.
const PLAY_TESTERI = `https://play.google.com/apps/testing/${PAKET}`;
const TESTFLIGHT = "https://testflight.apple.com/join/wsu5cUPK";

/** Uputstvo za instalaciju dok je igra u testiranju; telefon vidi samo svoj deo. */
function instalacija(posle: string): string {
  return `<div class="android">
<p>Igra je još u testiranju. Ako je nemaš, pošalji svoj Gmail onome ko te pozvao da te doda među testere, pa:</p>
<a class="dugme sporedno" href="${PLAY_TESTERI}">Postani tester</a>
<a class="dugme sporedno" href="${PLAY}">Preuzmi sa Google Play-a</a>
<p>${posle}</p>
</div>
<div class="ios">
<p>Igra je još u testiranju preko Apple-ove aplikacije TestFlight. Dodirni dugme, instaliraj TestFlight pa Kviz.</p>
<a class="dugme" href="${TESTFLIGHT}">Instaliraj preko TestFlight-a</a>
<p>${posle}</p>
</div>
<div class="racunar"><p>Kviz se igra na telefonu. Otvori ovaj link na Android telefonu ili iPhone-u.</p></div>`;
}

const STIL_INSTALACIJE = `.android,.ios,.racunar{display:none}
body.a .android,body.i .ios,body.r .racunar{display:block}`;

// Uključi deo stranice za ovaj telefon i sakrij "Otvori u aplikaciji" van Androida.
const SKRIPTA = `<script>var u=navigator.userAgent,a=/Android/i.test(u),i=/iPhone|iPad|iPod/i.test(u)||(/Macintosh/.test(u)&&navigator.maxTouchPoints>1);
document.body.className=a?'a':i?'i':'r';if(!a){document.getElementById('otvori').style.display='none'}</script>`;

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
export function stranicaPozivnice(put: string, upit = ""): Response | null {
  const l = put.match(/^\/p\/([A-Za-z0-9]{8})\/?$/);
  if (l) return licniLink(l[1].toUpperCase());
  const d = put.match(/^\/d\/(\d{1,12})\/?$/);
  if (d) return duelStrana(d[1], upitPoziva(upit));
  const m = put.match(/^\/i\/([A-Za-z0-9]{6})\/?$/);
  if (!m) return null;
  const kod = m[1].toUpperCase();
  if (!KOD_REGEX.test(kod)) return null;
  // Na Androidu "intent:" otvara aplikaciju ako je instalirana, a inače vodi na Play.
  // od (ko je podelio) i l (njegov lični link) idu i u aplikaciju, da novi igrač postane prijatelj
  // i kad je soba već završena.
  const dalje = upitPoziva(upit);
  const intent = `intent://kviz.dartchat.trade/i/${kod}${dalje}#Intent;scheme=https;package=${PAKET};S.browser_fallback_url=${encodeURIComponent(PLAY)};end`;
  const html = `<!doctype html>
<html lang="sr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Poziv u Kviz opšte kulture</title>
<meta property="og:title" content="Igraj Kviz opšte kulture sa mnom!">
<meta property="og:description" content="Kod sobe: ${kod}">
<style>
body{margin:0;font-family:system-ui,sans-serif;background:#0F1E6E;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}
main{max-width:420px;padding:24px}
.kod{font-size:44px;font-weight:800;letter-spacing:8px;margin:12px 0 24px;color:#FFD34D}
a.dugme{display:block;background:#FFD34D;color:#0F1E6E;font-weight:700;font-size:18px;padding:16px;border-radius:16px;text-decoration:none;margin:12px 0}
a.sporedno{background:transparent;color:#fff;border:2px solid #FFD34D}
p{opacity:.85}
${STIL_INSTALACIJE}
</style></head><body><main>
<h1>Pozvan si u kviz!</h1>
<p>Kod sobe</p>
<div class="kod">${kod}</div>
<a class="dugme" id="otvori" href="${intent}">Otvori u aplikaciji</a>
${instalacija("Kad instaliraš i otvoriš Kviz, poziv te čeka. Ako ga ne vidiš, ponovo dodirni ovaj link ili klikni „Uđi kodom” i upiši kod.")}
</main>
${SKRIPTA}
</body></html>`;
  return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
}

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
function licniLink(kod: string): Response | null {
  if (!LICNI_REGEX.test(kod)) return null;
  const intent = `intent://kviz.dartchat.trade/p/${kod}#Intent;scheme=https;package=${PAKET};S.browser_fallback_url=${encodeURIComponent(PLAY)};end`;
  const html = `<!doctype html>
<html lang="sr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dodaj me u Kviz opšte kulture</title>
<meta property="og:title" content="Dodaj me za prijatelja u Kvizu opšte kulture!">
<meta property="og:description" content="Igraćemo zajedno i takmičiti se na top listi prijatelja.">
<style>
body{margin:0;font-family:system-ui,sans-serif;background:#0F1E6E;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}
main{max-width:420px;padding:24px}
a.dugme{display:block;background:#FFD34D;color:#0F1E6E;font-weight:700;font-size:18px;padding:16px;border-radius:16px;text-decoration:none;margin:12px 0}
a.sporedno{background:transparent;color:#fff;border:2px solid #FFD34D}
p{opacity:.85}
${STIL_INSTALACIJE}
</style></head><body><main>
<h1>Postani mi prijatelj u Kvizu!</h1>
<p>Otvori link u aplikaciji Kviz opšte kulture i bićemo u istom krugu: zovemo se u igru i takmičimo na top listi.</p>
<a class="dugme" id="otvori" href="${intent}">Otvori u aplikaciji</a>
<p>Ili u aplikaciji klikni „Uđi kodom” i upiši: <b>${kod}</b></p>
${instalacija("Kad instaliraš i otvoriš Kviz, odmah ćemo biti prijatelji. Ako ne, ponovo dodirni ovaj link.")}
</main>
${SKRIPTA}
</body></html>`;
  return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
}

/** Stranica duela "Pobedi moj rezultat" za onoga ko otvori link u pregledaču. */
function duelStrana(id: string, dalje: string): Response {
  const intent = `intent://kviz.dartchat.trade/d/${id}${dalje}#Intent;scheme=https;package=${PAKET};S.browser_fallback_url=${encodeURIComponent(PLAY)};end`;
  const html = `<!doctype html>
<html lang="sr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Duel u Kvizu opšte kulture</title>
<meta property="og:title" content="Pobedi moj rezultat u Kvizu opšte kulture! ⚔️">
<meta property="og:description" content="Ista pitanja, isto vreme. Videćeš moje odgovore uživo.">
<style>
body{margin:0;font-family:system-ui,sans-serif;background:#0F1E6E;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}
main{max-width:420px;padding:24px}
a.dugme{display:block;background:#FFD34D;color:#0F1E6E;font-weight:700;font-size:18px;padding:16px;border-radius:16px;text-decoration:none;margin:12px 0}
a.sporedno{background:transparent;color:#fff;border:2px solid #FFD34D}
p{opacity:.85}
${STIL_INSTALACIJE}
</style></head><body><main>
<h1>Izazvan si na duel! ⚔️</h1>
<p>Ista pitanja i isto vreme kao u mojoj partiji. Dok igraš, vidiš kad sam ja odgovorio.</p>
<a class="dugme" id="otvori" href="${intent}">Otvori u aplikaciji</a>
${instalacija("Kad instaliraš i otvoriš Kviz, duel te čeka. Ako ne, ponovo dodirni ovaj link.")}
</main>
${SKRIPTA}
</body></html>`;
  return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
}
