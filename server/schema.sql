-- Kviz baza (D1). Tabele pitanja i uvoz se više ne koriste (od 2026-11-29 pitanja su ugrađena
-- u Worker, vidi scripts/pitanja.mjs); ostaju u bazi samo kao arhiva starog uvoza.
CREATE TABLE IF NOT EXISTS pitanja (
  id INTEGER PRIMARY KEY,
  oblast TEXT NOT NULL,
  tekst TEXT NOT NULL,
  tacan TEXT NOT NULL,
  netacan1 TEXT NOT NULL,
  netacan2 TEXT NOT NULL,
  netacan3 TEXT NOT NULL,
  kljuc TEXT NOT NULL UNIQUE          -- normalizovan tekst, da id ostane isti pri ponovnom uvozu
);
CREATE INDEX IF NOT EXISTS pitanja_oblast ON pitanja(oblast);

-- Otisak poslednjeg uvoza pitanja, da se isti sadržaj ne uvozi ponovo.
CREATE TABLE IF NOT EXISTS uvoz (
  kljuc TEXT PRIMARY KEY,
  vrednost TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS igraci (
  id TEXT PRIMARY KEY,
  token_hash TEXT NOT NULL,
  ime TEXT NOT NULL,
  avatar TEXT NOT NULL,
  napravljen INTEGER NOT NULL,
  -- Zemlja pri pravljenju naloga (Cloudflare, po IP adresi; adresa se ne čuva). Na postojećoj bazi dodaje server.yml.
  zemlja TEXT
);

-- Koja pitanja je igrač već video, da se ne ponavljaju.
CREATE TABLE IF NOT EXISTS odigrano (
  igrac_id TEXT NOT NULL,
  pitanje_id INTEGER NOT NULL,
  PRIMARY KEY (igrac_id, pitanje_id)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS igre (
  id TEXT PRIMARY KEY,
  soba TEXT NOT NULL,
  pocetak INTEGER NOT NULL,
  kraj INTEGER NOT NULL,
  broj_pitanja INTEGER NOT NULL,
  -- Istorija partija (2026-12-02): soba | brza | izazov | sam | duel; pitanja = JSON [[id, "red"], ...]
  -- (red: za svako mesto u izmešanim opcijama originalni broj iz banke, 0 = tačan); podaci = JSON
  -- (vreme, dan izazova, nadimci u brzoj igri, senka). Na postojećoj bazi kolone dodaje server.yml.
  vrsta TEXT,
  pitanja TEXT,
  podaci TEXT
);

CREATE TABLE IF NOT EXISTS rezultati (
  igra_id TEXT NOT NULL,
  igrac_id TEXT NOT NULL,
  poeni INTEGER NOT NULL,
  tacnih INTEGER NOT NULL,
  kraj INTEGER NOT NULL,
  -- Platforma (android/ios) i build aplikacije igrača; na postojećoj bazi kolone dodaje
  -- korak "Nove kolone" u .github/workflows/server.yml.
  platforma TEXT,
  build INTEGER,
  -- Izbor po pitanju (cifra 0-3 = mesto u izmešanim opcijama, "-" = bez odgovora), za istoriju partija.
  odgovori TEXT,
  PRIMARY KEY (igra_id, igrac_id)
);
CREATE INDEX IF NOT EXISTS rezultati_kraj ON rezultati(kraj);
CREATE INDEX IF NOT EXISTS rezultati_igrac ON rezultati(igrac_id);

-- Statistika igrača po oblastima (zbir svih partija).
CREATE TABLE IF NOT EXISTS statistika (
  igrac_id TEXT NOT NULL,
  oblast TEXT NOT NULL,
  tacnih INTEGER NOT NULL,
  ukupno INTEGER NOT NULL,
  PRIMARY KEY (igrac_id, oblast)
) WITHOUT ROWID;

-- Dnevni izazov: jedan pokušaj dnevno po igraču.
CREATE TABLE IF NOT EXISTS izazov (
  igrac_id TEXT NOT NULL,
  dan TEXT NOT NULL,
  poeni INTEGER NOT NULL,
  tacnih INTEGER NOT NULL,
  kraj INTEGER NOT NULL,
  PRIMARY KEY (dan, igrac_id)
) WITHOUT ROWID;

-- Nalozi Google Play robota (Firebase Test Lab, pre-launch izveštaj): ne prikazuju se na top listama.
CREATE TABLE IF NOT EXISTS roboti (
  igrac_id TEXT PRIMARY KEY,
  vreme INTEGER NOT NULL
) WITHOUT ROWID;

-- Prijave loših pitanja (jedna po igraču i pitanju; nova zamenjuje staru).
CREATE TABLE IF NOT EXISTS prijave (
  pitanje_id INTEGER NOT NULL,
  igrac_id TEXT NOT NULL,
  razlog TEXT NOT NULL,
  napomena TEXT NOT NULL DEFAULT '',
  vreme INTEGER NOT NULL,
  PRIMARY KEY (pitanje_id, igrac_id)
) WITHOUT ROWID;

-- Uspeh svih igrača po pitanju: od toga se računa težina (lako / srednje / teško).
CREATE TABLE IF NOT EXISTS pitanja_stat (
  pitanje_id INTEGER PRIMARY KEY,
  tacnih INTEGER NOT NULL,
  ukupno INTEGER NOT NULL
);

-- Osvojene značke (spisak značaka je u src/igra.ts, ZNACKE).
CREATE TABLE IF NOT EXISTS znacke (
  igrac_id TEXT NOT NULL,
  znacka TEXT NOT NULL,
  vreme INTEGER NOT NULL,
  PRIMARY KEY (igrac_id, znacka)
) WITHOUT ROWID;

-- Pozivi prijateljima u sobu (važe 24 sata, dok soba traje).
CREATE TABLE IF NOT EXISTS pozivi (
  kome TEXT NOT NULL,
  kod TEXT NOT NULL,
  od TEXT NOT NULL,
  vreme INTEGER NOT NULL,
  PRIMARY KEY (kome, kod)
) WITHOUT ROWID;

-- Prijava preko Google/Apple naloga (opciona): koji nalog provajdera čuva koji Kviz nalog.
CREATE TABLE IF NOT EXISTS veze_naloga (
  provajder TEXT NOT NULL,            -- google | apple
  sub TEXT NOT NULL,                  -- stalni ID korisnika kod provajdera (mejl se ne čuva)
  igrac_id TEXT NOT NULL,
  povezan INTEGER NOT NULL,
  PRIMARY KEY (provajder, sub)
) WITHOUT ROWID;
CREATE UNIQUE INDEX IF NOT EXISTS veze_naloga_igrac ON veze_naloga(igrac_id, provajder);

-- Dodatni tokeni istog igrača (drugi telefon posle prijave), po SHA-256 otisku.
CREATE TABLE IF NOT EXISTS tokeni (
  hash TEXT PRIMARY KEY,
  igrac_id TEXT NOT NULL,
  napravljen INTEGER NOT NULL
) WITHOUT ROWID;

-- Push ključevi (FCM) telefona, za jutarnju poruku sa rezultatom izazova.
-- Upisuje se samo kad se ključ promeni ili jednom nedeljno, da se štede D1 upisi.
CREATE TABLE IF NOT EXISTS push_kljucevi (
  token TEXT PRIMARY KEY,
  igrac_id TEXT NOT NULL,
  platforma TEXT NOT NULL,
  azuriran INTEGER NOT NULL
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS push_kljucevi_igrac ON push_kljucevi(igrac_id);

-- Krug prijatelja. Od 2026-12-06 SVA prijateljstva su ovde (prihvaćen zahtev, uzajamno dodavanje posle
-- partije, lični link/kod); zajednička partija više ne pravi prijatelja. Uvek a < b, jedan red po paru.
-- izvor: 'licni' (lični link/kod, za dnevni limit), 'zahtev', 'partije' (prepisano iz starih partija).
-- Na postojećoj bazi kolonu izvor dodaje korak "Nove kolone" u .github/workflows/server.yml.
CREATE TABLE IF NOT EXISTS prijateljstva (
  a TEXT NOT NULL,
  b TEXT NOT NULL,
  vreme INTEGER NOT NULL,
  izvor TEXT,
  PRIMARY KEY (a, b)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS prijateljstva_b ON prijateljstva(b);

-- Raskinuta vidljivost: "ko" je uklonio (ili blokirao, blok = 1) igrača "sa". Važi u oba smera
-- (ne vide se ni jedan drugom), a zajednička partija je ne poništava; samo novi link.
CREATE TABLE IF NOT EXISTS raskidi (
  ko TEXT NOT NULL,
  sa TEXT NOT NULL,
  blok INTEGER NOT NULL,
  vreme INTEGER NOT NULL,
  PRIMARY KEY (ko, sa)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS raskidi_sa ON raskidi(sa);

-- Lični link "Dodaj me u Kviz" (kviz.dartchat.trade/p/KOD). Kod je tajan, nije id igrača.
CREATE TABLE IF NOT EXISTS licni_linkovi (
  kod TEXT PRIMARY KEY,
  igrac_id TEXT NOT NULL UNIQUE
) WITHOUT ROWID;

-- Prijave igrača (uvredljivo ime i sl.), jedna po paru; čitaju se iz D1 konzole.
CREATE TABLE IF NOT EXISTS prijave_igraca (
  igrac_id TEXT NOT NULL,
  prijavio TEXT NOT NULL,
  razlog TEXT NOT NULL,
  napomena TEXT NOT NULL DEFAULT '',
  vreme INTEGER NOT NULL,
  PRIMARY KEY (igrac_id, prijavio)
) WITHOUT ROWID;

-- Push koji je igrač isključio (vrsta: izazov | pozivi). Nema reda = uključeno.
CREATE TABLE IF NOT EXISTS push_iskljuceno (
  igrac_id TEXT NOT NULL,
  vrsta TEXT NOT NULL,
  PRIMARY KEY (igrac_id, vrsta)
) WITHOUT ROWID;

-- Brza igra sa nepoznatima: partije iz nasumičnih soba ne prave prijateljstvo (vidi KRUG u src/krug.ts).
CREATE TABLE IF NOT EXISTS nasumicne_igre (
  igra_id TEXT PRIMARY KEY
) WITHOUT ROWID;

-- Zahtevi za prijateljstvo (posle brze igre). Jedan po paru, zauvek: stanje 0 čeka, 1 prihvaćen, 2 odbijen.
CREATE TABLE IF NOT EXISTS zahtevi (
  od TEXT NOT NULL,
  kome TEXT NOT NULL,
  stanje INTEGER NOT NULL,
  vreme INTEGER NOT NULL,
  PRIMARY KEY (od, kome)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS zahtevi_kome ON zahtevi(kome, stanje);

-- Zabranjeni nalozi (odluka admina posle prijava, upisuje se iz D1 konzole): ne mogu da igraju ni da prave sobe,
-- ali mogu da obrišu nalog.
CREATE TABLE IF NOT EXISTS zabrane (
  igrac_id TEXT PRIMARY KEY,
  razlog TEXT NOT NULL DEFAULT '',
  vreme INTEGER NOT NULL
) WITHOUT ROWID;

-- Sakrivena imena (3 prijave za ime ili odluka admina): staro ime ostaje za pregled, reseno = 1 kad igrač izabere novo.
CREATE TABLE IF NOT EXISTS preimenovanja (
  igrac_id TEXT NOT NULL,
  staro_ime TEXT NOT NULL,
  vreme INTEGER NOT NULL,
  reseno INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (igrac_id, vreme)
) WITHOUT ROWID;

-- Odluka moderatora o prijavi (pitanja ili igrača), vidi je igrač u "Moje prijave".
-- vrsta: pitanje | igrac; cilj: id pitanja (kao tekst) ili id prijavljenog igrača; prijavio: ko je prijavio.
-- stanje: 1 prihvaćena, 2 odbijena. tekst: staro pitanje, ako je ispravljeno (novi tekst dobija novi id).
-- Odluka važi dok igrač ne pošalje noviju prijavu za isto (tada je opet na čekanju).
CREATE TABLE IF NOT EXISTS odluke_prijava (
  vrsta TEXT NOT NULL,
  cilj TEXT NOT NULL,
  prijavio TEXT NOT NULL,
  stanje INTEGER NOT NULL,
  komentar TEXT NOT NULL DEFAULT '',
  tekst TEXT NOT NULL DEFAULT '',
  vreme INTEGER NOT NULL,
  PRIMARY KEY (vrsta, cilj, prijavio)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS prijave_po_igracu ON prijave(igrac_id);
CREATE INDEX IF NOT EXISTS prijave_igraca_prijavio ON prijave_igraca(prijavio);

-- Stari nadimak za brzu igru sa liste (server/src/nadimci.ts); važi dok igrač ne potvrdi javno ime.
CREATE TABLE IF NOT EXISTS nadimci (
  igrac_id TEXT PRIMARY KEY,
  nadimak TEXT NOT NULL
) WITHOUT ROWID;

-- Jedno ime za sve (od 12/2026, src/ime.ts): red postoji kad je igrač potvrdio da igraci.ime vide svi
-- (i nepoznati). pravila = verzija prihvaćenih pravila ponašanja, potvrdjeno = kad, promena = poslednja
-- dobrovoljna promena imena (najviše jednom u 24 h; prijave se broje samo za ime posle nje).
-- Kockica nudi samo ime koje niko nema: jedan upit "ime IN (8 kandidata)" ide preko ovog indeksa.
CREATE INDEX IF NOT EXISTS igraci_ime ON igraci(ime);
CREATE TABLE IF NOT EXISTS imena (
  igrac_id TEXT PRIMARY KEY,
  pravila INTEGER NOT NULL,
  potvrdjeno INTEGER NOT NULL,
  promena INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID;

-- Obaveštenja u aplikaciji (zvonce): kopija push-eva o događajima (vidi server/src/poruke.ts).
-- Isti tag zamenjuje staru poruku (i opet je nepročitana); brišu se posle 30 dana (jutarnji cron).
-- procitano = 1 kad igrač dodirne poruku u listi ili push, ili "Označi sve kao pročitano".
CREATE TABLE IF NOT EXISTS poruke (
  igrac_id TEXT NOT NULL,
  tag TEXT NOT NULL,
  naslov TEXT NOT NULL,
  tekst TEXT NOT NULL,
  podaci TEXT NOT NULL DEFAULT '{}',
  vreme INTEGER NOT NULL,
  procitano INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (igrac_id, tag)
) WITHOUT ROWID;

-- Igra protiv senke: snimak brze igre ili partije "Igraj sam" (pitanja, odgovori i vremena) za igrača
-- koji ne nađe protivnika. Prikazuje se samo nadimak i avatar. Brišu se posle 30 dana (jutarnji cron).
-- odgovori: JSON [[original 0-3 ili -1, ms], ...]; original 0 = tačan, 1-3 netačni redom iz banke.
CREATE TABLE IF NOT EXISTS senke (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  igrac_id TEXT NOT NULL,
  nadimak TEXT NOT NULL,
  avatar TEXT NOT NULL,
  pitanja TEXT NOT NULL,
  odgovori TEXT NOT NULL,
  vreme INTEGER NOT NULL,
  poeni INTEGER NOT NULL,
  kraj INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS senke_kraj ON senke(kraj);

-- Pozivnica otvorena u pregledaču (pre instalacije): otisak IP adrese -> link, važi 2 sata.
CREATE TABLE IF NOT EXISTS odlozeni (
  ip TEXT PRIMARY KEY,
  put TEXT NOT NULL,
  vreme INTEGER NOT NULL
) WITHOUT ROWID;

-- Pitanja dnevnog izazova, upisana prvi put u danu (da ih prijava tokom dana ne promeni).
CREATE TABLE IF NOT EXISTS izazov_pitanja (
  dan TEXT PRIMARY KEY,
  pitanja TEXT NOT NULL
);

-- Dueli "Izazovi prijatelje": koga sam izazvao na svoj snimak (senke.id) i njegov rezultat kad odigra.
-- Isti red nastaje i kad neko odigra duel preko linka. Brišu se zajedno sa snimkom (30 dana).
CREATE TABLE IF NOT EXISTS dueli (
  snimak INTEGER NOT NULL,
  igrac_id TEXT NOT NULL,
  poslat INTEGER NOT NULL,
  poeni INTEGER,
  odigran INTEGER,
  PRIMARY KEY (snimak, igrac_id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS dueli_igrac ON dueli(igrac_id);

-- Analitika (2026-12-06): dnevni zbirovi događaja, bez podataka po osobi (otvaranja posle instalacije,
-- uvod, deljenje linkova, posete pozivnica). Čita ih jutarnji izveštaj mejlom (src/izvestaj.ts).
CREATE TABLE IF NOT EXISTS dogadjaji (
  dan TEXT NOT NULL,
  ime TEXT NOT NULL,
  platforma TEXT NOT NULL,
  broj INTEGER NOT NULL,
  PRIMARY KEY (dan, ime, platforma)
) WITHOUT ROWID;

-- Dani kad je igrač otvorio aplikaciju (jedan red po igraču i danu), za zadržavanje igrača D1/D7/D30.
-- Briše se sa nalogom; redovi stariji od 400 dana brišu se u jutarnjem cron-u.
CREATE TABLE IF NOT EXISTS aktivnost (
  igrac_id TEXT NOT NULL,
  dan TEXT NOT NULL,
  platforma TEXT NOT NULL,
  zemlja TEXT,
  PRIMARY KEY (igrac_id, dan)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS aktivnost_dan ON aktivnost(dan);

-- Privatni nadimak prijatelja ("Ana sestra"): vidi ga samo onaj ko ga je dao (ko), za igrača sa.
CREATE TABLE IF NOT EXISTS oznake (
  ko TEXT NOT NULL,
  sa TEXT NOT NULL,
  tekst TEXT NOT NULL,
  PRIMARY KEY (ko, sa)
) WITHOUT ROWID;

-- Push koji je igrač sam uključio (podrazumevano isključen): 'ulazak' = "prijatelj je otvorio Kviz".
CREATE TABLE IF NOT EXISTS push_ukljuceno (
  igrac_id TEXT NOT NULL,
  vrsta TEXT NOT NULL,
  PRIMARY KEY (igrac_id, vrsta)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS push_ukljuceno_vrsta ON push_ukljuceno(vrsta);

-- Jednokratne izmene podataka (ova datoteka se izvršava pri svakom postavljanju servera).
CREATE TABLE IF NOT EXISTS migracije (
  ime TEXT PRIMARY KEY,
  vreme INTEGER NOT NULL
) WITHOUT ROWID;

-- 2026-12-06: do sada je prijatelj bio i svako sa kim si odigrao partiju u sobi sa društvom (računalo
-- se iz rezultati). Ti parovi se jednom prepisuju u prijateljstva, da niko ne izgubi prijatelje; raskidi
-- i dalje važe (KRUG ih filtrira). Posle ovoga zajednička partija pravi samo "nedavnog igrača".
INSERT OR IGNORE INTO prijateljstva (a, b, vreme)
  SELECT m.igrac_id, o.igrac_id, MAX(o.kraj)
  FROM rezultati m JOIN rezultati o ON o.igra_id = m.igra_id AND o.igrac_id > m.igrac_id
  WHERE m.igra_id NOT IN (SELECT igra_id FROM nasumicne_igre)
    AND NOT EXISTS (SELECT 1 FROM migracije WHERE ime = 'prijatelji-iz-partija')
  GROUP BY m.igrac_id, o.igrac_id;
INSERT OR IGNORE INTO migracije (ime, vreme) VALUES ('prijatelji-iz-partija', CAST(unixepoch('subsec') * 1000 AS INTEGER));
