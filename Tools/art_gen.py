"""Generates the game's art: rocket parts, icons and backgrounds.

    pip install pillow numpy
    python Tools/art_gen.py            (then let Godot re-import)

Look: shaded aerospace hardware, one key light from the upper right, a cool rim light from the
left, no outlines. Shapes are drawn as supersampled masks and lit with numpy. File names and canvas
sizes are what the scenes and Data/Parts/*.tres reference, so keep them when changing the art.
"""
import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
P = lambda *a: os.path.join(ROOT, *a)
S = 4  # supersampling for parts

WHITE, GRAPHITE, STEEL = (226, 229, 233), (44, 49, 57), (150, 157, 166)
RED, NAVY, GOLD = (178, 44, 34), (25, 38, 66), (196, 150, 74)
ORANGE, GREEN, VIOLET, BLUE = (205, 98, 36), (46, 112, 88), (74, 58, 120), (38, 84, 150)


def save(im, *path):
    p = P(*path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p)


def lerp(a, b, t):
    return a + (b - a) * t


# ------------------------------------------------------------------ SHADING
class Art:
    """Float RGBA canvas in supersampled pixels; every draw call takes design-space units."""

    def __init__(s, w, h):
        s.w, s.h = w, h
        s.rgb = np.zeros((h * S, w * S, 3), np.float32)
        s.a = np.zeros((h * S, w * S), np.float32)
        yy, xx = np.mgrid[0:h * S, 0:w * S].astype(np.float32)
        s.x, s.y = (xx + .5) / S, (yy + .5) / S

    def mask(s, fn):
        im = Image.new("L", (s.w * S, s.h * S), 0)
        fn(ImageDraw.Draw(im))
        return np.asarray(im, np.float32) / 255

    def poly(s, pts):
        return s.mask(lambda d: d.polygon([(x * S, y * S) for x, y in pts], fill=255))

    def rect(s, x0, y0, x1, y1, r=0):
        return s.mask(lambda d: d.rounded_rectangle([x0 * S, y0 * S, x1 * S - 1, y1 * S - 1], r * S, fill=255))

    def ell(s, cx, cy, rx, ry=None):
        ry = rx if ry is None else ry
        return (((s.x - cx) / rx) ** 2 + ((s.y - cy) / ry) ** 2 <= 1).astype(np.float32)

    def put(s, m, col, alpha=1.0):
        m = np.clip(m * alpha, 0, 1)
        col = np.asarray(col, np.float32)
        out = m + s.a * (1 - m)
        k = np.where(out > 0, m / np.maximum(out, 1e-6), 0)[..., None]
        s.rgb = s.rgb * (1 - k) + col * k
        s.a = out

    def done(s):
        rgba = np.dstack([s.rgb * s.a[..., None], s.a * 255])
        h, w = s.h, s.w
        small = rgba.reshape(h, S, w, S, 4).mean((1, 3))
        al = np.maximum(small[..., 3:4] / 255, 1e-6)
        small[..., :3] = small[..., :3] / al
        return Image.fromarray(np.clip(small + .5, 0, 255).astype(np.uint8), "RGBA")


def cyl(u, gloss=.5, tight=26):
    """Light on a vertical cylinder at u = -1..1. Returns (multiplier, added highlight)."""
    u = np.clip(u, -1, 1)
    nz = np.sqrt(np.maximum(0, 1 - u * u))
    diff = np.maximum(0, u * .60 + nz * .80)
    spec = np.maximum(0, u * .32 + nz * .947) ** (tight * 4) * gloss
    mul = .16 + .92 * diff ** 1.15
    return mul, spec


def lit(col, u, gloss=.5, tight=26):
    mul, spec = cyl(u, gloss, tight)
    col = np.asarray(col, np.float32)
    if col.ndim == 1:
        col = np.broadcast_to(col, u.shape + (3,))
    out = col * mul[..., None] + 255 * spec[..., None] * .55
    rim = np.clip((-u - .80) / .20, 0, 1) ** 2
    return np.clip(out + rim[..., None] * np.array([46, 78, 120], np.float32), 0, 255)


def seam(a, m, y, u, w=1.4, dark=.5):
    """Horizontal panel gap: dark groove with a lit lower lip."""
    a.put(m * (np.abs(a.y - y) < w / 2), (10, 12, 16), dark)
    a.put(m * (np.abs(a.y - y - w) < w / 2), (255, 255, 255), .16)


def rivets(a, m, y, cx, hw, n, r=1.5):
    for i in range(n):
        t = -math.pi / 2 + math.pi * (i + .5) / n
        x = cx + hw * math.sin(t)
        a.put(m * a.ell(x, y, r * max(.35, math.cos(t)), r), (12, 14, 18), .5)


def ring(a, cx, hw, y0, y1, col=STEEL, gloss=.8):
    m = a.rect(cx - hw, y0, cx + hw, y1, 2)
    a.put(m, lit(col, (a.x - cx) / hw, gloss, 18))
    a.put(m * (a.y > y1 - 2), (0, 0, 0), .45)
    a.put(m * (a.y < y0 + 1.2), (255, 255, 255), .25)


