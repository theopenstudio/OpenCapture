#!/usr/bin/env python3
"""Makes the landing page's pictures in site/img from two film folders kept outside the repo.

    python -B make-pictures.py --film FILM_DIR --launch LAUNCH_DIR [name ...]

or set OC_FILM_DIR and OC_LAUNCH_DIR. Needs cv2, numpy and Pillow 11+ with AVIF.
FILM_DIR holds build/paper.py, pieces/ and photos/. LAUNCH_DIR holds screens/ and parts/.
Names after the folders make only the groups named: men face photos wall strips tears tiles bits drop screens icons.
"""
import argparse, io, json, os, sys, tempfile
import cv2, numpy as np
from PIL import Image

sys.dont_write_bytecode = True   # the source folders are read only
ap = argparse.ArgumentParser()
ap.add_argument('--film', default=os.environ.get('OC_FILM_DIR'))
ap.add_argument('--launch', default=os.environ.get('OC_LAUNCH_DIR'))
ap.add_argument('groups', nargs='*')
A = ap.parse_args()
if not (A.film and A.launch): ap.error('give --film and --launch')
FILM, LAUNCH = os.path.abspath(A.film), os.path.abspath(A.launch)
sys.path.insert(0, os.path.join(FILM, 'build'))
import paper   # the film's paper stage: cut-outs, rims, printed dots

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'img')
os.makedirs(OUT, exist_ok=True)
TMP = tempfile.TemporaryDirectory()
META = os.path.join(OUT, 'pictures.json')
meta = json.load(open(META)) if os.path.exists(META) else {}

FOREST, CREAM, WHITE, SAND = (44, 96, 70), (239, 230, 210), (246, 244, 240), (222, 196, 154)   # RGB

# ---------- helpers (arrays are RGBA uint8 unless said)
def rgba(bgra):
    return cv2.cvtColor(bgra, cv2.COLOR_BGRA2RGBA)

def read(path):
    a = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    if a is None: sys.exit('missing ' + path)
    if a.ndim == 2: a = cv2.cvtColor(a, cv2.COLOR_GRAY2BGRA)
    if a.shape[2] == 3: a = cv2.cvtColor(a, cv2.COLOR_BGR2BGRA)
    return a

def resize(a, w=None, h=None):
    """scale to a width or a height, weighting colour by alpha so edges get no halo"""
    k = w / a.shape[1] if w else h / a.shape[0]
    size = (w or round(a.shape[1] * k), h or round(a.shape[0] * k))
    how = cv2.INTER_AREA if k < 1 else cv2.INTER_CUBIC
    f = a.astype('f4'); f[..., :3] *= f[..., 3:] / 255
    f = cv2.resize(f, size, interpolation=how)
    al = np.clip(f[..., 3:], 0, 255)
    f[..., :3] = np.where(al > .5, f[..., :3] * 255 / np.maximum(al, .5), 0)
    f[..., 3:] = al
    return np.clip(f + .5, 0, 255).astype('u1')

def bbox(alpha, above=8):
    ys, xs = np.where(alpha > above)
    return int(xs.min()), int(ys.min()), int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1)

def trim(a):
    x, y, w, h = bbox(a[..., 3], 1)
    return a[y:y + h, x:x + w]

def pad(a, m):
    return cv2.copyMakeBorder(a, m, m, m, m, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0))

def shadow_alpha(al, off, sigma, strength):
    """light from the top left: the paper's shape, moved down and right, blurred"""
    M = np.float32([[1, 0, off[0]], [0, 1, off[1]]])
    s = cv2.warpAffine(al.astype('f4') / 255, M, (al.shape[1], al.shape[0]))
    return cv2.GaussianBlur(s, (0, 0), sigma) * strength

def over_shadow(a, s):
    ap_ = a[..., 3].astype('f4') / 255
    out = ap_ + s * (1 - ap_)
    col = a[..., :3] * (ap_ / np.maximum(out, 1e-4))[..., None]
    return np.dstack([np.clip(col + .5, 0, 255), np.clip(out * 255 + .5, 0, 255)]).astype('u1')

def shade_params(a, strength=.36):
    k = float(np.clip(max(a.shape[:2]) / 900, .55, 1.15))
    return (round(7 * k), round(9 * k)), 8.5 * k, strength

