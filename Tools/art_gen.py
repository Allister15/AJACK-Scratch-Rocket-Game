"""Generates the game's art: rocket parts, icons and backgrounds.

    pip install pillow numpy
    python Tools/art_gen.py            (then let Godot re-import)

Look: shaded aerospace hardware, one key light from the upper right, a cool rim light from the
left, no outlines. Shapes are drawn as supersampled masks and lit with numpy. File names and canvas
sizes are what the scenes and Data/Parts/*.tres reference, so keep them when changing the art.
"""
import json, math, os, sys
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


# ------------------------------------------------------------------ SFS 24-PART HARDWARE SUITE
def decal_on(a, m, text, cx, cy, size, col, hull_cx=180.0, hull_hw=150.0, alpha=.9, vertical=False):
    f = ImageFont.truetype(P("Assets", "UI", "Fonts", "BarlowCondensed-SemiBold.ttf"), int(size * S))
    b = f.getbbox(text)
    t = Image.new("L", (b[2] - b[0] + 8, b[3] - b[1] + 8), 0)
    ImageDraw.Draw(t).text((4 - b[0], 4 - b[1]), text, font=f, fill=255)
    if vertical:
        t = t.rotate(90, expand=True)
    full = Image.new("L", (a.w * S, a.h * S), 0)
    full.paste(t, (int(cx * S - t.width / 2), int(cy * S - t.height / 2)))
    k, _ = cyl((a.x - hull_cx) / hull_hw)
    a.put(m * np.asarray(full, np.float32) / 255, np.asarray(col, np.float32) * np.clip(k, .2, 1)[..., None], alpha)


def bolt_head(a, cx, cy, r=2.6, col=STEEL):
    d = np.hypot(a.x - cx, a.y - cy)
    a.put(d < r + 1.2, (8, 10, 14), .55)
    u = np.clip((a.x - cx) / max(r, .5), -1, 1)
    a.put(d < r, lit(col, u, .7, 18))
    a.put((d < r * .62) & (np.abs(a.y - cy) < .75), (12, 14, 18), .65)


def hatch_panel(a, m, x0, y0, x1, y1, cx, hw, col, r=4, gloss=.48):
    hm = m * a.rect(x0, y0, x1, y1, r)
    a.put(m * a.rect(x0 - 1.5, y0 - 1.5, x1 + 1.5, y1 + 1.5, r + 1), (8, 10, 14), .55)
    u = (a.x - cx) / hw
    a.put(hm, lit(col, u, gloss, 22))
    a.put(hm * (a.y < y0 + 2.2), (255, 255, 255), .20)
    a.put(hm * (a.y > y1 - 2.2), (0, 0, 0), .35)
    for bx in (x0 + 5, x1 - 5):
        for by in (y0 + 5, y1 - 5):
            a.put(hm * a.ell(bx, by, 1.5), (14, 16, 20), .65)


def ell_porthole(a, cx, cy, rx, ry, warm=True, bezel=6.0):
    dn = np.hypot((a.x - cx) / rx, (a.y - cy) / ry)
    bo = np.hypot((a.x - cx) / (rx + bezel), (a.y - cy) / (ry + bezel))
    bi = np.hypot((a.x - cx) / (rx + 1.8), (a.y - cy) / (ry + 1.8))
    ang = (a.x - cx) / max(rx, 1.0) * .55 - (a.y - cy) / max(ry, 1.0) * .83
    a.put(bo < 1.06, (0, 0, 0), .35)
    bez = (146 + 84 * ang)[..., None] * np.array([.94, .97, 1.0], np.float32)
    a.put(bo < 1.0, np.clip(bez, 30, 250))
    a.put(bi < 1.0, np.clip(248 - bez * 1.15, 18, 200))
    g = np.clip(.5 - ang * .45, 0, 1)[..., None]
    top, bot = ((255, 210, 142), (118, 64, 24)) if warm else ((62, 104, 138), (10, 18, 30))
    a.put(dn < 1.0, lerp(np.array(bot, np.float32), np.array(top, np.float32), 1 - g))
    crescent = (dn < .86) & (np.hypot((a.x - cx + rx * .20) / rx, (a.y - cy - ry * .22) / ry) > .88)
    a.put(crescent, (242, 249, 255), .55)


def tube(a, p0, p1, radius, col, gloss=.78, end_caps=True):
    """3D cylindrically shaded metallic strut/pipe from p0 to p1."""
    x0, y0 = p0
    x1, y1 = p1
    dx, dy = x1 - x0, y1 - y0
    L = max(math.hypot(dx, dy), 1e-4)
    tx, ty = dx / L, dy / L
    # Perpendicular normal oriented roughly upper-right
    nx, ny = -ty, tx
    if nx * .6 - ny * .8 < 0:
        nx, ny = -nx, -ny
    px, py = a.x - x0, a.y - y0
    along = px * tx + py * ty
    perp = px * nx + py * ny
    if end_caps:
        clamped = np.clip(along, 0.0, L)
        dist = np.hypot(a.x - (x0 + tx * clamped), a.y - (y0 + ty * clamped))
    else:
        dist = np.where((along >= 0) & (along <= L), np.abs(perp), radius + 4.0)
    m = np.clip((radius - dist) * S + .5, 0, 1)
    u = np.clip(perp / max(radius, .5), -1, 1)
    a.put(m, lit(col, u, gloss, 22))
    return m


def bell_nozzle(a, cx, w, y0, y1, col, throat_ratio=.40, exp_p=1.9, heat_tint=(26, 2, -14),
                ring_step=.12, glow=None, gloss=.9, stiff_ys=()):
    t = np.clip((a.y - y0) / max(y1 - y0, 1.0), 0, 1)
    hw = w * (throat_ratio + (1.0 - throat_ratio) * (1.0 - (1.0 - t) ** exp_p)) / 2.0
    m = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1) * ((a.y >= y0) & (a.y <= y1))
    u = (a.x - cx) / np.maximum(hw, .5)
    heat = np.clip((t - .28) / .72, 0, 1)[..., None] * np.array(heat_tint, np.float32)
    a.put(m, np.clip(lit(col, u, gloss, 16) + heat, 0, 255))
    for k in np.arange(.12, .96, ring_step):
        a.put(m * (np.abs(a.y - lerp(y0, y1, k)) < .75), (6, 8, 12), .46)
    for k in stiff_ys:
        ry_s = lerp(y0, y1, k)
        bm = m * (np.abs(a.y - ry_s) < 2.2)
        a.put(bm, lit(STEEL, u, .85, 16))
        a.put(m * (np.abs(a.y - (ry_s + 2.4)) < 1.0), (0, 0, 0), .42)
    ry = max(4.0, w * .068)
    ex = a.ell(cx, y1 - 1, w / 2.0, ry)
    a.put(ex, lit(STEEL, (a.x - cx) / max(w / 2.0, 1.0), .82))
    a.put(a.ell(cx, y1 - .5, max(2.0, w / 2.0 - 3.2), max(1.5, ry - 2.0)), glow or (12, 12, 15))