# ------------------------------------------------------------------ ROCKET PARTS
def nose(kind):
    a = Art(360, 200)
    cx, t = 180, np.clip(a.y / 200, 0, 1)
    ogive = lambda k: 150 * np.sqrt(np.maximum(0, 1 - (1 - k) ** 2)) ** 1.12
    prof = {
        "red_cone": lambda k: ogive(k), "starry_nose": lambda k: ogive(k) * .5 + 75 * k ** .62,
        "gold_tip": lambda k: 150 * k ** .80, "glass_dome": lambda k: 150 * np.sqrt(np.maximum(0, 1 - (1 - k) ** 2.3)),
        "green_spike": lambda k: np.where(k < .62, 72 * (k / .62) ** .85, 72 + 78 * (np.maximum(0, k - .62) / .38) ** .75),
        "mystic_nose": lambda k: 150 * k ** .52,
    }[kind]
    hw = np.maximum(prof(t), .4)
    u = (a.x - cx) / hw
    m = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1)
    base = {"red_cone": RED, "starry_nose": NAVY, "gold_tip": GRAPHITE, "glass_dome": (30, 44, 58),
            "green_spike": STEEL, "mystic_nose": (34, 32, 44)}[kind]
    a.put(m, lit(base, u, .9 if kind == "glass_dome" else .5))
    part = lambda y0, y1, col, g=.6: a.put(m * ((a.y >= y0) & (a.y < y1)), lit(col, u, g))
    if kind == "red_cone":
        part(0, 20, STEEL, .9); part(132, 140, WHITE); seam(a, m, 20, u); seam(a, m, 92, u)
    elif kind == "starry_nose":
        part(0, 16, GOLD, .9); part(120, 123, GOLD, .9); part(128, 129.5, GOLD, .9); seam(a, m, 70, u)
    elif kind == "gold_tip":
        part(0, 74, GOLD, 1.0); seam(a, m, 74, u, 2); seam(a, m, 130, u)
    elif kind == "green_spike":
        part(0, 124, GREEN, .7); seam(a, m, 124, u, 2); rivets(a, m, 131, cx, 76, 12)
    elif kind == "mystic_nose":
        hue = np.clip(.5 + .5 * u, 0, 1)[..., None]
        irid = lerp(np.array([44, 96, 130], np.float32), np.array([128, 70, 170], np.float32), hue)
        a.put(m * (a.y < 150), lit(irid, u, .9)); seam(a, m, 150, u, 2); seam(a, m, 84, u)
    elif kind == "glass_dome":
        sky = np.clip(1 - t * 1.1, 0, 1)[..., None] * np.array([70, 130, 165], np.float32)
        a.put(m, np.clip(a.rgb + sky * .55, 0, 255))
        for k in (-.62, -.22, .22, .62):   # window frames follow the curvature
            a.put(m * (np.abs(u - k) < 2.2 / hw), lit(STEEL, u, .6))
        part(92, 97, STEEL, .8)
        glare = np.exp(-((u - .42) / .10) ** 2) * np.exp(-((a.y - 62) / 34) ** 2)
        a.put(m * glare, (235, 245, 255), .75)
    ring(a, cx, 150, 180, 200, GRAPHITE if kind != "gold_tip" else STEEL)
    rivets(a, m, 190, cx, 144, 20, 1.6)
    return a.done()


def porthole(a, cx, cy, r, warm=False):
    d = np.hypot(a.x - cx, a.y - cy)
    ang = (a.x - cx) * .55 - (a.y - cy) * .83
    a.put(d < r + 11, (0, 0, 0), .35)
    bez = (150 + 85 * ang / (r + 9))[..., None] * np.array([.94, .97, 1.0], np.float32)
    a.put(d < r + 9, np.clip(bez, 30, 250))
    a.put(d < r + 2.5, np.clip(250 - bez * 1.15, 18, 200))
    g = np.clip(.5 - ang / (2.2 * r), 0, 1)[..., None]
    top, bot = ((255, 206, 140), (120, 66, 26)) if warm else ((58, 92, 126), (8, 14, 24))
    a.put(d < r, lerp(np.array(bot, np.float32), np.array(top, np.float32), 1 - g))
    crescent = (d < r - 4) & (np.hypot(a.x - cx + 7, a.y - cy - 8) > r - 2)
    a.put(crescent, (240, 248, 255), .55)
    for i in range(12):
        t = i * math.pi / 6
        a.put(a.ell(cx + (r + 5.8) * math.cos(t), cy + (r + 5.8) * math.sin(t), 1.5), (20, 24, 30), .75)


def decal(a, m, text, cx, cy, size, col, alpha=.9, vertical=False):
    f = ImageFont.truetype(P("Assets", "UI", "Fonts", "BarlowCondensed-SemiBold.ttf"), size * S)
    b = f.getbbox(text)
    t = Image.new("L", (b[2] - b[0] + 8, b[3] - b[1] + 8), 0)
    ImageDraw.Draw(t).text((4 - b[0], 4 - b[1]), text, font=f, fill=255)
    if vertical:
        t = t.rotate(90, expand=True)
    full = Image.new("L", (a.w * S, a.h * S), 0)
    full.paste(t, (int(cx * S - t.width / 2), int(cy * S - t.height / 2)))
    k, _ = cyl((a.x - 180) / 150)
    a.put(m * np.asarray(full, np.float32) / 255, np.asarray(col, np.float32) * np.clip(k, .2, 1)[..., None], alpha)


