/** Nedeljna liga prijatelja: ko je gde završio prošle nedelje u svom krugu (za ponedeljak uveče). */

export interface ZbirNedelje {
  id: string;
  ime: string;
  avatar: string;
  ukupno: number;
}

/**
 * Za svakog igrača koji je igrao prošle nedelje i ima bar jednog prijatelja koji je takođe igrao:
 * tekst sa njegovim mestom u krugu i pobednikom. [parovi]: prijateljstva i zajedničke partije.
 */
export function ligaPoruke(zbirovi: ZbirNedelje[], parovi: [string, string][]): Map<string, string> {
  const poId = new Map(zbirovi.map((z) => [z.id, z]));
  const krug = new Map<string, Set<string>>();
  for (const [a, b] of parovi) {
    if (a === b || !poId.has(a) || !poId.has(b)) continue;
    if (!krug.has(a)) krug.set(a, new Set());
    if (!krug.has(b)) krug.set(b, new Set());
    krug.get(a)!.add(b);
    krug.get(b)!.add(a);
  }
  const poruke = new Map<string, string>();
  for (const [id, drugi] of krug) {
    const grupa = [id, ...drugi].map((x) => poId.get(x)!).sort((x, y) => y.ukupno - x.ukupno);
    const ja = poId.get(id)!;
    const mesto = grupa.filter((z) => z.ukupno > ja.ukupno).length + 1;
    const prvi = grupa[0];
    poruke.set(
      id,
      mesto === 1
        ? `Pobedio si u ligi prijatelja prošle nedelje (${ja.ukupno} poena, ${grupa.length} igrača)! 🏆 Odbrani titulu.`
        : `Prošle nedelje si bio ${mesto}. od ${grupa.length} u ligi prijatelja, pobedio je ${prvi.avatar} ${prvi.ime}. Nova nedelja počinje!`,
    );
  }
  return poruke;
}