def sfs_nose(kind):
    h = 140 if kind == "nose_blunt" else (200 if kind == "nose_rounded" else 228)
    a = Art(360, h)
    cx = 180.0
    t = np.clip(a.y / float(h), 0, 1)
    if kind == "nose_rounded":
        hw = 150.0 * np.sqrt(np.maximum(0, 1.0 - (1.0 - t) ** 2.0)) ** .92
        base = (198, 58, 48)
    elif kind == "nose_pointed":
        # Sleek supersonic Mach cone with machined pitot probe tip
        t_body = np.clip((a.y - 22.0) / (h - 22.0), 0, 1)
        hw = np.where(a.y < 22.0, 3.2 + 5.0 * (a.y / 22.0), 8.2 + 141.8 * (t_body ** .86))
        base = (48, 136, 186)
    elif kind == "nose_blunt":
        hw = 150.0 * np.sqrt(np.maximum(0, 1.0 - (1.0 - t) ** 2.6)) ** .76
        base = (66, 75, 88)
    elif kind == "nose_ogive":
        hw = 150.0 * np.sqrt(np.maximum(0, 1.0 - (1.0 - t) ** 2.0)) ** 1.06
        base = (206, 138, 38)
    hw = np.maximum(hw, .4)
    u = np.clip((a.x - cx) / hw, -1, 1)
    ang = np.arcsin(u)
    m = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1)

    if kind == "nose_blunt":
        # Ceramic TPS thermal tile mosaic across blunt heat-shield cap
        pal = np.array([(58, 66, 78), (70, 79, 92), (62, 70, 82), (76, 85, 98), (52, 60, 72)], np.float32)
        iy = np.clip(a.y // 20.0, 0, 6).astype(int)
        ix = np.floor((ang + math.pi / 2 + (iy % 2) * .16) / (math.pi / 7)).astype(int)
        col = pal[(ix * 5 + iy * 3) % 5]
        a.put(m, lit(col, u, .38, 22))
        # Scorched ablative copper-bronze stagnation apex
        apex_k = np.clip(1.0 - a.y / 36.0, 0, 1)
        a.put(m * (a.y < 36.0), lit((134, 72, 42), u, .52, 20), alpha=apex_k * .85)
        for y_tile in range(20, 118, 20):
            seam(a, m, y_tile, u, 1.1, .50)
        for i in range(1, 7):
            xk = cx + hw * math.sin(-math.pi / 2 + i * math.pi / 7)
            a.put(m * (a.y < 118) * (np.abs(a.x - xk) < .65), (8, 10, 14), .42)
        ring(a, cx, 150, 118, 140, (118, 126, 136), .82)
        rivets(a, m, 129, cx, 144, 18, 2.0)
        return a.done()

    a.put(m, lit(base, u, .55, 24))
    part = lambda y0, y1, col, g=.65: a.put(m * ((a.y >= y0) & (a.y < y1)), lit(col, u, g))

    if kind == "nose_rounded":
        part(0, 22, STEEL, .92)
        part(114, 124, WHITE, .45)
        part(130, 135, WHITE, .45)
        seam(a, m, 22, u); seam(a, m, 84, u); seam(a, m, 144, u)
        hatch_panel(a, m, 212, 148, 246, 170, cx, 150.0, (176, 52, 44), r=3)
        ring(a, cx, 150, 180, 200, GRAPHITE, .65)
        rivets(a, m, 190, cx, 144, 20, 1.6)
    elif kind == "nose_pointed":
        part(0, 56, STEEL, .95)
        part(136, 141, GRAPHITE, .5)
        part(141, 154, WHITE, .45)
        part(154, 159, GRAPHITE, .5)
        seam(a, m, 56, u); seam(a, m, 108, u); seam(a, m, 174, u)
        a.put(m * (a.y > 56) * (a.y < 208) * (np.abs(u - .06) < 1.0 / np.maximum(hw, 10.0)), (10, 14, 18), .35)
        rivets(a, m, 180, cx, 120, 14, 1.3)
        ring(a, cx, 150, 208, 228, STEEL, .85)
        rivets(a, m, 218, cx, 144, 20, 1.6)
    elif kind == "nose_ogive":
        part(0, 56, WHITE, .55)
        part(148, 162, GRAPHITE, .60)
        part(162, 167, (230, 174, 72), .85)
        seam(a, m, 56, u, 1.6); seam(a, m, 108, u); seam(a, m, 148, u, 1.6)
        # Fairing clam-shell split seam + latch clips
        a.put(m * (a.y > 56) * (a.y < 208) * (np.abs(a.x - cx) < .9), (12, 14, 18), .52)
        for ly in (82, 128, 184):
            a.put(m * a.rect(cx - 5, ly - 2.5, cx + 5, ly + 2.5, 1), lit(STEEL, (a.x - cx) / 150.0, .85))
        ring(a, cx, 150, 208, 228, STEEL, .82)
        rivets(a, m, 218, cx, 144, 20, 1.6)
    return a.done()


def sfs_capsule(kind):
    a = Art(360, 228)
    cx = 180.0
    # Full 300px interface width (x=30..330) so Noses, Parachutes, Heat Shields & Tanks stack 100% flush
    hw = np.full_like(a.y, 150.0)
    u = np.clip((a.x - cx) / hw, -1, 1)
    m = a.rect(30, 0, 330, 228)

    if kind == "capsule_basic":
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = WHITE
        col[a.y >= 174] = GRAPHITE
        col[(a.y >= 167) & (a.y < 174)] = ORANGE
        col[a.y < 30] = (196, 202, 210)
        a.put(m, lit(col, u, .48, 24))
        seam(a, m, 30, u); seam(a, m, 166, u, 1.6)
        rivets(a, m, 37, cx, 144, 22, 1.4)
        # Side RCS attitude thruster pods
        for side in (-1, 1):
            px0 = cx + side * 124 - 11
            px1 = cx + side * 124 + 11
            pm = m * a.rect(px0, 38, px1, 74, 4)
            a.put(pm, lit(GRAPHITE, u, .55))
            for ny in (48, 64):
                a.put(pm * a.ell(cx + side * 124, ny, 4.2, 4.8), (14, 16, 20), .9)
                a.put(pm * a.ell(cx + side * 124, ny, 2.5, 3.0), (38, 44, 52), .6)
        # Dual angled cockpit viewports
        for side in (-1, 1):
            vx = cx + side * 66
            vy = 94.0
            rx, ry = 28.0, 18.0
            a.put(m * a.rect(vx - rx - 5, vy - ry - 5, vx + rx + 5, vy + ry + 5, 9), (10, 12, 16), .40)
            bm = m * a.rect(vx - rx - 4, vy - ry - 4, vx + rx + 4, vy + ry + 4, 8)
            a.put(bm, lit(STEEL, u, .82, 18))
            gm = m * a.rect(vx - rx, vy - ry, vx + rx, vy + ry, 5)
            grad = np.clip((a.y - (vy - ry)) / (2 * ry), 0, 1)[..., None]
            glass = lerp(np.array([46, 86, 122], np.float32), np.array([12, 22, 36], np.float32), grad)
            a.put(gm, glass)
            # Warm flight-deck glow along bottom of viewport + crisp reflection streak
            warm_g = np.clip((a.y - (vy + 4)) / 14.0, 0, 1)[..., None] * np.array([120, 74, 28], np.float32)
            a.put(gm, np.clip(glass + warm_g, 0, 255))
            streak = gm * (np.abs((a.x - vx) * .7 + (a.y - vy) * .7 + 8) < 4.5)
            a.put(streak, (235, 246, 255), .42)
        # Central crew EVA hatch panel
        hatch_panel(a, m, 152, 122, 208, 162, cx, 150.0, (206, 212, 220), r=5)
        a.put(m * a.rect(192, 138, 202, 146, 2), lit(GRAPHITE, u, .6))
        decal_on(a, m, "CMD", 180, 56, 20, GRAPHITE, alpha=.78)
        ring(a, cx, 150, 0, 14, STEEL, .85)
        ring(a, cx, 150, 212, 228, STEEL, .85)
        rivets(a, m, 220, cx, 144, 20, 1.5)

    elif kind == "capsule_science":
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = (52, 60, 72)
        col[a.y < 42] = (170, 178, 190)
        col[(a.y >= 42) & (a.y < 170)] = (36, 152, 178)
        col[a.y >= 170] = (158, 168, 180)
        a.put(m, lit(col, u, .66, 20))
        # Gold MLI thermal-foil instrument pockets on left & right flanks
        for fx0, fx1 in ((46, 108), (252, 314)):
            fm = m * a.rect(fx0, 58, fx1, 152, 5)
            a.put(m * a.rect(fx0 - 2, 56, fx1 + 2, 154, 6), (10, 12, 16), .55)
            crinkle = 14.0 * np.sin(a.x * .65 + a.y * .42) * np.cos(a.x * .35 - a.y * .55)
            foil = np.clip(np.array(GOLD, np.float32) + crinkle[..., None], 0, 255)
            a.put(fm, lit(foil, u, .95, 12))
            for sy in (86, 122):
                a.put(fm * (np.abs(a.y - sy) < 1.0), (40, 28, 10), .5)
        seam(a, m, 42, u, 1.6); seam(a, m, 170, u, 1.6)
        rivets(a, m, 49, cx, 144, 20, 1.4)
        # Central optical atmospheric spectrometer dome
        d = np.hypot(a.x - cx, a.y - 105.0)
        r_lens = 36.0
        a.put(d < r_lens + 11, (0, 0, 0), .42)
        a.put(d < r_lens + 9, lit(STEEL, u, .88, 18))
        a.put(d < r_lens + 3, lit(GRAPHITE, u, .65, 22))
        grad = np.clip(.5 - ((a.x - cx) * .55 - (a.y - 105.0) * .83) / (2.0 * r_lens), 0, 1)[..., None]
        lens = lerp(np.array([10, 48, 66], np.float32), np.array([62, 212, 232], np.float32), 1 - grad)
        a.put(d < r_lens, lens)
        # Concentric internal aperture ring + lens highlight
        a.put((d < r_lens * .62) & (d > r_lens * .50), (14, 34, 48), .55)
        a.put(d < r_lens * .26, (6, 18, 28), .75)
        glare = (d < r_lens - 4) & (np.hypot(a.x - cx + 9, a.y - 105.0 - 9) > r_lens - 2)
        a.put(glare, (235, 252, 255), .68)
        for i in range(12):
            th = i * math.pi / 6
            a.put(a.ell(cx + (r_lens + 6.0) * math.cos(th), 105.0 + (r_lens + 6.0) * math.sin(th), 1.5), (16, 20, 26), .75)
        decal_on(a, m, "SCI-PROBE", 180, 192, 20, GRAPHITE, alpha=.82)
        ring(a, cx, 150, 0, 14, GRAPHITE, .75)
        ring(a, cx, 150, 212, 228, GRAPHITE, .75)
        rivets(a, m, 220, cx, 144, 20, 1.5)

    elif kind == "capsule_cargo":
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = (52, 58, 68)
        col[(a.y >= 24) & (a.y < 184)] = (212, 108, 40)
        # Industrial hazard diagonal caution band at lower bumper (y=184..206)
        stripe = ((np.floor((a.x + a.y) / 14.0) % 2) == 0) & (a.y >= 186) & (a.y < 204)
        col[(a.y >= 184) & (a.y < 208)] = GRAPHITE
        col[stripe] = (216, 158, 44)
        a.put(m, lit(col, u, .46, 24))
        seam(a, m, 24, u, 1.8); seam(a, m, 184, u, 1.8)
        # Recessed twin armored cargo bay doors
        dm = m * a.rect(92, 48, 268, 166, 6)
        a.put(m * a.rect(89, 45, 271, 169, 7), (8, 10, 14), .60)
        door_col = np.zeros(a.x.shape + (3,), np.float32)
        door_col[:] = (178, 92, 36)
        # Horizontal structural corrugation ribs on cargo doors
        rib_band = ((a.y - 54) % 22) < 6
        door_col[rib_band] = (148, 76, 30)
        a.put(dm, lit(door_col, u, .42, 24))
        # Center vertical door split + heavy steel locking clamp bar
        a.put(dm * (np.abs(a.x - cx) < 2.2), (10, 12, 16), .75)
        a.put(dm * a.rect(cx - 10, 92, cx + 10, 122, 3), lit(STEEL, u, .85))
        for hy in (68, 146):
            for hx in (96, 264):
                a.put(m * a.rect(hx - 7, hy - 5, hx + 7, hy + 5, 2), lit(STEEL, u, .80))
        # Small armored viewport on top-right cargo header + gold thermal louver on left
        ell_porthole(a, 294, 108, 11, 16, warm=True, bezel=3.5)
        for ly in range(74, 144, 12):
            a.put(m * a.rect(52, ly, 78, ly + 5, 1), lit(GOLD, u, .85))
        decal_on(a, m, "CARGO", 180, 34, 18, WHITE, alpha=.88)
        ring(a, cx, 150, 0, 14, STEEL, .82)
        ring(a, cx, 150, 210, 228, STEEL, .82)
        rivets(a, m, 219, cx, 144, 20, 1.6)
    return a.done()


def sfs_tank(kind):
    if kind == "tank_slim":
        a = Art(180, 304)
        cx, hw = 90.0, 75.0
        u = np.clip((a.x - cx) / hw, -1, 1)
        m = a.rect(15, 0, 165, 304)
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = (184, 210, 226)
        col[(a.y < 32) | (a.y > 270)] = (36, 56, 82)
        col[(a.y >= 36) & (a.y < 43)] = (54, 146, 192)
        col[(a.y >= 260) & (a.y < 266)] = (54, 146, 192)
        a.put(m, lit(col, u, .58, 22))
        for y in (94, 160, 226):
            seam(a, m, y, u, 1.3); rivets(a, m, y + 6, cx, 72, 14, 1.2)
        # Slim cryogenic conduit on shadow side
        a.put(a.rect(32, 34, 41, 268, 2), lit((136, 162, 180), u - .1, .35))
        a.put(a.rect(41, 34, 43, 268), (0, 0, 0), .35)
        decal_on(a, m, "10T", 124, 128, 26, (30, 52, 78), hull_cx=cx, hull_hw=hw, alpha=.85, vertical=True)
        a.put(m * np.clip(1 - a.y / 12, 0, 1), (0, 0, 0), .42)
        ring(a, cx, hw, 0, 12, STEEL, .85)
        ring(a, cx, hw, 290, 304, STEEL, .85)
        return a.done()

    h = {"tank_small": 152, "tank_medium": 228, "tank_large": 380, "tank_windowed": 228}[kind]
    a = Art(360, h)
    cx, hw = 180.0, 150.0
    u = np.clip((a.x - cx) / hw, -1, 1)
    ang = np.arcsin(u)
    m = a.rect(30, 0, 330, h)
    col = np.zeros(a.x.shape + (3,), np.float32)

    if kind == "tank_small":
        col[:] = (226, 230, 236)
        col[(a.y >= 12) & (a.y < 26)] = GRAPHITE
        col[(a.y >= 28) & (a.y < 34)] = ORANGE
        col[(a.y >= 124) & (a.y < 138)] = GRAPHITE
        a.put(m, lit(col, u, .45, 26))
        seam(a, m, 76, u, 1.4)
        rivets(a, m, 69, cx, 146, 24, 1.3)
        rivets(a, m, 83, cx, 146, 24, 1.3)
        a.put(a.rect(58, 28, 70, 124, 3), lit((178, 184, 192), u - .1, .28))
        a.put(a.rect(70, 28, 72, 124), (0, 0, 0), .35)
        hatch_panel(a, m, 150, 48, 210, 102, cx, hw, (206, 212, 220), r=4)
        decal_on(a, m, "6T", 258, 54, 28, GRAPHITE, alpha=.82)
        ring(a, cx, hw, 0, 12, STEEL, .82)
        ring(a, cx, hw, 138, 152, STEEL, .82)

    elif kind == "tank_medium":
        col[:] = (218, 223, 230)
        # Saturn-style graphite roll-pattern checker band near top
        col[(a.y >= 14) & (a.y < 46) & (np.floor((ang + 9) / .5236) % 2 == 0)] = GRAPHITE
        col[(a.y >= 50) & (a.y < 57)] = ORANGE
        col[(a.y >= 196) & (a.y < 214)] = GRAPHITE
        a.put(m, lit(col, u, .46, 25))
        # Subtle vertical stringer fluting in central barrel
        flute = np.cos((ang + math.pi / 2) * 18.0) * .045
        mid_m = m * ((a.y >= 92) & (a.y < 168))
        a.put(mid_m, np.clip(a.rgb * (1.0 + flute[..., None]), 0, 255))
        for y in (92, 168):
            seam(a, m, y, u, 1.5); rivets(a, m, y + 7, cx, 146, 26, 1.3)
        a.put(a.rect(58, 48, 72, 208, 3), lit((172, 178, 186), u - .1, .30))
        a.put(a.rect(72, 48, 74, 208), (0, 0, 0), .35)
        for cy_c in (74, 128, 182):
            a.put(a.rect(54, cy_c - 3, 76, cy_c + 3, 1), lit(STEEL, u, .8))
        # Recessed inspection port
        d_p = np.hypot(a.x - cx, a.y - 130.0)
        a.put(d_p < 19, lit(STEEL, u, .8))
        a.put(d_p < 14, lit((174, 180, 188), u, .5))
        decal_on(a, m, "14T", 262, 130, 32, GRAPHITE, alpha=.84, vertical=True)
        ring(a, cx, hw, 0, 12, STEEL, .84)
        ring(a, cx, hw, 214, 228, STEEL, .84)

    elif kind == "tank_large":
        rng = np.random.default_rng(17)
        grain = np.repeat(rng.normal(0, 3.2, (h * S // 2, 1)), 2, 0).astype(np.float32)
        col[:] = (194, 202, 212)
        col[(a.y >= 14) & (a.y < 46)] = GRAPHITE
        col[(a.y >= 48) & (a.y < 59)] = ORANGE
        col[(a.y >= 330) & (a.y < 366)] = GRAPHITE
        col[(a.y >= 298) & (a.y < 330) & (np.floor((ang + 9) / .5236) % 2 == 0)] = GRAPHITE
        col = np.clip(col + grain[..., None], 0, 255)
        a.put(m, lit(col, u, .66, 18))
        # Stacked heavy-lift barrel weld rings + rivets
        for y in (84, 166, 248, 328):
            ring(a, cx, hw, y - 4, y + 4, (162, 170, 180), .78)
            rivets(a, m, y + 10, cx, 146, 26, 1.3)
        # Twin heavy external cryogenic downcomer pipes on shadow side
        for px0, px1 in ((50, 62), (66, 75)):
            a.put(a.rect(px0, 48, px1, 354, 3), lit((150, 158, 168), u - .12, .45))
            a.put(a.rect(px1, 48, px1 + 2, 354), (0, 0, 0), .38)
        for cy_c in (110, 206, 290):
            a.put(a.rect(47, cy_c - 4, 79, cy_c + 4, 1), lit(STEEL, u, .82))
        hatch_panel(a, m, 146, 184, 214, 232, cx, hw, (170, 178, 188), r=4)
        decal_on(a, m, "30T", 262, 208, 38, GRAPHITE, alpha=.86, vertical=True)
        ring(a, cx, hw, 0, 14, STEEL, .86)
        ring(a, cx, hw, 366, 380, STEEL, .86)

    elif kind == "tank_windowed":
        col[:] = (224, 229, 235)
        col[(a.y >= 42) & (a.y < 138)] = (50, 82, 114)
        col[(a.y >= 138) & (a.y < 143)] = ORANGE
        col[(a.y >= 202) & (a.y < 214)] = GRAPHITE
        a.put(m, lit(col, u, .48, 25))
        seam(a, m, 42, u, 1.6); seam(a, m, 143, u, 1.6)
        rivets(a, m, 34, cx, 146, 24, 1.3)
        rivets(a, m, 151, cx, 146, 24, 1.3)
        # Panoramic crew observation windows (center + 2 perspective side portholes)
        porthole(a, cx, 90.0, 27.0, warm=True)
        ell_porthole(a, 94.0, 90.0, 15.0, 23.0, warm=True, bezel=5.0)
        ell_porthole(a, 266.0, 90.0, 15.0, 23.0, warm=True, bezel=5.0)
        hatch_panel(a, m, 150, 160, 210, 196, cx, hw, (206, 212, 218), r=4)
        decal_on(a, m, "HAB", 264, 178, 22, GRAPHITE, alpha=.80)
        ring(a, cx, hw, 0, 12, STEEL, .84)
        ring(a, cx, hw, 214, 228, STEEL, .84)

    a.put(m * np.clip(1 - a.y / 14, 0, 1), (0, 0, 0), .42)
    return a.done()


def sfs_engine(kind):
    h = 120 if kind == "engine_basic" else 152
    a = Art(360, h)
    cx = 180.0

    def thrust_plate(x0, x1, y1=22, c=GRAPHITE):
        m_p = a.rect(x0, 0, x1, y1, 3)
        a.put(m_p, lit(c, (a.x - cx) / max((x1 - x0) / 2.0, 1.0), .58))
        a.put(a.rect(x0, y1 - 4, x1, y1), (0, 0, 0), .42)
        rivets(a, m_p, y1 * .45, cx, (x1 - x0) * .46, max(8, int((x1 - x0) / 18)), 1.4)

    if kind == "engine_basic":
        # Gimbal actuator struts behind/beside nozzle throat
        tube(a, (108, 16), (138, 48), 4.0, STEEL, .85)
        tube(a, (252, 16), (222, 48), 4.0, STEEL, .85)
        bell_nozzle(a, cx, 158, 16, 112, (116, 122, 134), throat_ratio=.42, exp_p=1.85,
                    heat_tint=(24, 6, -12), ring_step=.14, stiff_ys=(.42,))
        thrust_plate(86, 274, 20, GRAPHITE)

    elif kind == "engine_mid":
        # Turbopump gas-generator exhaust pipe descending on left side
        tube(a, (94, 22), (82, 122), 7.5, (82, 86, 94), .75, end_caps=False)
        a.put(a.ell(82, 122, 7.5, 2.8), (14, 14, 18))
        tube(a, (262, 22), (242, 66), 5.2, STEEL, .82)
        bell_nozzle(a, cx, 214, 22, 144, (92, 98, 110), throat_ratio=.38, exp_p=2.0,
                    heat_tint=(38, 8, -16), ring_step=.10, stiff_ys=(.34, .68))
        thrust_plate(44, 316, 26, (52, 58, 68))

    elif kind == "engine_cluster":
        # Armored triple-bell core cluster: outer bells first, center bell foreground
        bell_nozzle(a, 82, 108, 24, 142, (108, 98, 92), throat_ratio=.42, exp_p=1.85,
                    heat_tint=(36, 10, -14), ring_step=.13, stiff_ys=(.48,))
        bell_nozzle(a, 278, 108, 24, 142, (108, 98, 92), throat_ratio=.42, exp_p=1.85,
                    heat_tint=(36, 10, -14), ring_step=.13, stiff_ys=(.48,))
        bell_nozzle(a, cx, 122, 20, 148, (124, 110, 100), throat_ratio=.42, exp_p=1.9,
                    heat_tint=(42, 12, -16), ring_step=.12, stiff_ys=(.46,))
        thrust_plate(32, 328, 28, (48, 54, 62))
        # Flight-orange thermal heat-baffle trim along thrust skirt
        a.put(a.rect(34, 4, 326, 10, 1), lit(ORANGE, (a.x - cx) / 148.0, .55))

    elif kind == "engine_wide":
        # Deep-space high-expansion vacuum bell with cryo-blue anodized manifold
        tube(a, (74, 18), (112, 56), 4.8, STEEL, .86)
        tube(a, (286, 18), (248, 56), 4.8, STEEL, .86)
        bell_nozzle(a, cx, 276, 22, 145, (68, 78, 96), throat_ratio=.32, exp_p=2.3,
                    heat_tint=(12, 16, 26), ring_step=.09, glow=(18, 42, 68), gloss=.92,
                    stiff_ys=(.32, .62, .84))
        # Gold radiation-stiffening bands on vacuum nozzle
        t = np.clip((a.y - 22.0) / 123.0, 0, 1)
        hw = 276.0 * (.32 + .68 * (1 - (1 - t) ** 2.3)) / 2.0
        bm = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1) * ((a.y >= 22) & (a.y <= 145))
        u = (a.x - cx) / np.maximum(hw, .5)
        for k in (.32, .62, .84):
            a.put(bm * (np.abs(a.y - lerp(22, 145, k)) < 1.8), lit(GOLD, u, .92, 16))
        thrust_plate(50, 310, 24, (42, 114, 164))
        a.put(a.rect(80, 0, 280, 8, 2), lit(STEEL, (a.x - cx) / 100.0, .85))
    return a.done()


def sfs_special(kind):
    if kind == "parachute":
        a = Art(360, 76)
        cx, hw = 180.0, 150.0
        u = np.clip((a.x - cx) / hw, -1, 1)
        m = a.rect(30, 0, 330, 76)
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = WHITE
        col[(a.y >= 12) & (a.y < 64)] = (196, 48, 40)
        col[(a.y >= 12) & (a.y < 64) & (np.abs(a.x - cx) > 102)] = GRAPHITE
        a.put(m, lit(col, u, .48, 24))
        # White canopy dome emblem + deployment seam lines
        seam(a, m, 38, u, 1.3, .55)
        canopy = m * ((np.hypot((a.x - cx) / 28.0, (a.y - 40.0) / 18.0) <= 1.0) & (a.y <= 40.0))
        a.put(canopy, lit(WHITE, u, .45), .92)
        for sx in (-20, -8, 8, 20):
            tube(a, (cx + sx, 40), (cx, 57), 1.3, WHITE, .4, end_caps=False)
        for bx in (72, 108, 252, 288):
            bolt_head(a, bx, 38, 3.0, STEEL)
        ring(a, cx, hw, 0, 11, STEEL, .85)
        ring(a, cx, hw, 65, 76, STEEL, .85)
        rivets(a, m, 5.5, cx, 144, 20, 1.3)
        rivets(a, m, 70.5, cx, 144, 20, 1.3)
        return a.done()

    if kind == "separator":
        # Solid opaque flight-orange & gunmetal interstage decoupler (Workshop applies 45% alpha live!)
        a = Art(360, 152)
        cx, hw = 180.0, 150.0
        u = np.clip((a.x - cx) / hw, -1, 1)
        ang = np.arcsin(u)
        m = a.rect(30, 0, 330, 152)
        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = (58, 64, 74)
        col[(a.y >= 24) & (a.y < 58)] = (218, 106, 34)
        a.put(m, lit(col, u, .58, 22))
        # Vertical structural stiffening ribs on lower gunmetal barrel
        rib = np.cos((ang + math.pi / 2) * 20.0) * .09
        low_m = m * ((a.y >= 58) & (a.y < 138))
        a.put(low_m, np.clip(a.rgb * (1.0 + rib[..., None]), 0, 255))
        # Pyrotechnic dashed separation groove along y=41
        dash = (np.floor((ang + math.pi / 2) * 14.0) % 2) == 0
        a.put(m * ((np.abs(a.y - 41.0) < 1.8) & dash), (12, 14, 18), .85)
        seam(a, m, 24, u, 1.6); seam(a, m, 58, u, 1.6)
        # Centered embossed separation badge with upward arrow chevron
        hatch_panel(a, m, 146, 70, 214, 126, cx, hw, (206, 212, 220), r=4, gloss=.65)
        arrow = a.poly([(180, 80), (200, 106), (190, 106), (190, 118), (170, 118), (170, 106), (160, 106)])
        a.put(m * arrow, lit((218, 106, 34), u, .55))
        ring(a, cx, hw, 0, 14, STEEL, .86)
        ring(a, cx, hw, 138, 152, STEEL, .86)
        rivets(a, m, 7, cx, 144, 20, 1.4)
        rivets(a, m, 145, cx, 144, 20, 1.4)
        return a.done()

    if kind == "booster_side":
        a = Art(180, 380)
        cx, hw_b = 90.0, 75.0
        # Aerodynamic ogive SRB nose cone (y=0..66) + cylindrical segmented casing (y=66..328)
        t_n = np.clip(a.y / 66.0, 0, 1)
        hw_n = np.maximum(hw_b * np.sqrt(np.maximum(0, 1.0 - (1.0 - t_n) ** 2.0)) ** 1.05, .4)
        hw = np.where(a.y < 66.0, hw_n, hw_b)
        u = np.clip((a.x - cx) / hw, -1, 1)
        m_body = np.clip((hw - np.abs(a.x - cx)) * S + .5, 0, 1) * (a.y <= 334.0)

        # Solid motor nozzle at bottom (drawn beneath aft skirt)
        bell_nozzle(a, cx, 116, 326, 376, (86, 90, 98), throat_ratio=.44, exp_p=1.8,
                    heat_tint=(30, 8, -14), ring_step=.16)

        col = np.zeros(a.x.shape + (3,), np.float32)
        col[:] = (232, 226, 212)   # iconic warm SRB ivory-cream
        col[a.y < 14] = STEEL
        col[(a.y >= 74) & (a.y < 90)] = ORANGE
        col[(a.y >= 90) & (a.y < 96)] = GRAPHITE
        col[(a.y >= 282) & (a.y < 296)] = ORANGE
        col[(a.y >= 312) & (a.y <= 334)] = GRAPHITE
        a.put(m_body, lit(col, u, .45, 25))
        seam(a, m_body, 66, u, 1.6)
        # Three bolted SRB field-joint rings
        for y in (134, 200, 266):
            ring(a, cx, hw_b, y - 4, y + 4, (176, 178, 182), .75)
            rivets(a, m_body, y + 8, cx, 72, 14, 1.2)
        # Vertical ignition conduit on shadow side
        a.put(m_body * a.rect(28, 72, 37, 312, 2), lit((182, 178, 168), u - .12, .28))
        a.put(m_body * a.rect(37, 72, 39, 312), (0, 0, 0), .35)
        # Nose separation motor louver band & panel seam
        seam(a, m_body, 38, u, 1.2)
        for sx in (-36, -24, 24, 36):
            a.put(m_body * a.rect(cx + sx - 3.5, 53, cx + sx + 3.5, 59, 1), (22, 26, 32), .78)
        decal_on(a, m_body, "SRB", 122, 168, 26, GRAPHITE, hull_cx=cx, hull_hw=hw_b, alpha=.84, vertical=True)
        ring(a, cx, hw_b, 326, 336, STEEL, .82)
        return a.done()

    if kind == "heat_shield":
        a = Art(360, 76)
        cx = 180.0
        # Upper titanium mating ring (y=0..22, hw=150) + curved heavy ablative belly (y=20..75)
        t_b = np.clip((a.y - 22.0) / 53.0, 0, 1)
        hw_belly = 152.0 * np.sqrt(np.maximum(0, 1.0 - (t_b ** 2.8) * .30))
        hw = np.where(a.y < 22.0, 150.0, hw_belly)
        u = np.clip((a.x - cx) / np.maximum(hw, 1.0), -1, 1)
        ang = np.arcsin(u)
        m_top = a.rect(30, 0, 330, 22)
        # Curved lower bowl silhouette
        y_bot = 74.0 - 11.0 * (u ** 4.0)
        m_belly = np.clip((hw_belly - np.abs(a.x - cx)) * S + .5, 0, 1) * np.clip((y_bot - a.y) * S + .5, 0, 1) * (a.y >= 18.0)

        # Ablative phenolic-amber / burnt-sienna thermal shield with scorched lower lip
        char_k = np.clip((a.y - 26.0) / 48.0, 0, 1)[..., None]
        abl_col = lerp(np.array([138, 66, 38], np.float32), np.array([62, 30, 20], np.float32), char_k)
        # Subtle TPS ablative brick shading variation
        ix = np.floor((ang + math.pi / 2) / (math.pi / 10)).astype(int)
        iy = np.clip((a.y - 20.0) // 18.0, 0, 3).astype(int)
        tile_var = (((ix * 3 + iy * 5) % 3) - 1) * 7.0
        abl_col = np.clip(abl_col + tile_var[..., None], 0, 255)
        a.put(m_belly, lit(abl_col, u, .32, 24))
        # Tile seam lines across ablative shield
        for yt in (38, 56):
            seam(a, m_belly, yt, u, 1.1, .52)
        for i in range(1, 10):
            xk = cx + hw_belly * math.sin(-math.pi / 2 + i * math.pi / 10)
            a.put(m_belly * (np.abs(a.x - xk) < .65), (14, 8, 6), .45)
        # Upper titanium mating collar + rivets
        ring(a, cx, 150, 0, 20, (124, 132, 144), .85)
        rivets(a, m_top, 10, cx, 144, 22, 1.5)
        a.put(m_belly * (a.y < 24.0), (8, 8, 10), .58)
        return a.done()

    raise ValueError(kind)


def sfs_wing(kind):
    """Side-mounted LEFT fin (root flush on right edge x=150; Workshop flips horizontally for right side)."""
    if kind == "wing_triangle":
        w, h = 150, 152
        pts = [(146, 10), (10, 144), (146, 134)]
        col = (192, 46, 38)
        elevon_pts = [(136, 118), (34, 138), (136, 134)]
        root_y0, root_y1 = 8, 138
    else:
        w, h = 150, 228
        pts = [(146, 8), (14, 162), (10, 218), (146, 202)]
        col = (212, 92, 30)
        elevon_pts = [(134, 174), (24, 202), (24, 216), (134, 202)]
        root_y0, root_y1 = 6, 206

    a = Art(w, h)
    m = a.poly(pts)
    # Clean aerospace panel shading that reads nicely both unflipped (left) and flip_h (right)
    light = .76 + .28 * (a.x / float(w)) - .20 * (a.y - h * .45) / float(h)
    a.put(m, np.clip(np.asarray(col, np.float32) * np.clip(light, .22, 1.18)[..., None], 0, 255))

    # Recessed inner aerodynamic skin panel
    ctr = np.mean(pts, 0)
    inner = [tuple(ctr + (np.array(p) - ctr) * .72) for p in pts]
    a.put(m * a.poly(inner), (0, 0, 0), .14)

    # Dark thermal wingtip cap on wing_delta
    if kind == "wing_delta":
        a.put(m * (a.x < 34), np.clip(np.array(GRAPHITE, np.float32) * np.clip(light, .35, 1.15)[..., None], 0, 255))
        a.put(m * (np.abs(a.x - 34) < 1.1), (10, 12, 16), .55)

    # Dark graphite trailing elevon control surface + hinge line
    a.put(m * a.poly(elevon_pts), np.clip(np.array((56, 60, 68), np.float32) * np.clip(light, .35, 1.15)[..., None], 0, 255))

    def edge(p, c, wd, al):
        a.put(m * a.mask(lambda d: d.line([(x * S, y * S) for x, y in p], fill=255, width=int(wd * S), joint="curve")), c, al)

    edge(pts[:2], (214, 222, 232), 6.5, .92)      # bare titanium leading edge
    edge(pts[-2:], (14, 16, 20), 6.0, .72)         # dark trailing lip
    edge(elevon_pts[:2], (8, 10, 14), 1.8, .72)    # elevon hinge groove

    # Vertical machined steel root mounting flange flush against rocket hull at x=136..150
    rm = a.rect(136, root_y0, 150, root_y1, 2)
    a.put(rm, lit(STEEL, (a.x - 143.0) / 7.5, .82, 18))
    a.put(a.rect(134, root_y0, 136, root_y1), (0, 0, 0), .45)
    for ry in np.linspace(root_y0 + 12, root_y1 - 12, 6 if kind == "wing_triangle" else 9):
        a.put(rm * a.ell(143.0, ry, 1.7), (16, 18, 22), .72)
    return a.done()


def sfs_gear(kind):
    """Side-mounted LEFT landing leg (root mounting housing on right edge x=122..150; flips for right side)."""
    a = Art(150, 152)
    if kind == "gear_tripod":
        # Secondary diagonal A-frame truss struts
        tube(a, (128, 60), (92, 62), 3.2, (118, 126, 136), .75)
        tube(a, (128, 106), (72, 86), 4.4, (132, 140, 152), .80)
        # Main telescoping leg: upper pneumatic cylinder + gleaming chrome lower piston
        tube(a, (74, 84), (28, 138), 5.0, (214, 222, 232), .95)
        tube(a, (128, 24), (72, 86), 8.0, (92, 100, 112), .76)
        # Machined seal collar at telescoping joint
        tube(a, (76, 81), (68, 90), 9.6, STEEL, .88, end_caps=False)
        # Articulated swivel lunar footpad
        pad_m = a.poly([(10, 140), (46, 140), (50, 149), (6, 149)])
        a.put(pad_m, lit(STEEL, (a.x - 28.0) / 22.0, .82, 18))
        a.put(a.rect(8, 146, 48, 151, 1), lit(GRAPHITE, (a.x - 28.0) / 20.0, .4))
        bolt_head(a, 28, 138, 4.2, (166, 174, 186))
        bolt_head(a, 72, 86, 4.0, (180, 188, 198))
        # Aerodynamic hull-mount fairing housing flush to right edge x=124..150
        hm = a.poly([(126, 10), (150, 6), (150, 118), (124, 114), (122, 22)])
        a.put(hm, lit((148, 156, 168), (a.x - 136.0) / 14.0, .74, 20))
        a.put(hm * (a.y < 24), lit(GRAPHITE, (a.x - 136.0) / 14.0, .55))
        a.put(a.rect(144, 6, 150, 118), lit(GRAPHITE, (a.x - 147.0) / 4.0, .6))
        for by in (28, 54, 80, 104):
            bolt_head(a, 134, by, 2.5, (192, 198, 208))
    else:
        # Heavy Wide Leg: dual-stage reinforced hydraulic shock absorber + amber armor housing
        tube(a, (124, 68), (80, 100), 4.2, (112, 118, 128), .76)
        tube(a, (126, 112), (62, 88), 5.8, (88, 94, 106), .78)
        # Thick chrome inner hydraulic rod + chunky gold-collared hydraulic cylinder
        tube(a, (64, 86), (24, 136), 6.6, (218, 226, 236), .96)
        tube(a, (124, 22), (62, 88), 10.4, (64, 70, 80), .74)
        tube(a, (98, 50), (88, 60), 11.4, (212, 162, 38), .86, end_caps=False)
        tube(a, (68, 81), (58, 92), 11.6, (212, 162, 38), .88, end_caps=False)
        # Extra-wide heavy rock/ice skid footpad
        pad_m = a.poly([(6, 136), (48, 136), (52, 146), (2, 146)])
        a.put(pad_m, lit((212, 162, 38), (a.x - 27.0) / 25.0, .74, 20))
        a.put(a.rect(3, 144, 51, 151, 2), lit(GRAPHITE, (a.x - 27.0) / 24.0, .45))
        bolt_head(a, 25, 136, 5.2, STEEL)
        bolt_head(a, 62, 88, 4.8, (212, 162, 38))
        # Reinforced armored outrigger housing on right edge x=118..150
        hm = a.poly([(120, 8), (150, 4), (150, 126), (120, 122), (116, 20)])
        hcol = np.zeros(a.x.shape + (3,), np.float32)
        hcol[:] = (58, 64, 74)
        hcol[(a.y >= 18) & (a.y < 92)] = (212, 162, 38)
        stripe = ((np.floor((a.x + a.y) / 9.0) % 2) == 0) & (a.y >= 92) & (a.y < 112)
        hcol[stripe] = (212, 162, 38)
        a.put(hm, lit(hcol, (a.x - 134.0) / 17.0, .66, 20))
        a.put(a.rect(142, 4, 150, 126), lit(STEEL, (a.x - 146.0) / 5.0, .82))
        for by in (24, 50, 76, 114):
            bolt_head(a, 132, by, 2.8, STEEL)
    return a.done()


SFS_PARTS = {
    # 4 Nose Cones
    "nose_rounded":    (sfs_nose,    "nose_rounded",    0, 4, 3, False),
    "nose_pointed":    (sfs_nose,    "nose_pointed",    0, 4, 3, False),
    "nose_blunt":      (sfs_nose,    "nose_blunt",      0, 4, 2, False),
    "nose_ogive":      (sfs_nose,    "nose_ogive",      0, 4, 3, False),
    # 3 Capsules (Category.CAPSULE = 6)
    "capsule_basic":   (sfs_capsule, "capsule_basic",   6, 4, 3, False),
    "capsule_science": (sfs_capsule, "capsule_science", 6, 4, 3, False),
    "capsule_cargo":   (sfs_capsule, "capsule_cargo",   6, 4, 3, False),
    # 5 Fuel Tanks (Category.BODY = 1)
    "tank_small":      (sfs_tank,    "tank_small",      1, 4, 2, False),
    "tank_medium":     (sfs_tank,    "tank_medium",     1, 4, 3, False),
    "tank_large":      (sfs_tank,    "tank_large",      1, 4, 5, False),
    "tank_slim":       (sfs_tank,    "tank_slim",       1, 2, 4, False),
    "tank_windowed":   (sfs_tank,    "tank_windowed",   1, 4, 3, False),
    # 4 Engines (Category.ENGINE = 3)
    "engine_basic":    (sfs_engine,  "engine_basic",    3, 4, 2, False),
    "engine_mid":      (sfs_engine,  "engine_mid",      3, 4, 2, False),
    "engine_cluster":  (sfs_engine,  "engine_cluster",  3, 4, 2, False),
    "engine_wide":     (sfs_engine,  "engine_wide",     3, 4, 2, False),
    # 4 Special (Category.SPECIAL = 8)
    "parachute":       (sfs_special, "parachute",       8, 4, 1, False),
    "separator":       (sfs_special, "separator",       8, 4, 2, False),
    "booster_side":    (sfs_special, "booster_side",    8, 2, 5, False),
    "heat_shield":     (sfs_special, "heat_shield",     8, 4, 1, False),
    # 2 Wings (Category.FINS = 2, side-mounted)
    "wing_triangle":   (sfs_wing,    "wing_triangle",   2, 2, 2, True),
    "wing_delta":      (sfs_wing,    "wing_delta",      2, 2, 3, True),
    # 2 Landing Gear (Category.LANDING_GEAR = 7, side-mounted)
    "gear_tripod":     (sfs_gear,    "gear_tripod",     7, 2, 2, True),
    "gear_wide":       (sfs_gear,    "gear_wide",       7, 2, 2, True),
}


def _gd_val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        s = f"{v:.4f}".rstrip("0").rstrip(".")
        return s if "." in s else s + ".0"
    return json.dumps(str(v), ensure_ascii=False)


def gen_sfs_parts():
    for pid, (fn, kind, _cat, _gw, _gh, _sm) in SFS_PARTS.items():
        sp = fn(kind)
        save(sp, "Assets", "Parts", pid + "_sprite.png")
        save(fit_icon(sp), "Assets", "Parts", pid + "_icon.png")


def gen_sfs_tres():
    with open(P("Data", "sfs_parts.json"), "r", encoding="utf-8") as f:
        sfs_raw = json.load(f)["parts"]

    for pid, (_fn, _kind, cat, gw, gh, side_mounted) in SFS_PARTS.items():
        meta = sfs_raw[pid]
        dry_t = float(meta.get("dry_mass_t", 1.0))
        fuel_t = float(meta.get("fuel_t", 0.0))
        thrust_kn = float(meta.get("thrust_kn", 0.0))

        # Placeholder normalized stats compatible with current RocketAssembler (until Priority #2 mass/TWR pass)
        norm_fuel = round(fuel_t / 14.0, 3) if fuel_t > 0 else 0.0
        norm_thrust = round(max(0.75, min(1.65, 0.72 + thrust_kn / 1600.0)), 3) if thrust_kn > 0 else 0.0

        stats = {
            "weight": round(dry_t, 3),
            "thrust": norm_thrust,
            "fuel": norm_fuel,
            "grid_w": gw,
            "grid_h": gh,
            "side_mounted": side_mounted,
            "sfs_cost": int(meta.get("cost", 0)),
            "sfs_unlock_level": int(meta.get("unlock_level", 0)),
            "dry_mass_t": dry_t,
            "fuel_t": fuel_t,
            "heat_limit": float(meta.get("heat_limit", 1200.0)),
            "info": str(meta.get("info", "")),
        }
        for opt_k in ("drag_coeff", "torque", "is_command", "capsule_role", "chute_drag",
                      "max_safe_deploy_speed", "is_parachute", "strength", "thrust_kn", "isp_s",
                      "gimbal", "shake", "is_engine", "sep_impulse", "is_separator", "is_booster",
                      "aero_steady", "max_touchdown_speed", "is_landing_gear"):
            if opt_k in meta:
                stats[opt_k] = meta[opt_k]
        if pid == "heat_shield":
            stats["is_heat_shield"] = True

        lines = [
            '[gd_resource type="Resource" script_class="PartData" load_steps=4 format=3]',
            '',
            '[ext_resource type="Script" path="res://Script/Core/part_data.gd" id="1"]',
            f'[ext_resource type="Texture2D" path="res://Assets/Parts/{pid}_icon.png" id="2"]',
            f'[ext_resource type="Texture2D" path="res://Assets/Parts/{pid}_sprite.png" id="3"]',
            '',
            '[resource]',
            'script = ExtResource("1")',
            f'id = &"{pid}"',
            f'display_name = {json.dumps(meta["name"])}',
            f'category = {cat}',
            'icon = ExtResource("2")',
            'sprite = ExtResource("3")',
            'star_cost = 0',
            'unlock_level = 1',
            'stats = {',
        ]
        keys = sorted(stats.keys())
        for i, k in enumerate(keys):
            comma = "," if i < len(keys) - 1 else ""
            lines.append(f'"{k}": {_gd_val(stats[k])}{comma}')
        lines.append('}')
        lines.append('')

        out_path = P("Data", "Parts", pid + ".tres")
        with open(out_path, "w", encoding="utf-8", newline="\n") as out:
            out.write("\n".join(lines))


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


def gen_sfs_tab_icons():
    def icon(name, w, h, fn, col=(255, 255, 255), stroke=1.6):
        p = Pen(w, h, 24, stroke); fn(p); p.out(name, col)
    # Capsules tab: command capsule silhouette with docking ring & cockpit porthole
    def tab_capsule(p):
        p.line((9, 3.5), (15, 3.5))
        p.line((8.5, 5.5), (15.5, 5.5), (19, 18.5), (5, 18.5), close=True)
        p.arc(12, 12, 2.6)
        p.line((4, 21), (20, 21))
    # Landing Gear tab: hull mount + angled telescoping leg + diagonal brace + flat footpad
    def tab_gear(p):
        p.line((17.5, 3.5), (17.5, 17.5))
        p.line((17.5, 6), (7, 19.5))
        p.line((17.5, 14.5), (11.8, 13.4))
        p.line((3.5, 20), (10.5, 20), w=2.0)
    # Special tab: parachute canopy + shroud lines + recovery pod
    def tab_special(p):
        p.arc(12, 10.5, 7.8, 180, 360, ry=6.8)
        p.line((4.2, 10.5), (19.8, 10.5))
        p.line((5, 10.5), (12, 17.5))
        p.line((12, 10.5), (12, 17.5))
        p.line((19, 10.5), (12, 17.5))
        p.line((9.2, 17.5), (14.8, 17.5), (14.8, 21), (9.2, 21), close=True)
    icon("tab_capsule", 72, 72, tab_capsule)
    icon("tab_gear", 72, 72, tab_gear)
    icon("tab_special", 72, 72, tab_special)


if __name__ == "__main__":
    if "--sfs-only" in sys.argv:
        gen_sfs_parts(); gen_sfs_tab_icons(); gen_sfs_tres()
        print("sfs 24-part art + tab icons + .tres done")
    else:
        gen_parts(); gen_sfs_parts(); gen_sfs_tres(); gen_ghost(); gen_icons(); gen_sfs_tab_icons(); gen_menu_bg(); gen_workshop_bg(); gen_bay(); gen_flight_bg()
        print("art done")