def body(kind):
    a = Art(360, 380)
    cx, u = 180, (a.x - 180) / 150
    ang = np.arcsin(np.clip(u, -1, 1))           # wrap graphics around the hull
    m = a.rect(30, 0, 330, 380)
    col = np.zeros(a.x.shape + (3,), np.float32)
    col[:] = {"classic": WHITE, "patchwork": WHITE, "striped_blue": WHITE, "steel": (172, 178, 186)}[kind]
    if kind == "classic":
        col[(a.y < 46)] = GRAPHITE
        col[(a.y > 52) & (a.y < 58)] = RED
        col[(a.y > 330)] = GRAPHITE
        col[(a.y > 282) & (a.y < 330) & (np.floor((ang + 9) / .5236) % 2 == 0)] = GRAPHITE  # roll pattern
    elif kind == "patchwork":                  # thermal tiles
        pal = np.array([WHITE, (206, 210, 215), (186, 191, 198), WHITE, (158, 165, 174)], np.float32)
        iy = np.clip(a.y // 47.5, 0, 7).astype(int)
        ix = np.floor((ang + math.pi / 2) / (math.pi / 6)).astype(int)
        col = pal[(ix * 3 + iy * 7 + (ix * iy) % 4) % 5]
        col[(iy == 0) | (iy == 7) | ((iy == 5) & (ix % 2 == 1))] = GRAPHITE
        col[(iy == 6) & (ix % 2 == 0)] = ORANGE
    elif kind == "striped_blue":
        col[np.floor((ang + 9 + .13) / .2618) % 2 == 0] = BLUE
        col[(a.y < 30) | (a.y > 350)] = NAVY
    elif kind == "steel":                      # brushed stainless
        rng = np.random.default_rng(5)
        streak = np.repeat(rng.normal(0, 5, (380 * S // 2, 1)), 2, 0).astype(np.float32)
        bands = 7 * np.sin(a.y / 9) + 5 * np.sin(u * 13 + a.y / 60)
        col = col + (streak + bands)[..., None]
    a.put(m, lit(col, u, .9 if kind == "steel" else .42, 14 if kind == "steel" else 26))
    if kind == "patchwork":
        for i in range(1, 8): seam(a, m, i * 47.5, u, 1.2, .45)
        for i in range(1, 6):
            xk = cx + 150 * math.sin(-math.pi / 2 + i * math.pi / 6)
            a.put(m * (np.abs(a.x - xk) < .7), (10, 12, 16), .45)
    else:
        for y in ((76, 152, 228, 304) if kind == "steel" else (70, 270)):
            seam(a, m, y, u); rivets(a, m, y + 7, cx, 146, 26, 1.3)
    # umbilical raceway on the shadow side
    a.put(a.rect(62, 64, 76, 330, 3), lit(tuple(int(c * .82) for c in (WHITE if kind != "steel" else STEEL)), u - .1, .2))
    a.put(a.rect(76, 64, 78, 330), (0, 0, 0), .35)
    porthole(a, cx, 168, 34, kind == "steel")
    if kind != "patchwork":
        decal(a, m, "SR-1", 262, 176, 34, RED if kind != "steel" else (40, 44, 52), .9, True)
    a.put(m * np.clip(1 - a.y / 14, 0, 1), (0, 0, 0), .5)        # contact shadow under the nose ring
    ring(a, cx, 150, 366, 380, STEEL)
    return a.done()


def fins(kind):
    pts, col = {"swept_red": ([(130, 40), (30, 190), (16, 285), (120, 250)], RED),
                "tri_yellow": ([(130, 110), (12, 285), (125, 250)], GOLD),
                "curved_orange": (None, ORANGE),
                "big_wings": ([(130, 20), (0, 150), (0, 290), (125, 235)], (58, 56, 78))}[kind]
    if pts is None:                            # ogive planform
        pts = [(130 - 118 * math.sin(t * math.pi / 2) ** 1.5, 50 + 235 * (1 - math.cos(t * math.pi / 2))) for t in np.linspace(0, 1, 40)]
        pts += [(70, 262), (125, 240)]
    a = Art(460, 300)
    for mirror in (False, True):
        q = [((460 - x) if mirror else x, y) for x, y in pts]
        m = a.poly(q)
        dx = (460 - a.x) if mirror else a.x    # distance from the tip side
        light = (.98 if mirror else .50) + .20 * (dx - 60) / 80 - .16 * (a.y - 150) / 150
        a.put(m, np.clip(np.asarray(col, np.float32) * np.clip(light, .12, 1.25)[..., None], 0, 255))
        # inset panel, bare-metal leading edge, dark trailing edge
        ctr = np.mean(q, 0)
        inner = [tuple(ctr + (np.array(p) - ctr) * .74) for p in q]
        a.put(a.poly(inner), (0, 0, 0), .14)
        def edge(p, c, w, al):
            a.put(m * a.mask(lambda d: d.line([(x * S, y * S) for x, y in p], fill=255, width=int(w * S), joint="curve")), c, al)
        lead = q[:-1] if kind != "curved_orange" else q[:40]
        tail = q[-2:] if kind != "curved_orange" else q[39:]
        edge(lead, (224, 230, 238) if mirror else (126, 142, 164), 7, .9)
        edge(tail, (12, 14, 18), 9, .7)
        hinge = [(ctr[0] * .4 + tail[-1][0] * .6, tail[-1][1] - 30), (ctr[0] * .75 + q[-2][0] * .25, ctr[1] + 36)]
        edge(hinge, (8, 10, 14), 1.6, .6)
    return a.done()


def engine(kind):
    a = Art(360, 120)

    def bell(cx, w, y0, y1, col, glow=None):
        t = np.clip((a.y - y0) / (y1 - y0), 0, 1)
        hw = w * (.40 + .60 * (1 - (1 - t) ** 1.9)) / 2
        m = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1) * ((a.y >= y0) & (a.y <= y1))
        u = (a.x - cx) / hw
        heat = np.clip((t - .25) / .75, 0, 1)[..., None] * np.array([26, 2, -14], np.float32)
        a.put(m, np.clip(lit(col, u, .9, 16) + heat, 0, 255))
        for k in np.arange(.14, .97, .12):     # cooling channels
            a.put(m * (np.abs(a.y - lerp(y0, y1, k)) < .7), (6, 8, 12), .45)
        ry = w * .075                          # looking slightly up into the bell
        ex = a.ell(cx, y1 - 1, w / 2, ry)
        a.put(ex, lit(STEEL, (a.x - cx) / (w / 2), .8))
        a.put(a.ell(cx, y1 - .5, w / 2 - 3, ry - 2), glow or (12, 12, 15))

    plate = lambda x0, x1, c=GRAPHITE: (a.put(a.rect(x0, 0, x1, 20, 3), lit(c, (a.x - 180) / ((x1 - x0) / 2), .5)),
                                       a.put(a.rect(x0, 16, x1, 20), (0, 0, 0), .4))
    col = (108, 112, 120)
    if kind == "single_nozzle":
        bell(180, 176, 14, 106, col); plate(96, 264)
    elif kind == "double_nozzle":
        bell(118, 122, 14, 110, col); bell(242, 122, 14, 110, col); plate(56, 304)
    elif kind == "triple_nozzle":
        for x in (82, 278, 180): bell(x, 104, 14, 111, (150, 126, 100))
        plate(40, 320)
    elif kind == "plasma":
        bell(180, 196, 14, 104, (70, 76, 100), (120, 226, 246)); plate(76, 284, VIOLET)
        a.put(np.exp(-((a.x - 180) / 60) ** 2 - ((a.y - 104) / 7) ** 2) * (a.y < 119), (210, 250, 255), .8)
    return a.done()


def patch(kind):
    """Mission-patch decals."""
    a = Art(256, 256)
    d = np.hypot(a.x - 128, a.y - 128)
    field = {"smiley": NAVY, "star": (30, 34, 42), "heart": (96, 28, 30), "planet": (24, 58, 70)}[kind]
    sh = (1.08 - .30 * (a.y - 128) / 110 + .12 * (a.x - 128) / 110)[..., None]
    a.put(d < 108, np.array(GOLD, np.float32) * sh)
    a.put(d < 101, np.array(field, np.float32) * sh)
    a.put((d < 93) & (d > 91), np.array(GOLD, np.float32) * sh)
    ivory = np.array((232, 226, 210), np.float32) * np.clip(sh, 0, 1.08)
    if kind == "smiley":                       # rocket and orbit roundel
        hw = np.where(a.y < 100, 17 * np.sqrt(np.clip((a.y - 58) / 42, 0, 1)), 17)
        a.put((np.abs(a.x - 128) < hw) & (a.y > 58) & (a.y < 170), ivory)
        a.put(a.poly([(111, 136), (88, 182), (111, 170)]), ivory); a.put(a.poly([(145, 136), (168, 182), (145, 170)]), ivory)
        e = np.hypot((a.x - 128) / 82, (a.y - 140) / 24)
        a.put((np.abs(e - 1) < .055) & ~((np.abs(a.x - 128) < 22) & (a.y < 140)), np.array(GOLD, np.float32) * sh)
    elif kind == "star":
        pts = [(128 + (68 if i % 2 == 0 else 27) * math.cos(math.radians(-90 + 36 * i)), 132 + (68 if i % 2 == 0 else 27) * math.sin(math.radians(-90 + 36 * i))) for i in range(10)]
        a.put(a.poly(pts), ivory)
        for i in range(0, 10, 1):              # faceted
            a.put(a.poly([(128, 132), pts[i], pts[(i + 1) % 10]]), (0, 0, 0), .22 if i % 2 else 0)
    elif kind == "heart":                      # valor shield
        a.put(a.poly([(80, 78), (176, 78), (176, 134), (128, 190), (80, 134)]), ivory)
        for i, y in enumerate((118, 144)):
            a.put(a.poly([(88, y + 14), (128, y - 12), (168, y + 14), (168, y + 25), (128, y - 1), (88, y + 25)]), field)
    elif kind == "planet":
        pd = np.hypot(a.x - 128, a.y - 128)
        a.put(pd < 46, ivory * np.clip(1.05 + (a.x - 128 - (a.y - 128)) / 130, .35, 1.1)[..., None])
        xr, yr = (a.x - 128) * .94 + (a.y - 128) * .34, -(a.x - 128) * .34 + (a.y - 128) * .94
        e = np.hypot(xr / 80, yr / 20)
        a.put((np.abs(e - 1) < .07) & ~((pd < 46) & (yr < 0)), np.array(GOLD, np.float32) * sh)
    return a.done()


def fit_icon(im, size=256, box=220):
    im = im.crop(im.getbbox())
    r = min(box / im.width, box / im.height)
    im = im.resize((max(1, int(im.width * r)), max(1, int(im.height * r))), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(im, ((size - im.width) // 2, (size - im.height) // 2), im)
    return out


PARTS = {  # file id -> (generator, kind). Names, prices and stats live in Data/Parts/*.tres
    "red_cone": (nose, "red_cone"), "starry_nose": (nose, "starry_nose"), "gold_tip": (nose, "gold_tip"),
    "glass_dome": (nose, "glass_dome"), "green_spike": (nose, "green_spike"), "mystic_nose": (nose, "mystic_nose"),
    "classic_body": (body, "classic"), "patchwork_body": (body, "patchwork"),
    "striped_body": (body, "striped_blue"), "steel_body": (body, "steel"),
    "swept_red": (fins, "swept_red"), "tri_yellow": (fins, "tri_yellow"),
    "curved_orange": (fins, "curved_orange"), "big_wings": (fins, "big_wings"),
    "single_nozzle": (engine, "single_nozzle"), "double_nozzle": (engine, "double_nozzle"),
    "triple_nozzle": (engine, "triple_nozzle"), "plasma_engine": (engine, "plasma"),
    "smiley": (patch, "smiley"), "gold_star": (patch, "star"), "heart": (patch, "heart"), "mini_planet": (patch, "planet"),
}


def gen_parts():
    for pid, (fn, kind) in PARTS.items():
        sp = fn(kind)
        save(sp, "Assets", "Parts", pid + "_sprite.png")
        save(fit_icon(sp), "Assets", "Parts", pid + "_icon.png")


# ------------------------------------------------------------------ LINE ICONS (24-unit grid, white)
class Pen:
    def __init__(s, w, h, unit=24, stroke=1.6):
        s.k = 8 * min(w, h) / unit
        s.ox, s.oy = (w * 8 - unit * s.k) / 2, (h * 8 - unit * s.k) / 2
        s.w, s.h, s.sw = w, h, stroke
        s.im = Image.new("L", (w * 8, h * 8), 0)
        s.d = ImageDraw.Draw(s.im)

    def pt(s, p): return (s.ox + p[0] * s.k, s.oy + p[1] * s.k)

    def line(s, *pts, w=None, close=False):
        pts = list(pts) + ([pts[0]] if close else [])
        q, wd = [s.pt(p) for p in pts], (w or s.sw) * s.k
        s.d.line(q, fill=255, width=int(wd))
        for x, y in q: s.d.ellipse([x - wd / 2, y - wd / 2, x + wd / 2, y + wd / 2], fill=255)

    def arc(s, cx, cy, rx, a0=0, a1=360, ry=None, rot=0, w=None):
        ry = rx if ry is None else ry
        c, n = math.radians(rot), max(8, int(abs(a1 - a0) / 4))
        pts = []
        for i in range(n + 1):
            t = math.radians(a0 + (a1 - a0) * i / n)
            x, y = rx * math.cos(t), ry * math.sin(t)
            pts.append((cx + x * math.cos(c) - y * math.sin(c), cy + x * math.sin(c) + y * math.cos(c)))
        s.line(*pts, w=w)

    def fill(s, *pts, v=255): s.d.polygon([s.pt(p) for p in pts], fill=v)

    def dot(s, x, y, r, v=255):
        (px, py), r = s.pt((x, y)), r * s.k
        s.d.ellipse([px - r, py - r, px + r, py + r], fill=v)

    def out(s, name, col=(255, 255, 255)):
        al = s.im.resize((s.w, s.h), Image.LANCZOS)
        im = Image.new("RGBA", (s.w, s.h), col + (0,)); im.putalpha(al)
        save(im, "Assets", "UI", name + ".png")


def star(cx, cy, r, k=.42):
    return [(cx + (r if i % 2 == 0 else r * k) * math.cos(math.radians(-90 + 36 * i)), cy + (r if i % 2 == 0 else r * k) * math.sin(math.radians(-90 + 36 * i))) for i in range(10)]


def rocket(p):
    p.line((12, 2.5), (15.6, 7), (15.6, 15.5), (8.4, 15.5), (8.4, 7), close=True)
    p.line((8.4, 11), (5, 15), (5, 19), (8.4, 16.5)); p.line((15.6, 11), (19, 15), (19, 19), (15.6, 16.5))
    p.arc(12, 9, 1.5); p.line((12, 18.5), (12, 21.5))


def gen_icons():
    def icon(name, w, h, fn, col=(255, 255, 255), stroke=1.6):
        p = Pen(w, h, 24, stroke); fn(p); p.out(name, col)
    L = lambda *ops: (lambda p: [getattr(p, o[0])(*o[1], **(o[2] if len(o) > 2 else {})) for o in ops])
    icon("star", 96, 96, lambda p: p.fill(*star(12, 12.6, 10)), (242, 178, 76))
    def nut(p):
        p.fill(*[(12 + 10 * math.cos(math.radians(60 * i)), 12 + 10 * math.sin(math.radians(60 * i))) for i in range(6)]); p.dot(12, 12, 4.4, 0)
    icon("bolt", 96, 96, nut, (160, 176, 196))
    icon("lock", 96, 96, L(("line", [(5, 11), (19, 11), (19, 21), (5, 21)], {"close": True}), ("arc", [12, 8, 4.4, 180, 360]),
         ("line", [(7.6, 8), (7.6, 11)]), ("line", [(16.4, 8), (16.4, 11)]), ("line", [(12, 15), (12, 17.4)])))
    icon("arrow_back", 72, 72, L(("line", [(20, 12), (4, 12)]), ("line", [(10.5, 5.5), (4, 12), (10.5, 18.5)])))
    icon("trash", 64, 64, L(("line", [(4, 6.5), (20, 6.5)]), ("line", [(9, 6.5), (9, 3.5), (15, 3.5), (15, 6.5)]),
         ("line", [(6, 6.5), (7, 21), (17, 21), (18, 6.5)]), ("line", [(10, 11), (10, 16.5)]), ("line", [(14, 11), (14, 16.5)])))
    icon("save", 64, 64, L(("line", [(4, 4), (16, 4), (20, 8), (20, 20), (4, 20)], {"close": True}),
         ("line", [(7.5, 20), (7.5, 13.5), (16.5, 13.5), (16.5, 20)]), ("line", [(8, 4), (8, 8), (14, 8)])))
    icon("bulb", 48, 48, L(("arc", [12, 12, 9.4]), ("line", [(12, 11), (12, 16.5)]), ("dot", [12, 7.6, 1.2])))
    def gear(p):
        for i in range(8):
            t = math.radians(45 * i)
            p.line((12 + 7 * math.cos(t), 12 + 7 * math.sin(t)), (12 + 9.8 * math.cos(t), 12 + 9.8 * math.sin(t)), w=2.6)
        p.arc(12, 12, 6.8); p.arc(12, 12, 2.6)
    icon("gear", 80, 80, gear)
    icon("music", 56, 56, L(("arc", [6.5, 18, 2.8]), ("arc", [17, 16, 2.8]), ("line", [(9.3, 18), (9.3, 5.5), (19.8, 3.2), (19.8, 16)])))
    icon("speaker", 56, 56, L(("line", [(3.5, 9.5), (7, 9.5), (11.5, 5.5), (11.5, 18.5), (7, 14.5), (3.5, 14.5)], {"close": True}),
         ("arc", [11.5, 12, 4.4, -45, 45]), ("arc", [11.5, 12, 8.4, -48, 48])))
    icon("door", 64, 64, L(("line", [(10, 4), (4.5, 4), (4.5, 20), (10, 20)]), ("line", [(9.5, 12), (20, 12)]), ("line", [(15.5, 7.5), (20, 12), (15.5, 16.5)])))
    icon("menu_fly", 110, 110, rocket)
    icon("menu_build", 120, 120, L(("line", [(3.5, 20.5), (12, 12)], {"w": 3.0}), ("arc", [15.8, 8.2, 5, -20, 290], {"w": 2.0}), ("line", [(13.2, 10.8), (10.5, 13.5)], {"w": 3.0})))
    icon("menu_hangar", 72, 72, L(("line", [(3, 20.5), (3, 10), (12, 4), (21, 10), (21, 20.5)], {"close": True}),
         ("line", [(7, 20.5), (7, 13), (17, 13), (17, 20.5)]), ("line", [(7, 16.8), (17, 16.8)])))
    def planet(p):
        p.arc(12, 12, 5.8); p.arc(12, 12, 11, -28, 208, 3.4, -20)
    icon("menu_map", 80, 80, planet)
    icon("menu_badge", 72, 72, L(("arc", [12, 9, 6.2]), ("line", [(8, 14), (6.5, 21.5), (12, 18.5), (17.5, 21.5), (16, 14)]), ("fill", star(12, 9.2, 3.4))))
    icon("menu_scope", 72, 72, L(("line", [(3, 10), (17, 4), (19.5, 9), (5.5, 15)], {"close": True}), ("line", [(11, 13), (7.5, 21)]), ("line", [(11, 13), (14.5, 21)])))
    icon("tab_nose", 72, 72, lambda p: (p.line(*[(12 - 7 * (t / 12) ** .55, 4 + 14 * t / 12) for t in range(13)]), p.line(*[(12 + 7 * (t / 12) ** .55, 4 + 14 * t / 12) for t in range(13)]), p.line((4, 20), (20, 20))))
    icon("tab_body", 72, 72, L(("line", [(7, 3), (17, 3), (17, 21), (7, 21)], {"close": True}), ("arc", [12, 9.5, 2.2]), ("line", [(7, 16), (17, 16)])))
    icon("tab_fins", 72, 72, L(("line", [(9, 3), (9, 17)]), ("line", [(15, 3), (15, 17)]), ("line", [(9, 9), (3, 16), (3, 21), (9, 17)]), ("line", [(15, 9), (21, 16), (21, 21), (15, 17)])))
    icon("tab_engine", 72, 72, L(("line", [(8, 3), (16, 3)]), ("line", [(9.5, 3), (9.5, 7), (5.5, 15), (18.5, 15), (14.5, 7), (14.5, 3)]), ("line", [(9, 18.5), (9, 21)]), ("line", [(12, 18.5), (12, 22)]), ("line", [(15, 18.5), (15, 21)])))
    icon("tab_sticker", 72, 72, L(("line", [(12, 2.5), (20, 5.5), (20, 12), (17, 17.5), (12, 21.5), (7, 17.5), (4, 12), (4, 5.5)], {"close": True}), ("fill", star(12, 11.4, 4.2))))
    icon("undo", 64, 64, L(("line", [(8.5, 4.5), (4, 9), (8.5, 13.5)]), ("line", [(4, 9), (14, 9)]), ("arc", [14, 14, 5, -90, 90]), ("line", [(14, 19), (9, 19)])))
    icon("redo", 64, 64, L(("line", [(15.5, 4.5), (20, 9), (15.5, 13.5)]), ("line", [(20, 9), (10, 9)]), ("arc", [10, 14, 5, 90, 270]), ("line", [(10, 19), (15, 19)])))
    icon("play", 56, 56, L(("line", [(9, 4.5), (16.5, 12), (9, 19.5)], {"w": 2.0})))
    icon("avatar", 128, 128, L(("arc", [12, 11, 8.2], {"w": 1.1}), ("line", [(6.8, 9), (8.5, 7), (15.5, 7), (17.2, 9), (17.2, 12), (15, 14.5), (9, 14.5), (6.8, 12)], {"w": 1.1, "close": True}),
         ("line", [(6, 17), (4.5, 21.5), (19.5, 21.5), (18, 17)], {"w": 1.1})))
    for name, on in (("toggle_on", True), ("toggle_off", False)):
        im = Image.new("RGBA", (64 * 8, 36 * 8), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
        d.rounded_rectangle([16, 24, 64 * 8 - 16, 36 * 8 - 24], 120, fill=(38, 120, 150, 255) if on else (24, 32, 46, 255), outline=(96, 206, 236, 255) if on else (92, 108, 130, 255), width=12)
        x = 47 if on else 17
        d.ellipse([(x - 9) * 8, 9 * 8, (x + 9) * 8, 27 * 8], fill=(240, 246, 252, 255) if on else (140, 154, 174, 255))
        save(im.resize((64, 36), Image.LANCZOS), "Assets", "UI", name + ".png")


# ------------------------------------------------------------------ BACKGROUNDS
def value_noise(px, py, rng, octaves=6, pers=.5):
    out, amp, tot = np.zeros(px.shape, np.float32), 1.0, 0.0
    for _ in range(octaves):
        g = rng.random((256, 256), np.float32)
        ix, iy = np.floor(px).astype(int), np.floor(py).astype(int)
        fx, fy = px - ix, py - iy
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        at = lambda i, j: g[(iy + j) & 255, (ix + i) & 255]
        out += amp * lerp(lerp(at(0, 0), at(1, 0), fx), lerp(at(0, 1), at(1, 1), fx), fy)
        tot += amp; amp *= pers; px, py = px * 2.03 + 17.3, py * 2.03 + 9.1
    return out / tot


def finish(rgb, rng):
    rgb = rgb + rng.normal(0, 1.1, rgb.shape[:2] + (1,))        # dither so dark gradients do not band
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")


def starfield(w, h, rng, n, density=None):
    im = np.zeros((h, w, 3), np.float32)
    for _ in range(n):
        x, y = rng.integers(3, w - 3), rng.integers(3, h - 3)
        if density is not None and rng.random() > density[y, x]: continue
        b = 40 + 190 * rng.random() ** 5
        tint = np.array([[1, .93, .84], [1, 1, 1], [.82, .90, 1]][rng.integers(3)], np.float32)
        im[y, x] += b * tint
        if b > 120:
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): im[y + dy, x + dx] += b * .34 * tint
    return im


def space(w, h, rng, n=2600):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    neb = value_noise(xx / 420, yy / 420, rng)
    band = np.exp(-(((yy - h * .30) + (xx - w * .5) * .32) / 260) ** 2)
    rgb = np.zeros((h, w, 3), np.float32) + np.array([5, 7, 12], np.float32)
    k = np.clip((neb - .36) * 2.4, 0, 1) * (.22 + .78 * band)
    rgb += k[..., None] * np.array([20, 27, 44], np.float32)
    return rgb + starfield(w, h, rng, n, .35 + .65 * band), xx, yy


def gen_menu_bg():
    W, H = 1920, 1080
    rng = np.random.default_rng(21)
    rgb, xx, yy = space(W, H, rng)
    cx, cy, R = 1500., 2010., 1250.
    dx, dy = (xx - cx) / R, (yy - cy) / R
    r = np.hypot(dx, dy)
    disc = np.clip((1 - r) * R + .5, 0, 1)
    nz = np.sqrt(np.maximum(0, 1 - r * r))
    sun = np.array([.66, -.66, .36]); sun /= np.linalg.norm(sun)
    day = dx * sun[0] + dy * sun[1] + nz * sun[2]
    lon, lat = np.arctan2(dx, nz + 1e-4), np.arcsin(np.clip(dy, -1, 1))
    land = np.clip((value_noise(lon * 5 + 40, lat * 5 + 40, rng, 7) - .53) * 9, 0, 1)
    warp = value_noise(lon * 6 + 9, lat * 9 + 70, rng, 4)
    cloud = value_noise(lon * 13 + warp * 1.6 + 100, lat * 24 + warp * 2.0 + 100, rng, 8, .62)
    cloud = np.clip((cloud - .46) * 3.6, 0, 1) ** 1.3
    rough = value_noise(lon * 40, lat * 40 + 60, rng, 4)
    surf = lerp(np.array([12, 38, 74], np.float32), np.array([62, 66, 54], np.float32) * (.6 + .8 * rough[..., None]), land[..., None])
    surf = lerp(surf, np.array([222, 230, 238], np.float32), cloud[..., None] * .80)
    lum = np.clip(day * 1.0 + .02, 0, 1) ** 1.25
    col = surf * lum[..., None]
    fres = (1 - nz) ** 3.2
    col += fres[..., None] * np.array([70, 140, 215], np.float32) * np.clip(day + .30, 0, 1)[..., None]
    city = (value_noise(lon * 90, lat * 90, rng, 3) > .68) * land * (1 - cloud) * np.clip(.02 - day, 0, .12) * 8
    col += city[..., None] * np.array([210, 150, 80], np.float32)
    rgb = rgb * (1 - disc[..., None]) + col * disc[..., None]
    alt = np.maximum(0, (r - 1) * R)
    side = np.clip((dx * sun[0] + dy * sun[1]) / np.maximum(r, 1e-3) + .12, 0, 1.1)
    halo = (np.exp(-alt / 9) * 1.0 + np.exp(-alt / 46) * .34) * side * (1 - disc)
    rgb += halo[..., None] * np.array([96, 170, 250], np.float32)
    sx, sy = 1960., 560.                                        # sun just out of frame
    sd = np.hypot(xx - sx, yy - sy)
    rgb += (np.exp(-sd / 170) * 105 + np.exp(-sd / 620) * 30)[..., None] * np.array([1, .86, .68], np.float32)
    rgb *= (1 - .62 * np.clip(1 - xx / 900, 0, 1) ** 1.1)[..., None]   # calm area behind the menu
    save(finish(rgb, rng), "Assets", "UI", "Backgrounds", "menu_bg.png")


def gen_workshop_bg():
    W, H = 1920, 1080
    rng = np.random.default_rng(11)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    rgb = np.zeros((H, W, 3), np.float32) + np.array([12, 16, 23], np.float32)
    rgb += (np.exp(-((xx - 1280) / 760) ** 2 - ((yy - 380) / 520) ** 2) * 1.0)[..., None] * np.array([16, 23, 33], np.float32)
    im = Image.new("L", (W, H), 0); d = ImageDraw.Draw(im)      # out-of-focus hangar trusses
    for x in range(-60, W + 120, 240):
        d.line([(x, 0), (x, H)], fill=120, width=14)
        for y in range(-40, H, 160): d.line([(x, y), (x + 240, y + 160)], fill=56, width=6); d.line([(x + 240, y), (x, y + 160)], fill=56, width=6)
    tr = np.asarray(im.filter(ImageFilter.GaussianBlur(7)), np.float32) / 255
    rgb += tr[..., None] * np.array([9, 12, 17], np.float32)
    save(finish(rgb, rng), "Assets", "UI", "Backgrounds", "workshop_bg.png")


def gen_bay(w=1204, h=820, cx=470, floor=742):
    """Assembly bay: drafting grid, work light and turntable. Lives inside the bay node, so it always
    lines up with the rocket whatever the window shape. cx/floor match RocketAnchor in build_scenes.gd."""
    rng = np.random.default_rng(4)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rgb = np.zeros((h, w, 3), np.float32) + np.array([11, 17, 27], np.float32)
    rgb += np.exp(-((xx - cx) / 330) ** 2 - ((yy - 380) / 400) ** 2)[..., None] * np.array([27, 42, 60], np.float32)
    for step, al in ((20, 5), (100, 13)):
        g = (((xx - cx) % step) < 1) | (((yy - floor) % step) < 1)
        rgb += (g * al)[..., None] * np.array([.62, .86, 1.0], np.float32)
    cone = np.clip(1 - np.abs(xx - cx) / (60 + yy * .42), 0, 1) ** 1.4 * np.clip(1 - yy / 900, 0, 1)
    rgb += cone[..., None] * np.array([17, 22, 27], np.float32)
    e = np.hypot((xx - cx) / 300, (yy - floor - 8) / 40)
    top = np.clip((1 - e) * 60, 0, 1)
    rgb = lerp(rgb, (np.array([46, 56, 69], np.float32) * (1.0 + .5 * (xx - cx) / 300)[..., None]), top[..., None])
    side = ((np.hypot((xx - cx) / 300, (yy - floor - 26) / 40) < 1) & (e >= 1) & (yy > floor)).astype(np.float32)
    rgb = lerp(rgb, np.array([20, 25, 33], np.float32), side[..., None])
    for rr, c in ((.985, (120, 138, 160)), (.72, (242, 178, 76))):
        rgb += (np.exp(-((e - rr) / .008) ** 2) * .55)[..., None] * np.array(c, np.float32)
    sh = np.exp(-((xx - cx + 14) / 120) ** 2 - ((yy - floor - 6) / 15) ** 2) * top
    rgb *= (1 - .72 * sh)[..., None]
    im = finish(rgb, rng); d = ImageDraw.Draw(im)
    f = ImageFont.truetype(P("Assets", "UI", "Fonts", "BarlowCondensed-Medium.ttf"), 17)
    px_m = 644 / 5.0                                # rocket is 5 m tall, 644 px on screen
    for i in range(0, 51):                                      # height scale
        y = floor - i * px_m / 10
        d.line([(40, y), (40 + (18 if i % 10 == 0 else 10 if i % 5 == 0 else 6), y)], fill=(110, 132, 158), width=1)
        if i % 10 == 0: d.text((64, y - 11), "%d m" % (i // 10), font=f, fill=(128, 148, 172))
    save(im, "Assets", "UI", "Backgrounds", "bay_bg.png")


def gen_flight_bg():
    rng = np.random.default_rng(3)
    save(finish(space(1920, 1080, rng)[0], rng), "Assets", "UI", "Backgrounds", "flight_bg.png")


def gen_ghost():
    im = Image.new("L", (520 * 4, 800 * 4), 0); d = ImageDraw.Draw(im)
    def dash(pts, on=11, off=8):
        pos = 0.
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            L, t = math.hypot(x1 - x0, y1 - y0), 0.
            while t < L:
                st = min(.5, L - t) + 1e-3
                if pos % (on + off) < on:
                    d.line([((x0 + (x1 - x0) * t / L) * 4, (y0 + (y1 - y0) * t / L) * 4), ((x0 + (x1 - x0) * min(1, (t + st) / L)) * 4, (y0 + (y1 - y0) * min(1, (t + st) / L)) * 4)], fill=255, width=8)
                t += st; pos += st
    cx, cy = 260, 400
    hw = lambda y: 150 * math.sqrt(1 - (1 - y / 200) ** 2) ** 1.12
    dash([(cx - hw(y), cy - 390 + y) for y in range(200, -1, -4)] + [(cx + hw(y), cy - 390 + y) for y in range(0, 201, 4)])
    dash([(cx - 150, cy - 190), (cx - 150, cy + 190), (cx + 150, cy + 190), (cx + 150, cy - 190), (cx - 150, cy - 190)])
    for s in (-1, 1):
        dash([(cx + s * 150, cy + 60), (cx + s * 200, cy + 150), (cx + s * 214, cy + 245), (cx + s * 150, cy + 222)])
        dash([(cx + s * 62 - 24, cy + 196), (cx + s * 62 - 61, cy + 306), (cx + s * 62 + 61, cy + 306), (cx + s * 62 + 24, cy + 196)])
    im = im.resize((520, 800), Image.LANCZOS)
    out = Image.new("RGBA", im.size, (126, 198, 232, 0)); out.putalpha(im.point(lambda v: int(v * .8)))
    save(out, "Assets", "UI", "ghost.png")


if __name__ == "__main__":
    gen_parts(); gen_ghost(); gen_icons(); gen_menu_bg(); gen_workshop_bg(); gen_bay(); gen_flight_bg()
    print("art done")
