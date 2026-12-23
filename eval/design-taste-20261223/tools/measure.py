"""What the list screen of the app measures, set against both rule tables (S1–S9, P1–P9) of the criteria.
usage: measure.py <list.png> <list tree> <plant name> <button label>
Points (@3x). Typeface (S6, P3) and the weight of the headings are judged by eye on the picture and by the code; they are
printed as "見る"."""
import re, sys, json
from collections import deque
import numpy as np
from PIL import Image
im = np.asarray(Image.open(sys.argv[1]).convert('RGB')).astype(int); H, W, _ = im.shape; name, button = sys.argv[3], sys.argv[4]

def lab(c):
    c = np.asarray(c, float) / 255; c = np.where(c > 0.04045, ((c + 0.055) / 1.055) ** 2.4, c / 12.92)
    xyz = c @ np.array([[0.4124, 0.2126, 0.0193], [0.3576, 0.7152, 0.1192], [0.1805, 0.0722, 0.9505]]) / np.array([0.95047, 1, 1.08883])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)
de = lambda a, b: round(float(np.linalg.norm(lab(a) - lab(b))), 1)
hx = lambda c: '#%02X%02X%02X' % tuple(int(v) for v in c); un = lambda s: [int(s[i:i + 2], 16) for i in (1, 3, 5)]

found = []
for line in open(sys.argv[2], encoding='utf8'):
    m = re.match(r"\s*→?(\w+)(?: \(\w+\))?, 0x\w+,.*?\{\{(-?[\d.]+), (-?[\d.]+)\}, \{(-?[\d.]+), (-?[\d.]+)\}\}.*label: '([^']*)'", line)
    if m and m[1] in ('StaticText', 'Button'): found.append((m[1], m[6], [float(m[i]) for i in range(2, 6)]))
text = next(f for k, n, f in found if n == name and k == 'StaticText'); press = next(f for k, n, f in found if k == 'Button' and n == button)

body = im[54 * 3:]; keys, counts = np.unique(body.reshape(-1, 3), axis=0, return_counts=True); order = counts.argsort()[::-1]
ground = keys[order[0]]; r = {'地': [hx(ground), round(counts[order[0]] / counts.sum(), 3)], '多い色': [[hx(keys[i]), round(counts[i] / counts.sum(), 4)] for i in order[:8]]}

def region(x, y, limit=6):
    """The surface around a point: its colour, box, and corner radius from what its corners lack."""
    c = np.median(im[y - 3:y + 4, x - 3:x + 4].reshape(-1, 3), axis=0); hit = np.abs(im - c).max(2) <= limit
    seen = np.zeros((H, W), bool); seen[y, x] = True; queue = deque([(y, x)])
    while queue:
        j, i = queue.popleft()
        for a, b in ((j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)):
            if 0 <= a < H and 0 <= b < W and hit[a, b] and not seen[a, b]: seen[a, b] = True; queue.append((a, b))
    rows, cols = np.where(seen.any(1))[0], np.where(seen.any(0))[0]; y0, y1, x0, x1 = rows[0], rows[-1], cols[0], cols[-1]
    q = min(y1 - y0, x1 - x0) // 2; lack = 0
    for fy in (0, 1):
        for k in range(q):
            row = np.where(seen[y1 - k if fy else y0 + k])[0]
            if len(row): lack += (row[0] - x0) + (x1 - row[-1])
    radius = (lack / (4 - np.pi)) ** 0.5 / 3
    return dict(色=c, 枠=[x0 / 3, y0 / 3, (x1 + 1) / 3, (y1 + 1) / 3], 角=round(float(radius), 1))

def border(box, c):
    """Crossing the left edge halfway up: a line is a run that is neither the surface nor what lies outside it."""
    y = int((box[1] + box[3]) / 2 * 3); x = int(box[0] * 3); outer = im[y, max(0, x - 30)]
    strip = im[y, max(0, x - 30):x + 6]; run = [p for p in strip if np.abs(p - outer).max() > 6 and np.abs(p - c).max() > 6]
    return dict(幅pt=round(len(run) / 3, 2), 色=hx(np.median(run, axis=0)) if run else None, 外=hx(outer))

