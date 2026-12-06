import { describe, expect, it } from "vitest";
import { readFileSync, existsSync } from "node:fs";
import { LIKOVI, STARI_AVATARI, emojiAvatara, proveriAvatar, rastavi } from "../src/avatari";
import { ZNACKE } from "../src/igra";

describe("crtani avatari", () => {
  it("svaki lik ima sliku u aplikaciji i jedinstven id i emoji", () => {
    expect(new Set(LIKOVI.map((l) => l.id)).size).toBe(LIKOVI.length);
    expect(new Set(LIKOVI.map((l) => l.emoji)).size).toBe(LIKOVI.length);
    for (const l of LIKOVI) expect(existsSync(new URL(`../../app/assets/avatari/${l.id}.webp`, import.meta.url)), l.id).toBe(true);
  });

  it("svaka značka otključava tačno jednog lika", () => {
    const sa = LIKOVI.filter((l) => l.znacka).map((l) => l.znacka);
    expect(sa.sort()).toEqual(ZNACKE.map((z) => z.id).sort());
  });

  it("stari emoji avatari imaju svog lika", () => {
    for (const e of STARI_AVATARI) expect(LIKOVI.some((l) => l.emoji === e && !l.znacka), e).toBe(true);
  });

  it("rastavlja i proverava avatar", async () => {
    expect(rastavi("lisica.3")?.lik.id).toBe("lisica");
    expect(rastavi("lisica.8")).toBeNull();
    expect(rastavi("nema.1")).toBeNull();
    expect(emojiAvatara("sova.2")).toBe("🦉");
    expect(emojiAvatara("🦊")).toBe("🦊");
    const bez = async () => [];
    expect(await proveriAvatar("🦊", bez)).toBe("ok");
    expect(await proveriAvatar("panda.7", bez)).toBe("ok");
    expect(await proveriAvatar("orao.1", bez)).toBe("zakljucan");
    expect(await proveriAvatar("orao.1", async () => ["pobeda"])).toBe("ok");
    expect(await proveriAvatar("<b>", bez)).toBe("nepoznat");
    expect(await proveriAvatar(5, bez)).toBe("nepoznat");
  });

  it("aplikacija ima isti spisak likova", () => {
    const dart = readFileSync(new URL("../../app/lib/avatari.dart", import.meta.url), "utf8");
    const app = [...dart.matchAll(/Lik\('([a-z_]+)', '([^']+)', '[^']+', \d(?:, '([a-z0-9]+)')?\)/g)].map((m) => ({
      id: m[1],
      emoji: m[2],
      ...(m[3] ? { znacka: m[3] } : {}),
    }));
    expect(app).toEqual(LIKOVI);
  });
});

describe("isti avatar u sobi", () => {
  it("drugi sa istim likom i bojom dobija drugu boju", async () => {
    const { razlicitAvatar } = await import("../src/avatari");
    expect(razlicitAvatar("lisica.0", ["panda.0"])).toBe("lisica.0");
    expect(razlicitAvatar("lisica.0", ["lisica.0"])).toBe("lisica.1");
    expect(razlicitAvatar("lisica.7", ["lisica.7", "lisica.0"])).toBe("lisica.1");
    expect(razlicitAvatar("🦊", ["🦊"])).toBe("🦊");
  });
});
