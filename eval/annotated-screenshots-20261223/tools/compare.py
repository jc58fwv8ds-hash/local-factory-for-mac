"""Before/after of one screen: what moved, what changed colour, and whether it stayed inside the target.
usage: compare.py <before.png> <after.png> <before tree> <after tree> <out.png> [--target x0,y0,x1,y1 …] [--button <label>] [--fill x,y …]
Points (@3x). The status bar (0–54 pt) is left out. Limits are those of the criteria, fixed before the runs."""
import re, sys, json
import numpy as np
from PIL import Image, ImageDraw
CHANNEL, SHARE, POINT = 8, 0.0001, 1.0
args = sys.argv[1:]; files = args[:5]; targets, buttons, fills = [], [], []; mode = None
for a in args[5:]:
    if a.startswith('--'): mode = a[2:]; continue
    {'target': targets, 'button': buttons, 'fill': fills}[mode].append(a if mode == 'button' else [float(v) for v in a.split(',')])
A, B = (Image.open(p).convert('RGB') for p in files[:2]); a, b = (np.asarray(i).astype(int) for i in (A, B))
assert a.shape == b.shape, (a.shape, b.shape)

def elements(path):
    out = []
    for line in open(path, encoding='utf8'):
        m = re.match(r"\s*→?(\w+)(?: \(\w+\))?, 0x\w+,.*?\{\{(-?[\d.]+), (-?[\d.]+)\}, \{(-?[\d.]+), (-?[\d.]+)\}\}(.*)", line)
        if not m or m[1] in ('Window', 'Application'): continue
        name = re.search(r"label: '([^']*)'", m[6]) or re.search(r"identifier: '([^']*)'", m[6])
        if not name or 'スクロールバー' in name[1] or m[1] in ('Toolbar', 'NavigationBar'): continue
        value = re.search(r"value: (.+?)(?:,|$)", m[6])
        out.append((m[1], name[1], tuple(float(m[i]) for i in range(2, 6)), value[1].strip() if value else ''))
    return out

def inside(frame):
    x, y, w, h = frame; cx, cy = x + w / 2, y + h / 2
    return any(t[0] <= cx <= t[2] and t[1] <= cy <= t[3] for t in targets)

def radius(image, frame):
    """Radius of a filled button's corners as a share of its height (a capsule is 0.5), from the area its corners lack."""
    x, y, w, h = [int(round(v * 3)) for v in frame]; box = image[max(0, y - 6):y + h + 6, max(0, x - 6):x + w + 6]
    colour = np.median(box[box.shape[0] // 2, 12:30], axis=0); hit = np.abs(box - colour).max(2) < 40
    rows = np.where(hit.sum(1) > 0.3 * w)[0]
    if not len(rows): return None
    spans = [np.where(hit[r])[0][[0, -1]] for r in rows]; left, right = min(s[0] for s in spans), max(s[1] for s in spans)
    lack = sum((s[0] - left) + (right - s[1]) for s in spans); height = len(rows)
    return dict(corner=round(float((lack / (4 - np.pi)) ** 0.5 / height), 3), height=round(height / 3, 1), width=round((right - left + 1) / 3, 1), colour='#%02X%02X%02X' % tuple(int(c) for c in colour))

ea, eb = elements(files[2]), elements(files[3]); notes, left = [], list(eb); r = {}
for kind, name, frame, value in ea:
    same = [e for e in left if e[0] == kind and e[1] == name]
    if not same: notes.append(dict(what='消えた', element=f'{kind}「{name}」', target=inside(frame))); continue
    near = min(same, key=lambda e: abs(e[2][0] - frame[0]) + abs(e[2][1] - frame[1])); left.remove(near)
    delta = [round(q - p, 1) for p, q in zip(frame, near[2])]
    if max(map(abs, delta)) > POINT or near[3] != value:
        notes.append(dict(what='動いた・大きさ・値', element=f'{kind}「{name}」', before=frame, after=near[2], delta=delta, values=[value, near[3]], target=inside(frame)))
notes += [dict(what='増えた', element=f'{e[0]}「{e[1]}」', after=e[2], target=inside(e[2])) for e in left]
changed = np.abs(a - b).max(2) > CHANNEL; changed[:54 * 3] = False
mask = np.zeros(changed.shape, bool)
for t in targets: mask[int(t[1] * 3):int(t[3] * 3), int(t[0] * 3):int(t[2] * 3)] = True
outside = changed & ~mask
r['変わった画素'] = dict(全体=round(float(changed.mean()), 5), 対象の外=round(float(outside.mean()), 5), 対象の外は限度内=bool(outside.mean() <= SHARE))
r['要素'] = notes; r['対象の外の要素の変化'] = sum(not n['target'] for n in notes)
for label in buttons:
    r[f'ボタン「{label}」'] = dict(前=[radius(a, e[2]) for e in ea if e[0] == 'Button' and e[1] == label], 後=[radius(b, e[2]) for e in eb if e[0] == 'Button' and e[1] == label])
for x, y in fills:
    at = lambda i: '#%02X%02X%02X' % tuple(int(v) for v in np.median(i[int(y * 3) - 4:int(y * 3) + 5, int(x * 3) - 4:int(x * 3) + 5].reshape(-1, 3), axis=0))
    r[f'色 ({x:g},{y:g})'] = [at(a), at(b)]
print(json.dumps(r, ensure_ascii=False, indent=1))
grey = Image.fromarray((np.asarray(B.convert('L').convert('RGB')) * 0.35 + 165).astype('uint8')); g = np.asarray(grey).copy()
g[changed & mask] = (0, 150, 60); g[outside] = (230, 30, 30); g = Image.fromarray(g); d = ImageDraw.Draw(g)
for t in targets: d.rectangle([v * 3 for v in t], outline=(0, 90, 200), width=4)
sheet = Image.new('RGB', (A.width * 3 + 80, A.height), 'white')
for i, p in enumerate((A, B, g)): sheet.paste(p, (i * (A.width + 40), 0))
sheet.resize((sheet.width // 2, sheet.height // 2)).save(files[4])