card = region(int((text[0] - 4) * 3), int((text[1] + text[3] / 2) * 3)); box = card['枠']
r['カード'] = dict(面=hx(card['色']), 枠=[round(v, 1) for v in box], 角pt=card['角'], 線=border(box, card['色']), 左の余白pt=round(text[0] - box[0], 1), 地との差=de(card['色'], ground))
b = region(int((press[0] + 6) * 3), int((press[1] + press[3] / 2) * 3)); h = b['枠'][3] - b['枠'][1]
r['ボタン'] = dict(面=hx(b['色']), 角pt=b['角'], 高さ=round(h, 1), 角の割合=round(b['角'] / h, 3))
x, y, w, hh = [int(v * 3) for v in text]; glyph = im[y:y + hh, x:x + w].reshape(-1, 3); dark = glyph[glyph.sum(1).argsort()[:max(20, len(glyph) // 100)]]
ink = np.median(dark, axis=0); r['文字'] = hx(ink); sizes = {n: f[3] for k, n, f in found if k == 'StaticText'}; r['文字の高さpt'] = sizes
pink = float((np.linalg.norm(lab(body[::2, ::2]) - lab(un('#FF90E8')), axis=-1) <= 10).mean())
# A blurred shadow is a slow slope below the card: more than two steps of colour between the card and the ground.
xm = int((box[0] + box[2]) / 2 * 3); below = im[int(box[3] * 3):int(box[3] * 3) + 60, xm]; far = below[-1]
slope = int(sum(3 < np.abs(p - far).max() for p in below)); r['カードの下の色の移り'] = dict(画素=slope, 値=[hx(p) for p in below[::6]])

def drawn(f):
    """Where a word is seen to begin: the part's own box leaves out the indent of a title, so it is looked for in the picture."""
    x, y, w, hh = [int(v * 3) for v in f]; area = im[y:y + hh, x:x + w]; ground_there = np.median(area.reshape(-1, 3), axis=0)
    cols = np.where((np.abs(area - ground_there).max(2) > 60).any(0))[0]; return (x + cols[0]) / 3 if len(cols) else f[0]
left = min(box[0], *(drawn(f) for k, n, f in found if k == 'StaticText' and f[0] > 0)); r['左右の余白pt'] = round(float(left), 1)
r['題名の左端pt'] = {n: round(float(drawn(f)), 1) for k, n, f in found if k == 'StaticText' and f[1] < 200 and f[3] >= 20}
line = r['カード']['線']; ok = lambda v: '○' if v else '×'
r['サイト版'] = {'S1 地': ok(de(ground, un('#F4F4F0')) <= 4), 'S2 カード': ok(de(card['色'], (255,) * 3) <= 4 and 0.5 <= line['幅pt'] <= 2), 'S3 カードの角': ok(20 <= card['角'] <= 28),
    'S4 主ボタン': ok(de(b['色'], (0, 0, 0)) <= 10 and 0 < b['角'] / h <= 0.15), 'S5 差し色': [ok(0.002 <= pink <= 0.15), round(pink, 4)], 'S6 書体': '見る',
    'S7 文字の色': ok(de(ink, (0, 0, 0)) <= 5), 'S8 影': '見る（下の色の移り）', 'S9 余白': ok(text[0] - box[0] >= 20)}
r['PDF版'] = {'P1 地': ok(de(ground, (255,) * 3) <= 4), 'P2 文字の色': ok(de(ink, un('#1A1919')) <= 5), 'P3 書体': '見る', 'P4 太さと大きさ': '見る', 'P5 枠': ok(0 < line['幅pt'] <= 1 and card['角'] <= 2),
    'P6 面': ok(de(card['色'], ground) <= 2), 'P7 主ボタン': ok(de(b['色'], un('#2C1414')) <= 8 and b['角'] <= 2), 'P8 影': '見る（下の色の移り）', 'P9 余白': ok(24 <= left <= 48)}
print(json.dumps(r, ensure_ascii=False, indent=1))
