# Seče list crtanih avatara iz ChatGPT-a na pojedinačne slike sa pravom providnošću.
# Upotreba: python3 iseci_avatare.py list-na-beloj.png list-na-crnoj.png lisica,sova,lav,...
# (oba snimka istog lista, iste veličine; izlaz 256x256 PNG, pa u WebP: kvalitet 88)
import sys
import numpy as np
from PIL import Image
w, b, names = sys.argv[1], sys.argv[2], sys.argv[3].split(',')
W = np.asarray(Image.open(w).convert('RGB')).astype(np.float32)
B = np.asarray(Image.open(b).convert('RGB')).astype(np.float32)
a = np.clip(1 - (W - B).mean(axis=2) / 255.0, 0, 1)
rgb = np.clip(np.where(a[..., None] > 0.004, B / np.maximum(a[..., None], 0.004), 0), 0, 255)
a[a < 0.03] = 0
im = Image.fromarray(np.dstack([rgb, a * 255]).astype(np.uint8), 'RGBA')
m = a > 0.15
def runs(p, minlen):
    r, s = [], -1
    for i, v in enumerate(p):
        if v > 2 and s < 0: s = i
        if v <= 2 and s >= 0: r.append((s, i)); s = -1
    if s >= 0: r.append((s, len(p)))
    return [z for z in r if z[1] - z[0] > minlen]
rows = runs(m.sum(axis=1), 60)
k = 0
for r0, r1 in rows:
    cs = m[r0:r1].sum(axis=0)
    cols = []
    for c0, c1 in runs(cs, 60):
        if c1 - c0 > 1.45 * (r1 - r0):
            mid = c0 + int((c1 - c0) * 0.35) + int(np.argmin(cs[c0 + int((c1 - c0) * 0.35):c0 + int((c1 - c0) * 0.65)]))
            cols += [(c0, mid), (mid, c1)]
        else:
            cols.append((c0, c1))
    for c0, c1 in cols:
        if k >= len(names): break
        t = im.crop((c0, r0, c1, r1)); t = t.crop(t.getbbox())
        s = max(t.size); c = Image.new('RGBA', (s, s), (0, 0, 0, 0))
        c.paste(t, ((s - t.size[0]) // 2, (s - t.size[1]) // 2))
        c = c.resize((256, 256), Image.LANCZOS)
        if names[k]: c.save(f'./{names[k]}.png'); print(names[k], t.size)
        k += 1
print('rows', rows)
