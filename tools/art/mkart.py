"""Parq's pictures and sounds, drawn here from shapes (no fonts, no downloads).

  vise_parq_logo.png   the word mark "parq": round geometric letters, "par" white, "q" in floor-paint yellow
  vise_parq_icon.png   the phone icon in the look of the other mod apps: dark disc, glowing ring, a sign with a "p"
  vise_parq_stamp.png  the stamp that lands on a bay you just bought: a tick over the word mark, turned, worn
  vise_parq_hazard.png a strip of yellow and dark stripes, as painted on a car park's kerbs (1236 x 24, drawn 618 x 12)
  vise_parq_tap.wav, vise_parq_bought.wav, vise_parq_sold.wav, vise_parq_open.wav   short, quiet

usage: python -I mkart.py <out folder>
"""
import sys, os, math, struct, zlib, wave
import numpy as np

OUT = sys.argv[1]
YELLOW = (255, 201, 40)
WHITE = (246, 247, 249)
DARK = (18, 20, 24)


def save_png(path, rgba):
    h, w, _ = rgba.shape
    data = np.clip(rgba * 255 + 0.5, 0, 255).astype(np.uint8)
    raw = b''.join(b'\0' + data[y].tobytes() for y in range(h))
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def grid(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    return x + 0.5, y + 0.5


# ---------------------------------------------------------------- distance shapes

def d_seg(x, y, ax, ay, bx, by):
    px, py, vx, vy = x - ax, y - ay, bx - ax, by - ay
    t = np.clip((px * vx + py * vy) / max(1e-9, vx * vx + vy * vy), 0, 1)
    return np.hypot(px - vx * t, py - vy * t)


def d_ring(x, y, cx, cy, r):
    return np.abs(np.hypot(x - cx, y - cy) - r)


def d_arc(x, y, cx, cy, r, a0, a1):
    """A ring from angle a0 to a1 (degrees, counter-clockwise, y up), round ends."""
    ang = np.degrees(np.arctan2(-(y - cy), x - cx)) % 360
    span = (a1 - a0) % 360
    inside = ((ang - a0) % 360) <= span
    d = np.abs(np.hypot(x - cx, y - cy) - r)
    e0 = (cx + r * math.cos(math.radians(a0)), cy - r * math.sin(math.radians(a0)))
    e1 = (cx + r * math.cos(math.radians(a1)), cy - r * math.sin(math.radians(a1)))
    de = np.minimum(np.hypot(x - e0[0], y - e0[1]), np.hypot(x - e1[0], y - e1[1]))
    return np.where(inside, d, de)


def d_rbox(x, y, x0, y0, x1, y1, r):
    cx, cy, hw, hh = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
    qx, qy = np.abs(x - cx) - hw, np.abs(y - cy) - hh
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def cover(d, half):
    """How much of a pixel a stroke of half width `half` around distance d covers."""
    return np.clip(half - d + 0.5, 0, 1)


def fill(d):
    return np.clip(0.5 - d, 0, 1)


# ---------------------------------------------------------------- the letters

def letters(x, y, ox, base, h, w):
    """'p', 'a', 'r', 'q' as distance fields, x-height h, stroke w, left edge ox, baseline `base`.
    Returns [(field, colour)] and the right edge."""
    r = h / 2 - w / 2
    top, mid, desc = base - h, base - h / 2, base + h * 0.48
    cap = w / 2
    gap = w * 0.62
    out = []
    # p: stem from the x-height down past the baseline, bowl on its right
    sx = ox + cap
    cx = sx + r
    p = np.minimum(d_seg(x, y, sx, top + cap, sx, desc - cap), d_ring(x, y, cx, mid, r))
    out.append((p, WHITE))
    ox = cx + r + cap + gap
    # a: bowl, stem on its right down to the baseline
    cx = ox + cap + r
    a = np.minimum(d_ring(x, y, cx, mid, r), d_seg(x, y, cx + r, top + cap, cx + r, base - cap))
    out.append((a, WHITE))
    ox = cx + r + cap + gap
    # r: stem, shoulder over the top to the right
    sx = ox + cap
    rr = np.minimum(d_seg(x, y, sx, top + cap, sx, base - cap), d_arc(x, y, sx + r, mid, r, 62, 180))
    out.append((rr, WHITE))
    ox = sx + r + r * math.cos(math.radians(62)) + cap + gap * 0.8
    # q: the p turned round: bowl, stem on its right down past the baseline
    cx = ox + cap + r
    qx = cx + r
    q = np.minimum(d_ring(x, y, cx, mid, r), d_seg(x, y, qx, top + cap, qx, desc - cap))
    out.append((q, YELLOW))
    return out, qx + cap, desc


def wordmark(w_px, h_px, ox, base, xh, stroke):
    x, y = grid(w_px, h_px)
    parts, right, desc = letters(x, y, ox, base, xh, stroke)
    rgb = np.zeros((h_px, w_px, 3))
    a = np.zeros((h_px, w_px))
    for d, col in parts:
        c = cover(d, stroke / 2)
        for i in range(3):
            rgb[..., i] = rgb[..., i] * (1 - c) + col[i] / 255 * c
        a = a + c * (1 - a)
    return rgb, a, right


def logo():
    xh, st, pad = 160, 44, 24
    _, right, desc = letters(np.zeros(1), np.zeros(1), pad, pad + xh, xh, st)
    W, H = int(math.ceil(right + pad)), int(math.ceil(desc + pad))
    rgb, a, right = wordmark(W, H, pad, pad + xh, xh, st)
    rgb = rgb / np.maximum(a, 1e-6)[..., None]  # the colours were laid on black: undo that
    img = np.dstack([rgb, a])
    save_png(os.path.join(OUT, 'vise_parq_logo.png'), img)
    print('logo right edge', round(right), 'of', W)


def icon():
    N = 256
    S = 3  # supersampled
    x, y = grid(N * S, N * S)
    x, y = x / S, y / S
    C = N / 2
    d = np.hypot(x - C, y - C)
    R_OUT, RING = 112, 7
    img = np.zeros((N * S, N * S, 4))
    # glow round the ring, the ring, the dark disc inside
    ring_d = np.abs(d - R_OUT) - RING
    glow = np.exp(-(np.maximum(ring_d, 0) / 13.0) ** 2) * (d < 128)
    disc = fill(d - (R_OUT - RING))
    for i in range(3):
        img[..., i] = YELLOW[i] / 255
    img[..., 3] = glow
    ring = fill(ring_d)
    for i in range(3):
        img[..., i] = img[..., i] * (1 - disc) + DARK[i] / 255 * disc
    img[..., 3] = np.maximum(img[..., 3], disc)
    for i in range(3):
        img[..., i] = img[..., i] * (1 - ring) + (255, 214, 90)[i] / 255 * ring
    img[..., 3] = np.maximum(img[..., 3], ring)
    # the sign: a yellow plate with a dark "p"
    sign = fill(d_rbox(x, y, 78, 70, 178, 178, 20))
    for i in range(3):
        img[..., i] = img[..., i] * (1 - sign) + YELLOW[i] / 255 * sign
    st, r = 18, 21
    sx, top = 107, 92
    mid = top + r + st / 2
    p = np.minimum(d_seg(x, y, sx, top + st / 2, sx, 164 - st / 2), d_ring(x, y, sx + r, mid, r))
    pc = cover(p, st / 2) * sign
    for i in range(3):
        img[..., i] = img[..., i] * (1 - pc) + DARK[i] / 255 * pc
    img = img.reshape(N, S, N, S, 4).mean(axis=(1, 3))
    save_png(os.path.join(OUT, 'vise_parq_icon.png'), img)


def stamp():
    N = 512
    S = 2
    x, y = grid(N * S, N * S)
    x, y = x / S, y / S
    # turned 12 degrees: sample the upright stamp in turned coordinates
    t = math.radians(-12)
    cx = cy = N / 2
    ux = (x - cx) * math.cos(t) - (y - cy) * math.sin(t) + cx
    uy = (x - cx) * math.sin(t) + (y - cy) * math.cos(t) + cy
    a = np.zeros_like(x)
    # double frame
    a = np.maximum(a, cover(np.abs(d_rbox(ux, uy, 56, 110, 456, 402, 34)), 9))
    a = np.maximum(a, cover(np.abs(d_rbox(ux, uy, 80, 134, 432, 378, 20)), 3.5))
    # the tick
    tick = np.minimum(d_seg(ux, uy, 226, 180, 248, 202), d_seg(ux, uy, 248, 202, 290, 158))
    a = np.maximum(a, cover(tick, 11))
    # the word mark under it, in the middle
    _, right, _ = letters(np.zeros(1), np.zeros(1), 0, 0, 66, 18)
    parts, _, _ = letters(ux, uy, 256 - right / 2, 312, 66, 18)
    for d, _col in parts:
        a = np.maximum(a, cover(d, 9))
    # worn: rubber that did not take everywhere
    rng = np.random.default_rng(7)
    coarse = rng.random((N * S // 12 + 2, N * S // 12 + 2))
    gy, gx = np.mgrid[0:N * S, 0:N * S] / 12.0
    i0, j0 = gy.astype(int), gx.astype(int)
    fy, fx = gy - i0, gx - j0
    noise = (coarse[i0, j0] * (1 - fx) * (1 - fy) + coarse[i0, j0 + 1] * fx * (1 - fy)
             + coarse[i0 + 1, j0] * (1 - fx) * fy + coarse[i0 + 1, j0 + 1] * fx * fy)
    fine = rng.random((N * S, N * S))
    wear = np.clip((noise * 0.7 + fine * 0.3 - 0.18) * 3.0, 0, 1)
    a = a * (0.35 + 0.65 * wear)
    img = np.zeros((N * S, N * S, 4))
    for i in range(3):
        img[..., i] = YELLOW[i] / 255
    img[..., 3] = a
    img = img.reshape(N, S, N, S, 4).mean(axis=(1, 3))
    save_png(os.path.join(OUT, 'vise_parq_stamp.png'), img)


def hazard():
    W, H, S = 1236, 24, 3
    x, y = grid(W * S, H * S)
    x, y = x / S, y / S
    band = ((x + y) / 34.0) % 1.0 < 0.5
    img = np.zeros((H * S, W * S, 4))
    for i in range(3):
        img[..., i] = np.where(band, YELLOW[i], DARK[i]) / 255
    img[..., 3] = 1
    img = img.reshape(H, S, W, S, 4).mean(axis=(1, 3))
    save_png(os.path.join(OUT, 'vise_parq_hazard.png'), img)


# ---------------------------------------------------------------- sounds (mono, 22050 Hz, quiet)

RATE = 22050


def save_wav(name, s, gain):
    s = np.asarray(s, dtype=np.float64)
    peak = np.max(np.abs(s)) or 1
    s = s / peak * gain
    with wave.open(os.path.join(OUT, name), 'wb') as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes((s * 32767).astype('<i2').tobytes())


def tone(freq, dur, decay, phase_mod=0.0):
    t = np.arange(int(RATE * dur)) / RATE
    return np.sin(2 * math.pi * freq * t + phase_mod * np.sin(2 * math.pi * freq * 2.01 * t)) * np.exp(-t / decay)


def place(buf, s, at):
    i = int(at * RATE)
    buf[i:i + len(s)] += s[:max(0, len(buf) - i)]


def sounds():
    rng = np.random.default_rng(3)
    # tap: a soft, short wooden click
    t = np.arange(int(RATE * 0.045)) / RATE
    tap = np.sin(2 * math.pi * 1900 * t) * np.exp(-t / 0.006) + 0.4 * np.sin(2 * math.pi * 900 * t) * np.exp(-t / 0.01)
    save_wav('vise_parq_tap.wav', tap, 0.22)
    # bought: the stamp's thud, then the till's two bells
    buf = np.zeros(int(RATE * 0.9))
    t = np.arange(int(RATE * 0.16)) / RATE
    thud = np.sin(2 * math.pi * (95 + 60 * np.exp(-t / 0.02)) * t) * np.exp(-t / 0.05)
    thud += rng.standard_normal(len(t)) * np.exp(-t / 0.008) * 0.5
    place(buf, thud, 0.0)
    place(buf, tone(1568, 0.6, 0.18, 0.8), 0.12)
    place(buf, 0.5 * tone(3136, 0.4, 0.09), 0.12)
    place(buf, tone(2093, 0.7, 0.22, 0.8), 0.24)
    place(buf, 0.5 * tone(4186, 0.4, 0.1), 0.24)
    save_wav('vise_parq_bought.wav', buf, 0.32)
    # sold: a handful of coins
    buf = np.zeros(int(RATE * 0.7))
    for k in range(7):
        f = 2600 + rng.random() * 1800
        place(buf, tone(f, 0.18, 0.04, 1.5) * (0.6 + 0.4 * rng.random()), 0.02 + k * 0.06 + rng.random() * 0.03)
    save_wav('vise_parq_sold.wav', buf, 0.26)
    # open: the barrier's motor hum rising, a soft clunk at the top
    dur = 0.55
    t = np.arange(int(RATE * dur)) / RATE
    f = 70 + 50 * (t / dur)
    ph = 2 * math.pi * np.cumsum(f) / RATE
    hum = (np.sin(ph) + 0.35 * np.sin(2 * ph) + 0.15 * np.sin(3 * ph)) * np.minimum(1, t / 0.05) * np.where(t < 0.42, 1, np.exp(-(t - 0.42) / 0.03))
    buf = hum * 0.55
    t2 = np.arange(int(RATE * 0.12)) / RATE
    clunk = np.sin(2 * math.pi * 180 * t2) * np.exp(-t2 / 0.02) + rng.standard_normal(len(t2)) * np.exp(-t2 / 0.004) * 0.4
    place(buf, clunk, 0.42)
    save_wav('vise_parq_open.wav', buf, 0.2)


os.makedirs(OUT, exist_ok=True)
logo()
icon()
stamp()
hazard()
sounds()
print('done')


# ---------------------------------------------------------------- one picture for all three (the game holds 16 for every mod)

def d_poly(x, y, pts):
    """Signed distance (outside > 0, near enough for edges) to a convex polygon given clockwise on screen."""
    d = None
    n = len(pts)
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        ex, ey = bx - ax, by - ay
        L = math.hypot(ex, ey)
        e = ((x - ax) * ey - (y - ay) * ex) / L
        d = e if d is None else np.maximum(d, e)
    return d


def shape_img(w, h, alpha_fn, S=3):
    x, y = grid(w * S, h * S)
    x, y = x / S, y / S
    a = alpha_fn(x, y)
    img = np.zeros((h * S, w * S, 4))
    img[..., :3] = 1
    img[..., 3] = np.clip(a, 0, 1)
    return img.reshape(h, S, w, S, 4).mean(axis=(1, 3))


def parts():
    """The vanilla phone apps' pieces, white (tinted when drawn): a card, the ring round the chosen card, a pill
    ring, and seven small pictograms: car, pin, parking sign, route arrow, plate, price tag, star (special offers)."""
    out = {}
    out['card'] = shape_img(512, 128, lambda x, y: fill(d_rbox(x, y, 3, 3, 509, 125, 24)))
    out['ring'] = shape_img(512, 128, lambda x, y: cover(np.abs(d_rbox(x, y, 5, 5, 507, 123, 22)), 2.5))
    out['pill'] = shape_img(256, 48, lambda x, y: cover(np.abs(d_rbox(x, y, 3, 3, 253, 45, 21)), 1.6))
    def car(x, y):
        a = np.maximum(fill(d_rbox(x, y, 17, 13, 47, 31, 6)), fill(d_rbox(x, y, 7, 26, 57, 47, 8)))
        a = np.maximum(a, np.maximum(fill(d_rbox(x, y, 11, 42, 23, 54, 3)), fill(d_rbox(x, y, 41, 42, 53, 54, 3))))
        hole = np.maximum(fill(d_rbox(x, y, 21, 17, 43, 27, 3)), np.maximum(fill(np.hypot(x - 17, y - 36) - 4.5), fill(np.hypot(x - 47, y - 36) - 4.5)))
        return a * (1 - hole)
    def pin(x, y):
        a = np.maximum(fill(np.hypot(x - 32, y - 25) - 17), fill(d_poly(x, y, [(17, 31), (47, 31), (32, 58)])))
        return a * (1 - fill(np.hypot(x - 32, y - 25) - 6.5))
    def psign(x, y):
        a = fill(d_rbox(x, y, 7, 7, 57, 57, 11))
        pp = np.minimum(d_seg(x, y, 24, 18, 24, 47), d_ring(x, y, 31.5, 27, 9))
        return a * (1 - cover(pp, 3.6))
    def route(x, y):
        return np.maximum(fill(d_poly(x, y, [(32, 7), (53, 55), (32, 44)])), fill(d_poly(x, y, [(32, 7), (32, 44), (11, 55)])))
    def plate(x, y):
        a = cover(np.abs(d_rbox(x, y, 6, 17, 58, 47, 7)), 2.5)
        return np.maximum(a, cover(d_seg(x, y, 18, 32, 46, 32), 4))
    def tag(x, y):
        a = fill(d_poly(x, y, [(9, 12), (33, 9), (56, 32), (32, 56), (9, 33)]))
        return a * (1 - fill(np.hypot(x - 21, y - 21) - 5))
    def star(x, y):
        pts = []
        for i in range(10):
            r, t = (25.0 if i % 2 == 0 else 12.5), math.radians(36 * i)
            pts.append((32 + r * math.sin(t), 34 - r * math.cos(t)))
        d, inside = None, np.zeros(x.shape, bool)
        for i in range(10):
            (ax, ay), (bx, by) = pts[i], pts[(i + 1) % 10]
            e = d_seg(x, y, ax, ay, bx, by)
            d = e if d is None else np.minimum(d, e)
            inside ^= ((ay > y) != (by > y)) & (x < (bx - ax) * (y - ay) / ((by - ay) or 1e-9) + ax)
        return fill(np.where(inside, -d, d) - 3)  # 3 px wider all round: soft points
    for name, fn in (('car', car), ('pin', pin), ('psign', psign), ('route', route), ('plate', plate), ('tag', tag), ('star', star)):
        out[name] = shape_img(64, 64, fn, 4)
    return out


def atlas():
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'plate', 'pb'))
    import png
    def load(name):
        w, h, px = png.load(os.path.join(OUT, name))
        return np.frombuffer(bytes(px), np.uint8).reshape(h, w, 4).astype(np.float64) / 255
    A = np.zeros((1024, 2048, 4))  # left: the pieces; right: the barrier going up, 16 frames of 256 (barrier_blend.py)
    places = {}
    for name, x, y, w in (('vise_parq_logo.png', 0, 0, None), ('vise_parq_hazard.png', 0, 296, 1024), ('vise_parq_stamp.png', 0, 328, None)):
        img = load(name)
        if w is not None:
            img = img[:, :w]
        h, ww = img.shape[:2]
        A[y:y + h, x:x + ww] = img
        places[name] = (x, y, ww, h)
    P = parts()
    for name, (x, y) in (('card', (512, 336)), ('ring', (512, 472)), ('pill', (512, 608)), ('car', (512, 664)),
                         ('pin', (584, 664)), ('psign', (656, 664)), ('route', (728, 664)), ('plate', (800, 664)),
                         ('tag', (872, 664)), ('star', (944, 664))):
        img = P[name]
        h, w = img.shape[:2]
        A[y:y + h, x:x + w] = img
        places[name] = (x, y, w, h)
    for i in range(16):
        f = os.path.join(OUT, 'barrier', 'barrier_%02d.png' % i)
        img = load(os.path.join('barrier', 'barrier_%02d.png' % i))
        x, y = 1024 + (i % 4) * 256, (i // 4) * 256
        A[y:y + 256, x:x + 256] = img
    save_png(os.path.join(OUT, 'vise_parq_art.png'), A)
    for name, (x, y, w, h) in places.items():
        print('%s uv { %.5f, %.5f, %.5f, %.5f } size %d x %d' % (name, x / 2048, y / 1024, (x + w) / 2048, (y + h) / 1024, w, h))


atlas()