def shadowed(a, strength=.36, params=None, margin=None):
    """bake the shadow with just enough margin; returns picture and the paper's box"""
    a = trim(a)
    off, sigma, strength = params or shade_params(a, strength)
    m = margin or int(np.ceil(max(off) + 2.6 * sigma))
    a = pad(a, m)
    out = over_shadow(a, shadow_alpha(a[..., 3], off, sigma, strength))
    paper_box = bbox(a[..., 3])
    x, y, w, h = bbox(out[..., 3], 1)
    if margin: return out, list(paper_box)
    return out[y:y + h, x:x + w], [paper_box[0] - x, paper_box[1] - y, paper_box[2], paper_box[3]]

def encode(a, q, sub='4:2:0'):
    a = a.copy()
    if a.shape[2] == 4:
        a[a[..., 3] == 0, :3] = 0
        if a[..., 3].min() == 255: a = a[..., :3]
    b = io.BytesIO()
    Image.fromarray(a).save(b, 'AVIF', quality=q, subsampling=sub, speed=3)
    return b.getvalue()

def note_meta(name, a, box, data):
    meta[name] = {'w': a.shape[1], 'h': a.shape[0], 'box': [int(v) for v in (box or (0, 0, a.shape[1], a.shape[0]))], 'bytes': len(data)}

def save(name, a, box=None, q=62, kb=None, floor=42, sub='4:2:0'):
    """AVIF; if it is over kb, lower the quality step by step"""
    data = encode(a, q, sub)
    while kb and len(data) > kb * 1000 and q > floor:
        q -= 3; data = encode(a, q, sub)
    open(os.path.join(OUT, name + '.avif'), 'wb').write(data)
    note_meta(name, a, box, data)
    print(f'{name:18s} {a.shape[1]}x{a.shape[0]} q{q} {len(data) / 1000:.1f} kB')

def save_png(name, a):
    path = os.path.join(OUT, name + '.png')
    Image.fromarray(a).save(path, optimize=True)
    note_meta(name, a, None, open(path, 'rb').read())

def printed(path, **kw):
    """paper.piece() as a plain RGBA picture (it returns premultiplied, cropped levels)"""
    (levels, x, y, w, h), _ = paper.piece(path, **kw)
    top = levels[0]
    al = top[..., 3:].astype('f4')
    col = np.where(al > 0, np.minimum(top[..., :3] * 255. / np.maximum(al, 1), 255), 0)
    return rgba(np.dstack([col + .5, al]).astype('u1'))

# ---------- 1. the men
MEN = {  # name: (figure height, black and white)
    'cave1': (760, True), 'scribe3': (760, True), 'monk1': (760, True), 'printer': (780, True),
    'typist': (640, True), 'eighties': (640, False), 'hold': (940, False), 'gent3': (900, True),
    'gent2': (940, True), 'photog': (940, True), 'filmer': (940, False), 'point': (860, False),
    'cards': (940, False), 'ask': (860, False)}

def men():
    for name, (height, mono) in MEN.items():
        path = os.path.join(FILM, 'pieces', name + '.png')
        src = read(path)
        size = round(max(src.shape[:2]) * height / bbox(src[..., 3], 127)[3])
        a = printed(path, mono=mono, dot=.22 if mono else .2, rim=9, size=size)
        a[..., :3] = cv2.GaussianBlur(a[..., :3], (0, 0), .55)   # softer dots compress far better
        pic, box = shadowed(a)
        save('man-' + name, pic, box, q=60, kb=68)

# ---------- 2. the face for the round camera bubble
def face():
    a = read(os.path.join(FILM, 'pieces', 'ask.png'))
    # head and shoulders, the face in the middle (measured in ask.png)
    cx, cy, half = 262, 138, 164
    big = cv2.copyMakeBorder(a, half, half, half, half, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0))
    c = resize(big[cy:cy + 2 * half, cx:cx + 2 * half], w=480)
    c = rgba(c)
    al = c[..., 3:].astype('f4') / 255
    out = (c[..., :3] * al + np.array(SAND) * (1 - al) + .5).astype('u1')
    save('face', out, q=64, kb=30)

