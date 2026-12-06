# Kviz server

Cloudflare Worker na `kviz.dartbyte.app` (ceo domen) i na starom `kviz.dartchat.trade/api/*` i `/ws/*`, jedan Durable
Object (`Soba`) po sobi, D1 baza `kviz`.

- `src/igra.ts` – bodovanje (+3 tačan, +2 najbrži tačan, −1 netačan), opcije, mešanje
- `src/soba.ts` – soba: čekaonica, spremnost, prozivka, tajmer (alarm), kraj partije, „Igraj ponovo” (nova soba, ista ekipa), pregled pitanja posle partije; igra sam se pauzira dok je aplikacija u pozadini (poruke `pauza`/`nastavi`, prekid veze)
- `src/red.ts` – red brze igre i prisustvo: `GET /ws/prisustvo` (veza dok je igrač na početnom ekranu: broj ljudi u Kvizu, „X traži partiju” za dostupne), `GET /api/prisutni` (prijatelji sa imenom, ostali samo nadimak ako su dostupni); sve u memoriji, bez upisa u D1
- `src/index.ts` – API: `POST /api/igraci`, `GET|PUT|DELETE /api/igraci/ja`, `POST /api/sobe`,
  `GET /api/oblasti`, `GET /api/top?period=dan|nedelja|sve&poredak=ukupno|prosek`, `GET /ws/KOD`,
  `POST /api/pitanja/ID/prijava {razlog, napomena}` (prijava lošeg pitanja, tabela `prijave`),
  `GET /api/izazov/top` (i `niz`: dani izazova zaredom), `GET /api/igraci/ja/znacke`,
  `GET /api/prijatelji` (sa kim sam igrao), `POST|GET /api/pozivi`, `DELETE /api/pozivi/KOD`
- `POST /api/prijava {provajder: google|apple, id_token}` – opciona prijava („Sačuvaj napredak”): proverava
  ID token (`src/prijava.ts`), veže Kviz nalog (`veze_naloga`, bez mejla) ili ga vraća na novom telefonu
  (dodatni token u `tokeni`). Uključuje se promenljivima `GOOGLE_CLIENT_IDS` i `APPLE_AUDIENCE` u `wrangler.toml`.
- Opcije sobe: i `tezina` (sve/lako/srednje/teško, iz tabele `pitanja_stat`) i `timovi` (Plavi/Crveni, rezultat = prosek)
- Nalozi Google-ovih test uređaja (Firebase Test Lab) su u tabeli `roboti` i ne vide se na top listama.
  Prijave pitanja: `SELECT * FROM prijave ORDER BY vreme DESC` u D1 konzoli.
- `GET /api/prijave/moje` – „Moje prijave” u Podešavanjima: prijavljena pitanja i igrači, stanje i komentar.
- `GET /api/admin/prijave`, `POST /api/admin/prijave/odluka {vrsta, cilj, prijavio, stanje: prihvacena|odbijena,
  komentar, mera?: sakrij_ime|zabrani}` – samo nalozi iz `ADMIN_IDS` (u aplikaciji: Podešavanja → Prijave igrača).
  Umesto naloga radi i zaglavlje `X-Moderator-Kljuc` jednako Cloudflare tajni `MODERATOR_KLJUC` (≥ 32 znaka):
  tako Claude-ov dnevni zadatak čita i rešava prijave (ključ ubacuje mreža okruženja, nije u kodu).
  Odluka šalje push onome ko je prijavio; nova prijava šalje push adminu odmah.
  Odluka se može upisati i ručno u `odluke_prijava` (bez push-a), npr.
  `INSERT OR REPLACE INTO odluke_prijava (vrsta, cilj, prijavio, stanje, komentar, tekst, vreme)
  VALUES ('pitanje', '2797', '<id igrača>', 1, 'Hvala, pitanje je ispravljeno.', '<staro pitanje>', <ms>)`
  (stanje 1 prihvaćena, 2 odbijena; za igrača: vrsta 'igrac', cilj = id prijavljenog). Nova prijava istog
  igrača za isto vraća stanje na „na čekanju”.
