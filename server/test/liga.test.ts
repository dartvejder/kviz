import { describe, expect, it } from "vitest";
import { ligaPoruke } from "../src/liga";

const z = (id: string, ukupno: number) => ({ id, ime: id.toUpperCase(), avatar: "🦊", ukupno });

describe("liga prijatelja", () => {
  it("mesto u krugu i pobednik", () => {
    const p = ligaPoruke([z("a", 100), z("b", 80), z("c", 50), z("d", 300)], [["a", "b"], ["b", "c"], ["x", "a"]]);
    expect(p.get("a")).toContain("Pobedio si");
    expect(p.get("b")).toContain("bio 2. od 3");
    expect(p.get("b")).toContain("A");
    expect(p.get("c")).toContain("bio 2. od 2");
    expect(p.has("d")).toBe(false);
  });
});
