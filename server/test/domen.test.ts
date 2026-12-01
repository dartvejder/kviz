import { describe, expect, it } from "vitest";
import { domenZa, pocetna, stranicaPozivnice } from "../src/pozivnica";

describe("domen kviz.dartbyte.app", () => {
  it("server vraća linkove na domenu na koji je stigao zahtev", () => {
    expect(domenZa("kviz.dartbyte.app")).toBe("kviz.dartbyte.app");
    expect(domenZa("kviz.dartchat.trade")).toBe("kviz.dartchat.trade");
    expect(domenZa("kviz-server.workers.dev")).toBe("kviz.dartchat.trade");
  });
  it("Android dugme koristi stari domen (otvara ga svaka verzija)", async () => {
    const t = await stranicaPozivnice("/i/K7QX2M", "", { faza: "cekaonica" }, false, true)!.text();
    expect(t).toContain("intent://kviz.dartchat.trade/i/K7QX2M#Intent");
  });
  it("iPhone dugme Otvori samo na novom domenu, ka starom", async () => {
    for (const put of ["/i/K7QX2M", "/p/ABCD2345", "/d/42"]) {
      const nov = await stranicaPozivnice(put, "", { faza: "cekaonica" }, false, true)!.text();
      expect(nov).toContain(`<a class="dugme i" href="https://kviz.dartchat.trade${put}">Otvori Kviz</a>`);
      const star = await stranicaPozivnice(put, "", { faza: "cekaonica" }, false, false)!.text();
      expect(star).not.toContain(`href="https://kviz.dartchat.trade${put}">Otvori Kviz`);
    }
  });
  it("početna ima instalaciju i politiku privatnosti", async () => {
    const t = await pocetna(false).text();
    expect(t).toContain("Kviz opšte kulture");
    expect(t).toContain("https://testflight.apple.com/join/wsu5cUPK");
    expect(t).toContain('href="/privacy"');
  });
});