- `schema.sql` – tabele u D1 (rezultati, igrači, statistika...). Pitanja NISU u bazi: `scripts/pitanja.mjs`
  pravi `build/pitanja.json` iz `questions.js` i ugrađuje ga u Worker (`src/banka.ts`, `src/pitanja.ts`).
  Id pitanja je trajan i čuva se u `pitanja-id.json` (otisak teksta → id). Posle dodavanja pitanja u
  `questions.js` pokreni `npm run pitanja` i uključi `pitanja-id.json` u commit; bez toga testovi i
  postavljanje padaju.

Lokalno:

```
npm ci
npx wrangler d1 execute kviz --local --file schema.sql
npm run pitanja
npx wrangler dev
```

## Dart Chat

Direktna veza sa Dart Chatom je ukinuta 2026-11-28. Stare putanje `/api/dartchat/*` vraćaju 410.
Pozivnica je običan link `https://kviz.dartbyte.app/i/KOD` (stari `kviz.dartchat.trade` i dalje radi) i deli se iz bilo koje aplikacije.

Postavljanje radi `.github/workflows/server.yml` na main grani (tajna
`CLOUDFLARE_API_TOKEN`).

## Statistika mejlom

`src/izvestaj.ts` šalje vlasniku statistiku u 8:00 (beogradsko vreme, isti cron kao jutarnji push):
dnevnu svaki dan, nedeljnu ponedeljkom (prošla nedelja) i mesečnu 1. u mesecu (prošli mesec).
Šalje se besplatno preko Cloudflare Email Routing-a (binding `MEJL`, pošiljalac `kviz@dartbyte.app`).

Podešavanja u Cloudflare-u (ne u repou):
- Email Routing uključen na `dartbyte.app`, a adresa primaoca potvrđena u *Destination addresses*.
- Tajna `IZVESTAJ_ZA`: adresa primaoca (više njih zarezom). Bez nje se ništa ne šalje.
- Opciono tajna `CF_ANALITIKA`: API token sa *Account Analytics: Read*, za potrošnju D1 i Worker-a u izveštaju.

Proba: `POST /api/izvestaj/proba?vrsta=dnevni|nedeljni|mesecni` (ide samo na `IZVESTAJ_ZA`, najviše 3 puta dnevno).

## Analitika

`src/analitika.ts`: aplikacija šalje `POST /api/analitika {platforma, dogadjaji: [...], dnevno}`.
Događaji (spisak `DOGADJAJI_APLIKACIJE`: prvo pokretanje, uvod, profil, prva partija, deljenje linkova,
otvaranje linkom, prijava) idu u tabelu `dogadjaji` kao dnevni zbirovi, bez podataka po osobi.
`dnevno: true` (prvo otvaranje u danu, sa nalogom) upisuje red u `aktivnost` (igrač + dan), za
zadržavanje D1/D7/D30. Server sam broji posete stranica pozivnica (`poseta_i/p/d`) i instalacije
preko poziva (`instalacija_preko_poziva`, kad `/api/odlozeni` nađe poziv). Sve to je u odeljcima
„Rast i zadržavanje” i „Pozivi i deljenje” jutarnjeg mejla. Isti događaji iz aplikacije idu i u
Firebase Analytics (projekat `kviz-push`), gde su ekrani, sesije i uređaji.

## WebSocket poruke

Klijent šalje: `spreman {da}`, `opcije {vreme, brojPitanja, oblasti}` (moderator),
`prozovi` (moderator), `pokreni` (moderator), `odgovor {pitanje, izbor}`,
`revans` (moderator), `izadji`. Server šalje `stanje` posle svake promene
(tačan odgovor tek u fazi `otkriveno`).