# ---------- 3. old pictures
PHOTOS = {  # name: (entry in build/photos.json, torn depth, longest side)
    'photo-papyrus': ('papyrus', 14, 900), 'photo-tablet': ('tablet3', 0, 900),
    'photo-manuscript': ('manuscript', 16, 900), 'photo-notes': ('note1', 18, 900), 'photo-plans': ('sketch', 16, 900),
    'photo-flight': ('flight', 18, 900), 'photo-reporters': ('phono', 16, 640)}

# crops that leave none of the scan's black or white border inside the tear
TIGHTER = {'manuscript': {'crop': [.022, .026, .945, .984]}, 'phono': {'crop': [.022, .035, .972, .925]}}

def photos():
    entries = json.load(open(os.path.join(FILM, 'build', 'photos.json')))
    for name, (key, torn, side) in PHOTOS.items():
        e = dict(entries[key], **TIGHTER.get(key, {}))
        a = cv2.imread(os.path.join(FILM, e['file']), -1 if e.get('cut') else 1)
        h, w = a.shape[:2]
        x0, y0, x1, y1 = e.get('crop', [0, 0, 1, 1])
        a = a[int(y0 * h):int(y1 * h), int(x0 * w):int(x1 * w)]
        if not e.get('cut') and e.get('auto', 1):   # even out faded scans, as the film does
            lo, hi = np.percentile(cv2.cvtColor(a, cv2.COLOR_BGR2GRAY), [1, 99])
            a = np.clip((a.astype('f4') - lo) * (245 / max(hi - lo, 40)) + 5, 0, 255).astype('u1')
        k = min(1, (side - (18 if not torn else 0)) / max(a.shape[:2]))
        a = cv2.resize(a, None, fx=k, fy=k, interpolation=cv2.INTER_AREA)
        tmp = os.path.join(TMP.name, name + '.png')
        cv2.imwrite(tmp, a)
        p = printed(tmp, mono=True, dot=.18, rim=9 if not torn else 8, size=4000, torn=torn, seed=len(name))
        for blur, dots in ((.55, 0), (.8, 0), (1.0, 0)):
            q = p.copy(); q[..., :3] = cv2.GaussianBlur(p[..., :3], (0, 0), blur)
            pic, box = shadowed(q)
            if len(encode(pic, 46)) <= 68000: break
        save(name, pic, box, q=60, kb=68, floor=34)

# ---------- paper made here
def wrap_noise(h, w, cell, seed):
    """smooth noise that repeats without a seam in both directions, mean 0 and spread 1"""
    gh, gw = max(1, round(h / cell)), max(1, round(w / cell))
    g = np.random.default_rng(seed).normal(0, 1, (gh, gw)).astype('f4')
    p = 3
    g = np.pad(g, p, mode='wrap')
    sy, sx = h / gh, w / gw
    xs = ((np.arange(w) + .5) / sx - .5 + p).astype('f4')
    ys = ((np.arange(h) + .5) / sy - .5 + p).astype('f4')
    out = cv2.remap(g, np.tile(xs, (h, 1)), np.tile(ys[:, None], (1, w)), cv2.INTER_CUBIC)
    return (out - out.mean()) / (out.std() + 1e-6)

def fibres(h, w, count, seed, reach=(6, 22)):
    """short hairs, drawn again across the edges so they wrap"""
    r = np.random.default_rng(seed)
    layer = np.zeros((h, w), 'f4')
    for _ in range(count):
        x, y, t, l = r.uniform(0, w), r.uniform(0, h), r.uniform(0, 6.3), r.uniform(*reach)
        p = np.array([[x, y], [x + np.cos(t) * l * .5, y + np.sin(t) * l * .5], [x + np.cos(t + .5) * l, y + np.sin(t + .5) * l]])
        tone = float(r.choice([-1, 1]))
        near_x = [0] + ([w] if x < reach[1] else []) + ([-w] if x > w - reach[1] else [])
        near_y = [0] + ([h] if y < reach[1] else []) + ([-h] if y > h - reach[1] else [])
        for dx in near_x:
            for dy in near_y:
                cv2.polylines(layer, [(p + (dx, dy)).astype('i4')], False, tone, 1, cv2.LINE_AA)
    return cv2.GaussianBlur(layer, (0, 0), .6)

