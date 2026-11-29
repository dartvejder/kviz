import { describe, expect, it } from "vitest";
import { stranicaPozivnice, upitPoziva, wellKnown } from "../src/pozivnica";

describe("pozivnice", () => {
  it("assetlinks navodi paket i oba otiska", async () => {
    const r = wellKnown("/.well-known/assetlinks.json")!;
    const j = (await r.json()) as any[];
    expect(j[0].target.package_name).toBe("rs.kviz.app");
    expect(j[0].target.sha256_cert_fingerprints).toHaveLength(2);
  });
  it("AASA otvara /i/*", async () => {
    const j = (await wellKnown("/.well-known/apple-app-site-association")!.json()) as any;
    expect(j.applinks.details[0].appIDs[0]).toBe("R3UC6PN8CF.rs.kviz.app");
    expect(j.applinks.details[0].components).toEqual([{ "/": "/i/*" }, { "/": "/p/*" }, { "/": "/d/*" }]);
  });
  it("lični link ima svoju stranicu", async () => {
    const r = stranicaPozivnice("/p/abcd2345")!;
    expect(await r.text()).toContain("intent://kviz.dartchat.trade/p/ABCD2345");
    expect(stranicaPozivnice("/p/ABCD0000")).toBeNull();
  });
  it("stranica prikazuje kod velikim slovima", async () => {
    const r = stranicaPozivnice("/i/k7qx2m")!;
    expect(await r.text()).toContain("K7QX2M");
  });
  it("nov igrač dobija TestFlight i prijavu za Play testere", async () => {
    for (const put of ["/i/k7qx2m", "/p/abcd2345"]) {
      const t = await stranicaPozivnice(put)!.text();
      expect(t).toContain("https://testflight.apple.com/join/wsu5cUPK");
      expect(t).toContain("https://play.google.com/apps/testing/rs.kviz.app");
    }
  });
  it("loš kod nije stranica", () => {
    expect(stranicaPozivnice("/i/<b>xx")).toBeNull();
    expect(stranicaPozivnice("/i/IIIIII")).toBeNull();
  });
});

describe("parametri poziva", () => {
  it("prenosi samo od i ispravan lični kod", () => {
    expect(upitPoziva("?od=ab-12&l=abcd2345&x=<script>")).toBe("?od=ab-12&l=ABCD2345");
    expect(upitPoziva("?od=<b>&l=ABCD0000")).toBe("");
    expect(upitPoziva("")).toBe("");
  });
  it("intent na stranici sobe nosi od i l", async () => {
    const r = stranicaPozivnice("/i/K7QX2M", "?od=ab-12&l=ABCD2345")!;
    expect(await r.text()).toContain("intent://kviz.dartchat.trade/i/K7QX2M?od=ab-12&l=ABCD2345#Intent");
  });
});