def edge(n, seed, wave, grain):
    """how far a torn edge strays, along its length"""
    return (wrap_noise(8, n, 70, seed)[0] * wave + wrap_noise(8, n, 17, seed + 1)[0] * wave * .55
            + wrap_noise(8, n, 4, seed + 2)[0] * grain)

def scrap(w, h, colour, seed, wave=2.2, grain=.9, rim=4., margin=None, rim_colour=(255, 254, 251), texture=1.0):
    """a torn sheet w by h with a white fibre rim, on a transparent margin (no shadow yet)"""
    m = margin or 24
    H, W = h + 2 * m, w + 2 * m
    y, x = np.mgrid[0:H, 0:W].astype('f4')
    x += .5 - m; y += .5 - m
    d = np.minimum.reduce([y + edge(W, seed, wave, grain)[None, :], h - y + edge(W, seed + 10, wave, grain)[None, :],
                           x + edge(H, seed + 20, wave, grain)[:, None], w - x + edge(H, seed + 30, wave, grain)[:, None]])
    hair = wrap_noise(H, W, 2.2, seed + 40)
    out = np.clip(d + hair * .55 + .5, 0, 1)
    face_ = np.clip(d - rim + wrap_noise(H, W, 14, seed + 41) * 1.5 + hair * .9 + .5, 0, 1)
    tone = (wrap_noise(H, W, 60, seed + 42) * 1.0 + wrap_noise(H, W, 2.5, seed + 43) * .9
            + fibres(H, W, W * H // 900, seed + 44) * 4) * texture
    body = np.array(colour, 'f4') + tone[..., None]
    fringe = np.array(rim_colour, 'f4') + (hair * 2.5 - 1.5)[..., None]
    col = fringe * (1 - face_[..., None]) + body * face_[..., None]
    return np.dstack([np.clip(col, 0, 255), out * 255]).astype('u1')

def torn_paper(name, w, h, colour, seed, q, kb, off=(5, 7), sigma=7, strength=.34, **kw):
    margin = 32
    a = scrap(w, h, colour, seed, margin=margin, **kw)
    pic = over_shadow(a, shadow_alpha(a[..., 3], off, sigma, strength))
    save(name, pic, bbox(a[..., 3], 127), q=q, kb=kb, floor=30)

# ---------- a cave wall with hands on it, all drawn here (no old picture in it)
def hand_shape():
    """an open hand, 0 to 1"""
    a = np.zeros((900, 760), 'u1')
    fingers = [((250, 640), (66, 430), 56, 40), ((272, 480), (196, 150), 50, 37), ((365, 460), (352, 72), 51, 38),
               ((455, 470), (500, 118), 49, 36), ((530, 520), (636, 250), 44, 32)]
    for p, q, w0, w1 in fingers:
        for u in np.linspace(0, 1, 60):
            c = (int(p[0] + (q[0] - p[0]) * u), int(p[1] + (q[1] - p[1]) * u))
            cv2.circle(a, c, int(w0 + (w1 - w0) * u + 5 * np.sin(u * 9.4)), 255, -1, cv2.LINE_AA)
    cv2.fillPoly(a, [np.array([(214, 470), (300, 420), (500, 430), (574, 520), (560, 700), (490, 800), (330, 810), (238, 730)])], 255, cv2.LINE_AA)
    return np.clip((cv2.GaussianBlur(a, (0, 0), 16).astype('f4') / 255 - .4) * 6, 0, 1)

def wall():
    w, h = 1500, 1090
    q = sum(np.abs(wrap_noise(h, w, s, 40 + i)) * k for i, (s, k) in enumerate(
        ((420, 1.), (190, .62), (85, .40), (38, .26), (17, .13), (8, .09), (3.5, .07))))
    q = (q - q.mean()) / q.std()
    soft = cv2.GaussianBlur(q, (0, 0), 1.6)
    slope = cv2.Sobel(soft, cv2.CV_32F, 1, 0, ksize=3) + cv2.Sobel(soft, cv2.CV_32F, 0, 1, ksize=3)
    g = .72 + np.clip(slope * .11, -.16, .12) - q * .022 + wrap_noise(h, w, 1.6, 9) * .016
    r = np.random.default_rng(5); cracks = np.zeros((h, w), 'f4')
    for _ in range(9):
        x, y, a = r.uniform(0, w), r.uniform(0, h), r.uniform(0, 6.3)
        for _ in range(int(r.uniform(12, 34))):
            a += r.normal(0, .35); x2, y2 = x + np.cos(a) * 24, y + np.sin(a) * 24
            cv2.line(cracks, (int(x), int(y)), (int(x2), int(y2)), 1., int(r.uniform(1, 5)), cv2.LINE_AA); x, y = x2, y2
    g -= cv2.GaussianBlur(cracks, (0, 0), 1.6) * .16
    yy, xx = np.mgrid[0:h, 0:w]
    g *= 1.05 - .22 * (((xx / w - .5) * 1.5) ** 2 + ((yy / h - .5) * 1.5) ** 2)
    shape = hand_shape()
    worn = lambda s: np.clip(.86 + .13 * wrap_noise(h, w, 30, s) + .1 * wrap_noise(h, w, 3, s + 1), .3, 1.1)
    # (x, y of the palm, size, turn, mirrored, sprayed around instead of pressed on)
    for i, (x, y, size, turn, flip, spray) in enumerate((
            (470, 420, .50, -9, 0, 1), (850, 610, .55, 7, 0, 0), (1190, 370, .44, 14, 1, 1),
            (1180, 800, .36, -12, 1, 0), (330, 830, .36, 10, 1, 0), (770, 230, .30, -4, 0, 0))):
        M = cv2.getRotationMatrix2D((380, 620), turn, size); M[:, 2] += (x - 380, y - 620)
        if flip: M = M @ np.array([[-1, 0, 760], [0, 1, 0], [0, 0, 1.]])
        m = cv2.warpAffine(shape, M, (w, h))
        if spray:   # pigment blown around a hand: a soft dark cloud with the hand left clean
            cloud = np.clip(cv2.GaussianBlur(m, (0, 0), 34) * 2.1, 0, 1) * np.clip(.8 + .28 * wrap_noise(h, w, 2.4, 70 + i), .2, 1.2)
            g *= 1 - np.clip(cloud * (1 - m) * worn(60 + i) * .74, 0, .85)
        else:
            g *= 1 - np.clip(m * worn(60 + i) * .72, 0, .85)
    a = cv2.resize(np.clip(g * 255, 0, 255).astype('u1'), None, fx=.6, fy=.6, interpolation=cv2.INTER_AREA)
    tmp = os.path.join(TMP.name, 'wall.png'); cv2.imwrite(tmp, a)
    p = printed(tmp, mono=True, dot=.18, rim=8, size=4000, torn=20, seed=10)
    p[..., :3] = cv2.GaussianBlur(p[..., :3], (0, 0), .8)
    pic, box = shadowed(p)
    save('wall', pic, box, q=60, kb=68, floor=34)

def strips():
    for i, aspect in enumerate((2.2, 3.5, 5, 7, 9), 1):
        torn_paper(f'strip-{i}', round(220 * aspect), 220, WHITE, 100 + i, q=58, kb=14.5, texture=.75)
    torn_paper('note', 900, 640, WHITE, 210, q=55, kb=45, off=(7, 10), sigma=10, wave=3, grain=1.1, rim=5)
    for i in range(1, 5):
        torn_paper(f'scrap-{i}', 260, 90, (241, 233, 213), 300 + 37 * i, q=62, kb=8, off=(3, 5), sigma=4.5,
                   wave=1.7, grain=.8, rim=3, rim_colour=(253, 250, 241), texture=.8)

# ---------- 5. the long tear around the cream section
def decoded(data):
    return np.array(Image.open(io.BytesIO(data)).convert('RGBA'))

def exact_colour(a, where, target, q, sub='4:2:0'):
    """nudge the input until the flat paper decodes to exactly the target colour"""
    a = a.copy(); shift = np.zeros(3)
    best = None
    for _ in range(14):
        b = a.astype('i4'); b[where, :3] += np.round(shift).astype('i4')
        b = np.clip(b, 0, 255).astype('u1')
        got = np.median(decoded(encode(b, q, sub))[where, :3], axis=0)
        err = np.array(target) - got
        if best is None or np.abs(err).sum() < best[0]: best = (np.abs(err).sum(), b)
        if not err.any(): break
        shift += err * .7
    return best[1]

def tears():
    W, H, line = 2600, 90, 40
    y = np.mgrid[0:H, 0:W][0].astype('f4') + .5
    for name, seed, top in (('tear-top', 500, True), ('tear-bottom', 600, False)):
        inward = y if top else H - y            # distance from the outside border of the picture
        d = inward - line + edge(W, seed, 4.2, 1.6)[None, :] + wrap_noise(8, W, 260, seed + 5)[0][None, :] * 3
        hair = wrap_noise(H, W, 2.4, seed + 6)
        out = np.clip(d + hair * .8 + .5, 0, 1)
        face_ = np.clip(d - 6 - wrap_noise(H, W, 16, seed + 7) * 2 + hair * 1.2 + .5, 0, 1)
        face_[d > 13] = 1
        fringe = np.array((255, 253, 247), 'f4') + (hair * 3 - 2)[..., None]
        col = fringe * (1 - face_[..., None]) + np.array(CREAM, 'f4') * face_[..., None]
        a = np.dstack([np.clip(col, 0, 255), out * 255]).astype('u1')
        # soft shadow outside the paper; blurred with the ends joined so it repeats
        wide = np.concatenate([a[:, -64:, 3], a[..., 3], a[:, :64, 3]], axis=1)
        grown = cv2.copyMakeBorder(wide, 40, 40, 0, 0, cv2.BORDER_REPLICATE)
        s = shadow_alpha(grown, (0, -4 if top else 5), 6, .3)[40:-40, 64:-64]
        pic = over_shadow(a, s)
        flat = (d > 20) & (out >= 1)
        pic = exact_colour(pic, flat, CREAM, 62)
        rows = np.where((a[..., 3] > 127).any(1))[0]
        save(name, pic, (0, int(rows.min()), W, int(rows.max() - rows.min() + 1)), q=62)

# ---------- 6. tiles
def tiles():
    for name, base, seed, amp in (('tile-forest', FOREST, 700, 1.0), ('tile-cream', CREAM, 800, 1.05)):
        n = 512
        tone = (wrap_noise(n, n, 100, seed) * .8 + wrap_noise(n, n, 34, seed + 1) * .7
                + wrap_noise(n, n, 3, seed + 2) * 1.3 + fibres(n, n, 420, seed + 3, (8, 30)) * 6) * amp
        tone -= tone.mean()
        src = np.array(base, 'f4') + tone[..., None]
        shift = np.zeros(3); best = None
        for _ in range(16):   # until the decoded average is the base colour
            b = np.clip(np.floor(src + shift + np.random.default_rng(1).random((n, n, 1))), 0, 255).astype('u1')
            err = np.array(base) - decoded(encode(b, 78))[..., :3].reshape(-1, 3).mean(0)
            if best is None or np.abs(err).max() < best[0]: best = (np.abs(err).max(), b)
            if best[0] < .25: break
            shift += err * .8
        save(name, best[1], q=78)

# ---------- 7. tape and the paper ball
def bits():
    for name, src in (('tape-l', 'tapeL'), ('tape-s', 'tapeS')):
        a = resize(trim(read(os.path.join(FILM, 'pieces', src + '.png'))), w=420)
        a = rgba(a); a[..., 3] = (a[..., 3] * .84 + .5).astype('u1')
        pic, box = shadowed(a, params=((2, 3), 2.5, .2))
        save(name, pic, box, q=62, kb=14)
    a = rgba(resize(trim(read(os.path.join(FILM, 'pieces', 'ball.png'))), w=320))
    pic, box = shadowed(a, params=((5, 8), 7, .36))
    save('ball', pic, box, q=62, kb=20)

# ---------- 8. the drop, with its shadow on a canvas of the same size
def drop():
    path = os.path.join(FILM, 'pieces', 'drop.png')
    src = read(path)
    size = round(max(src.shape[:2]) * 546 / max(bbox(src[..., 3], 127)[2:]))
    a = trim(printed(path, mono=False, dot=0, rim=7, size=size))
    a = rgba(resize(rgba(a), w=560))   # resize works on any channel order
    off, sigma = (7, 11), 9.
    a = pad(a, 40)
    s = shadow_alpha(a[..., 3], off, sigma, .38)
    sh = np.zeros_like(a); sh[..., 3] = (s * 255 + .5).astype('u1')
    box = bbox(a[..., 3], 127)
    save('drop', a, box, q=66, kb=20)
    save('drop-shadow', sh, box, q=60, kb=8)

# ---------- 9. the real app: no rim, shadow or dots
def screens():
    s = os.path.join(LAUNCH, 'screens')
    def shot(name, path, w, q, **kw):
        a = read(os.path.join(s, path))
        save(name, rgba(resize(a, w=w)), q=q, **kw)
    shot('screen', '0-staged/page/0001.png', 2200, 72, sub='4:4:4')
    shot('snap-lamp', '3-session/captures/0001.png', 700, 68)
    shot('snap-window', '3-session/captures/0002.png', 900, 70, sub='4:4:4')
    shot('circled', '2-ink/pictures/0001.png', 700, 70, sub='4:4:4')

    a = trim(read(os.path.join(s, '3-session/states/0013.png')))
    save('tray', rgba(resize(a, w=1500)), q=74, sub='4:4:4')

    # the bar alone: everything that is only the dim layer goes
    a = read(os.path.join(s, '4-area/stills/0001.png'))
    solid = (a[..., 3] > 200).astype('u1')
    _, labels, stats, _ = cv2.connectedComponentsWithStats(solid)
    big = 1 + int(np.argmax(stats[1:, 4]))
    x, y, w, h = [int(v) for v in stats[big, :4]]
    x, y, w, h = x - 3, y - 3, w + 6, h + 6
    bar = a[y:y + h, x:x + w].copy()
    cont, _ = cv2.findContours((labels[y:y + h, x:x + w] == big).astype('u1'), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    k = 4
    mask = np.zeros((h * k, w * k), 'u1')
    cv2.drawContours(mask, [(c * k + k // 2).astype('i4') for c in cont], -1, 255, -1)
    bar[..., 3] = cv2.resize(mask, (w, h), interpolation=cv2.INTER_AREA)
    save('picker', rgba(resize(bar, w=900)), q=76, sub='4:4:4')

    shot('drive-window', '6-drive/window/0001.png', 1770, 66, sub='4:4:4')
    for name, path in (('drive-title', '6-drive/fixed/0001.png'), ('drive-rail', '6-drive/fixed/0002.png')):
        a = read(os.path.join(s, path))
        save(name, rgba(resize(a, w=a.shape[1] // 2)), q=68, sub='4:4:4')
    a = rgba(resize(read(os.path.join(s, '6-drive/list/0001.png')), w=1680))
    for old in ('drive-list', 'drive-list-1', 'drive-list-2'):
        meta.pop(old, None)
        if os.path.exists(os.path.join(OUT, old + '.avif')): os.remove(os.path.join(OUT, old + '.avif'))
    if a.shape[0] <= 4096:
        save('drive-list', a, q=62, kb=260)
    else:   # cut in a gap between rows of cards, near the middle
        half = a.shape[0] // 2
        rows = a[half - 200:half + 200, :, :3].astype('f4').std(axis=(1, 2))
        flat = np.where(rows < rows.min() + .5)[0]
        cut = half - 200 + int(flat[np.argmin(np.abs(flat - 200))])
        for i, part in enumerate((a[:cut], a[cut:]), 1):
            save(f'drive-list-{i}', part, q=62, kb=128, floor=34)

def icons():
    a = read(os.path.join(LAUNCH, 'parts', 'icon-large.png'))
    big = rgba(resize(a, w=512))
    save('icon', big, q=70, kb=20)
    save_png('icon-512', big)
    tile = trim(a)
    # a home screen icon must be opaque: fill the corners with the tile's own colour
    home = rgba(resize(tile, w=180))
    ink = home[90, 8, :3].astype('f4')
    al = home[..., 3:].astype('f4') / 255
    save_png('icon-180', (home[..., :3] * al + ink * (1 - al) + .5).astype('u1'))
    save_png('favicon-32', rgba(resize(tile, w=32)))

GROUPS = {f.__name__: f for f in (men, face, photos, wall, strips, tears, tiles, bits, drop, screens, icons)}
for g in A.groups or GROUPS:
    GROUPS[g]()
json.dump(dict(sorted(meta.items())), open(META, 'w'), indent=1)
print('total', round(sum(v['bytes'] for v in meta.values()) / 1000), 'kB in', len(meta), 'pictures')
