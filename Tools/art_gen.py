"""Generates ALL placeholder art for the sample project (PIL, 4x supersampled).
Replace the PNGs with real art later; filenames are what the project references."""
import math, random, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..")
P = lambda *a: os.path.join(ROOT, *a)
def hexc(h, a=255):
    h = h.lstrip("#"); return (int(h[0:2],16), int(h[2:4],16), int(h[4:6],16), a)
OUT = hexc("1c2a55")   # cartoon outline

class Cv:
    def __init__(s, w, h, S=4):
        s.w, s.h, s.S = w, h, S
        s.im = Image.new("RGBA", (w*S, h*S), (0,0,0,0)); s.d = ImageDraw.Draw(s.im, "RGBA")
    def _p(s, pts): return [(x*s.S, y*s.S) for x, y in pts]
    def poly(s, pts, fill=None, out=None, w=0):
        if fill: s.d.polygon(s._p(pts), fill=fill)
        if out and w: s.d.line(s._p(pts+[pts[0], pts[1]]), fill=out, width=int(w*s.S), joint="curve")
    def ell(s, b, fill=None, out=None, w=0):
        s.d.ellipse([c*s.S for c in b], fill=fill, outline=out, width=int(w*s.S))
    def rr(s, b, r, fill=None, out=None, w=0):
        s.d.rounded_rectangle([c*s.S for c in b], radius=r*s.S, fill=fill, outline=out, width=int(w*s.S))
    def line(s, pts, fill, w):
        s.d.line(s._p(pts), fill=fill, width=int(w*s.S), joint="curve")
    def circle(s, x, y, r, fill=None, out=None, w=0): s.ell((x-r, y-r, x+r, y+r), fill, out, w)
    def done(s): return s.im.resize((s.w, s.h), Image.LANCZOS)

def star_pts(cx, cy, r1, r2, n=5, rot=-90):
    pts = []
    for i in range(n*2):
        r = r1 if i % 2 == 0 else r2
        a = math.radians(rot + i*180/n); pts.append((cx + r*math.cos(a), cy + r*math.sin(a)))
    return pts

def dashed(c, pts, color, w, dash=14, gap=10):
    for (x0,y0),(x1,y1) in zip(pts, pts[1:]):
        L = math.hypot(x1-x0, y1-y0)
        if L == 0: continue
        t = 0
        while t < L:
            e = min(t+dash, L)
            c.line([(x0+(x1-x0)*t/L, y0+(y1-y0)*t/L), (x0+(x1-x0)*e/L, y0+(y1-y0)*e/L)], color, w)
            t += dash+gap

def save(im, *path):
    p = P(*path); os.makedirs(os.path.dirname(p), exist_ok=True); im.save(p)

# ------------------------------------------------------------------ ROCKET PARTS
def nose(kind):
    spec = {"red_cone": ("e53935","b71c1c",.55,150), "starry_nose": ("2f5fb3","1b3a7a",.55,150),
            "gold_tip": ("ffc107","c79100",.85,125), "glass_dome": ("8fd8f5","3b95bd",.45,150),
            "green_spike": ("43c463","1f8a3a",1.0,110), "mystic_nose": ("8e44ad","5b2b7a",.45,150)}
    col, dark, ex, hw = spec[kind]; col, dark = hexc(col), hexc(dark)
    c = Cv(360, 200); cx = 180
    ys = [i*4 for i in range(51)]
    L = [(cx - hw*(y/200)**ex, y) for y in ys]; R = [(cx + hw*(y/200)**ex, y) for y in reversed(ys)]
    shape = L + R
    c.poly(shape, col)
    c.line([(cx - hw*0.62*(y/200)**ex, y+6) for y in range(30, 170, 6)], hexc("ffffff", 60), 10)
    c.rr((cx-hw, 178, cx+hw, 200), 6, dark)
    if kind in ("red_cone", "gold_tip", "green_spike"):
        for i in range(7):
            x = cx - hw + 18 + i*(2*hw-36)/6; c.circle(x, 189, 4, hexc("ffffff",200), OUT, 1.5)
    if kind == "starry_nose":
        for (x, y, r) in [(180,70,18),(130,130,16),(235,125,17),(180,160,14),(150,60,9),(215,80,9)]:
            c.poly(star_pts(x, y, r, r*.45), hexc("ffd54a"), hexc("c79100"), 2)
    if kind == "glass_dome":
        c.ell((cx-hw*.8, 26, cx-hw*.2, 96), hexc("ffffff", 170))
    if kind == "mystic_nose":
        c.circle(cx, 8, 12, hexc("ffd54a"), OUT, 3)
    c.poly(shape, None, OUT, 6)
    return c.done()

def porthole(c, cx, cy, r, glass="5aa9e6"):
    c.circle(cx, cy, r+12, hexc("9aa7b8"), OUT, 5)
    c.circle(cx, cy, r, hexc(glass), OUT, 5)
    c.ell((cx-r*.6, cy-r*.7, cx-r*.05, cy-r*.15), hexc("ffffff", 150))
    for a in range(0, 360, 45):
        c.circle(cx+(r+6)*math.cos(math.radians(a)), cy+(r+6)*math.sin(math.radians(a)), 3.2, hexc("5c6b80"))

def body(kind):
    c = Cv(360, 380); mask = Cv(360, 380); mask.rr((30, 0, 330, 380), 14, (255,255,255,255))
    pat = Cv(360, 380)
    if kind == "classic":
        pat.rr((0,0,360,380), 0, hexc("eef2f7"))
        pat.rr((0,0,360,60), 0, hexc("e53935")); pat.rr((0,330,360,380), 0, hexc("e53935"))
        pat.rr((0,60,360,72), 0, hexc("b71c1c")); pat.rr((0,318,360,330), 0, hexc("b71c1c"))
    elif kind == "patchwork":
        cols = ["f4b400","e53935","4a90d9","c9d2dc","f4b400","c9d2dc","e53935","4a90d9","4a90d9","f4b400","c9d2dc","e53935"]
        i = 0
        for r in range(4):
            for q in range(3):
                x0 = 30 + q*100; y0 = r*95
                pat.rr((x0, y0, x0+100, y0+95), 0, hexc(cols[i]), hexc("7c8aa0"), 2); i += 1
    elif kind == "striped_blue":
        for i in range(6):
            pat.rr((30+i*50, 0, 80+i*50, 380), 0, hexc("2f6fd0" if i%2==0 else "eaf2ff"))
    elif kind == "steel":
        pat.rr((0,0,360,380), 0, hexc("a9b4c2"))
        for y in (0, 126, 252): pat.rr((0, y+120, 360, y+126), 0, hexc("6f7c8e"))
        for y in (30, 156, 282):
            for x in (50, 310): pat.circle(x, y, 5, hexc("6f7c8e"))
    c.im.paste(pat.im, (0,0), mask.im.split()[3])
    c.line([(60, 20), (60, 360)], hexc("ffffff", 70), 12)
    c.rr((30, 0, 330, 380), 14, None, OUT, 6)
    porthole(c, 180, 190, 56, "ffb347" if kind == "steel" else "5aa9e6")
    return c.done()

def fins(kind):
    spec = {"swept_red":  ([(130,40),(30,190),(16,285),(120,250)], "e53935","b71c1c"),
            "tri_yellow": ([(130,110),(12,285),(125,250)], "f4b400","c79100"),
            "curved_orange": ([(130,50),(70,90),(30,150),(12,215),(14,285),(60,262),(125,240)], "ff8a1f","c25a00"),
            "big_wings":  ([(130,20),(0,150),(0,290),(125,235)], "8e44ad","5b2b7a")}
    pts, col, dark = spec[kind]; col, dark = hexc(col), hexc(dark)
    c = Cv(460, 300)
    for mirror in (False, True):
        P_ = [((460-x) if mirror else x, y) for x, y in pts]
        c.poly(P_, col, OUT, 6)
        a, b = P_[0], P_[-1]; c.line([a, b], dark, 8)
    return c.done()

def engine(kind):
    c = Cv(360, 120)
    def nozzle(cx, w, h, y0, main, rim):
        c.poly([(cx-w*.35, y0), (cx+w*.35, y0), (cx+w*.5, y0+h), (cx-w*.5, y0+h)], hexc(main), OUT, 5)
        c.rr((cx-w*.4, y0-4, cx+w*.4, y0+14), 5, hexc("7d8aa0"), OUT, 4)
        c.rr((cx-w*.5, y0+h-12, cx+w*.5, y0+h), 5, hexc(rim), OUT, 4)
    if kind == "single_nozzle":
        c.rr((100, 0, 260, 22), 8, hexc("7d8aa0"), OUT, 5); nozzle(180, 190, 100, 14, "b8c2d0", "ff8a1f")
    elif kind == "double_nozzle":
        c.rr((60, 0, 300, 22), 8, hexc("7d8aa0"), OUT, 5)
        nozzle(120, 130, 100, 14, "b8c2d0", "ff8a1f"); nozzle(240, 130, 100, 14, "b8c2d0", "ff8a1f")
    elif kind == "triple_nozzle":
        c.rr((40, 0, 320, 22), 8, hexc("7d8aa0"), OUT, 5)
        for x in (90, 180, 270): nozzle(x, 105, 100, 14, "d0d7e2", "e53935")
    elif kind == "plasma":
        c.rr((70, 0, 290, 22), 8, hexc("5b2b7a"), OUT, 5)
        nozzle(180, 200, 100, 14, "6a5acd", "26d9e8")
        c.ell((130, 70, 230, 118), hexc("26d9e8", 150))
    return c.done()

def fit_icon(im, size=256, box=215):
    bb = im.getbbox(); im = im.crop(bb); r = min(box/im.width, box/im.height)
    im = im.resize((max(1,int(im.width*r)), max(1,int(im.height*r))), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0,0,0,0)); out.paste(im, ((size-im.width)//2, (size-im.height)//2), im); return out

def sticker(kind):
    c = Cv(256, 256)
    if kind == "smiley":
        c.circle(128,128,100,hexc("ffd54a"),OUT,7); c.circle(95,105,11,OUT); c.circle(161,105,11,OUT)
        c.line([(78,150),(100,180),(128,190),(156,180),(178,150)], OUT, 9)
    elif kind == "star":
        c.poly(star_pts(128,134,112,48), hexc("ffd54a"), hexc("c79100"), 8)
    elif kind == "heart":
        pts = []
        for t in range(0, 360, 4):
            r = math.radians(t); pts.append((128+7.2*16*math.sin(r)**3, 118-7.2*(13*math.cos(r)-5*math.cos(2*r)-2*math.cos(3*r)-math.cos(4*r))))
        c.poly(pts, hexc("e53970"), hexc("9c1c45"), 7)
    elif kind == "planet":
        c.circle(128,128,70,hexc("8e6bd8"),OUT,7); c.ell((20,100,236,156), None, hexc("ffd54a"), 9)
    return c.done()

PARTS = [  # id, category, name, kind, star_cost, unlock_level
    ("red_cone",0,"Red Cone","red_cone",0,1), ("starry_nose",0,"Starry Nose","starry_nose",0,1),
    ("gold_tip",0,"Gold Tip","gold_tip",100,1), ("glass_dome",0,"Glass Dome","glass_dome",0,2),
    ("green_spike",0,"Green Spike","green_spike",250,1), ("mystic_nose",0,"Mystic Nose","mystic_nose",0,4),
    ("classic_body",1,"Classic","classic",0,1), ("patchwork_body",1,"Patchwork","patchwork",0,1),
    ("striped_body",1,"Blue Stripes","striped_blue",150,1), ("steel_body",1,"Steel","steel",0,2),
    ("swept_red",2,"Swept Red","swept_red",0,1), ("tri_yellow",2,"Yellow Tri","tri_yellow",0,1),
    ("curved_orange",2,"Curvy","curved_orange",120,1), ("big_wings",2,"Big Wings","big_wings",0,3),
    ("single_nozzle",3,"Single","single_nozzle",0,1), ("double_nozzle",3,"Double","double_nozzle",0,1),
    ("triple_nozzle",3,"Triple","triple_nozzle",300,1), ("plasma_engine",3,"Plasma","plasma",0,4),
    ("smiley",4,"Smiley","smiley",0,1), ("gold_star",4,"Star","star",0,1),
    ("heart",4,"Heart","heart",50,1), ("mini_planet",4,"Planet","planet",0,3),
]
def gen_parts():
    fn = {0: nose, 1: body, 2: fins, 3: engine}
    os.makedirs(P("Data","Parts"), exist_ok=True)
    for pid, cat, name, kind, cost, lvl in PARTS:
        sp = fn[cat](kind) if cat < 4 else sticker(kind)
        save(sp, "Assets","Parts",f"{pid}_sprite.png"); save(fit_icon(sp), "Assets","Parts",f"{pid}_icon.png")
        thrust = {0:1.0}.get(cat, 1.0) + (0.2 if cost else 0)
        open(P("Data","Parts",f"{pid}.tres"), "w").write(f'''[gd_resource type="Resource" script_class="PartData" load_steps=4 format=3]

[ext_resource type="Script" path="res://Script/Core/part_data.gd" id="1"]
[ext_resource type="Texture2D" path="res://Assets/Parts/{pid}_icon.png" id="2"]
[ext_resource type="Texture2D" path="res://Assets/Parts/{pid}_sprite.png" id="3"]

[resource]
script = ExtResource("1")
id = &"{pid}"
display_name = "{name}"
category = {cat}
icon = ExtResource("2")
sprite = ExtResource("3")
star_cost = {cost}
unlock_level = {lvl}
stats = {{
"fuel": 1.0,
"thrust": {thrust},
"weight": 1.0
}}
''')

# ------------------------------------------------------------------ GHOST BLUEPRINT
def gen_ghost():
    c = Cv(520, 800); col = hexc("cfe6ff", 215); cx = 260; cy = 400
    nose_pts = [(cx-150*(y/200)**.55, cy-390+y) for y in range(0, 201, 5)]
    nose_pts += [(cx+150*(y/200)**.55, cy-390+y) for y in range(200, -1, -5)]
    nose_pts.append(nose_pts[0]); dashed(c, nose_pts, col, 5)
    dashed(c, [(cx-150,cy-190),(cx-150,cy+190),(cx+150,cy+190),(cx+150,cy-190),(cx-150,cy-190)], col, 5)
    for sgn in (-1, 1):
        pts = [(cx+sgn*(150-0), cy+30), (cx+sgn*(150+110), cy+160), (cx+sgn*(150+110), cy+260), (cx+sgn*120, cy+230)]
        dashed(c, pts, col, 5)
    dashed(c, [(cx-90,cy+190),(cx-110,cy+310),(cx+110,cy+310),(cx+90,cy+190)], col, 5)
    for yy in (-190, 190):  # ring ellipses at the joints
        pts = [(cx+150*math.cos(math.radians(a)), cy+yy+22*math.sin(math.radians(a))) for a in range(0, 361, 6)]
        dashed(c, pts, col, 4, 12, 9)
    save(c.done(), "Assets","UI","ghost.png")

# ------------------------------------------------------------------ ICONS
def icon(name, w, h, fn):
    c = Cv(w, h); fn(c, w, h); save(c.done(), "Assets","UI",name+".png")

def i_star(c,w,h): c.poly(star_pts(w/2,h/2+3,w*.46,w*.2), hexc("ffc933"), hexc("e08a00"), w*.06); c.line([(w*.38,h*.40),(w*.5,h*.2)], hexc("fff3b0"), w*.05)
def i_bolt(c,w,h):
    c.poly([(w*.5+w*.34*math.cos(math.radians(a)), h*.36+w*.34*math.sin(math.radians(a))) for a in range(0,360,60)], hexc("b9c3d1"), hexc("5b6778"), 4)
    c.circle(w*.5,h*.36,w*.14,hexc("5b6778")); c.rr((w*.4,h*.55,w*.6,h*.95),4,hexc("9aa6b6"),hexc("5b6778"),3)
    for y in (.65,.75,.85): c.line([(w*.4,h*y),(w*.6,h*y-.04*h)], hexc("5b6778"), 3)
def i_lock(c,w,h):
    c.d.arc([w*.24*c.S, h*.04*c.S, w*.76*c.S, h*.6*c.S], 180, 360, fill=hexc("c5cdd8"), width=int(w*.1*c.S))
    c.line([(w*.27,h*.33),(w*.27,h*.5)], hexc("c5cdd8"), w*.1); c.line([(w*.73,h*.33),(w*.73,h*.5)], hexc("c5cdd8"), w*.1)
    c.rr((w*.14,h*.42,w*.86,h*.94), w*.1, hexc("ffc933"), hexc("a86b00"), w*.04)
    c.circle(w*.5,h*.62,w*.08,hexc("5b3a00")); c.poly([(w*.47,h*.64),(w*.53,h*.64),(w*.56,h*.8),(w*.44,h*.8)], hexc("5b3a00"))
def i_back(c,w,h): c.poly([(w*.05,h*.5),(w*.45,h*.1),(w*.45,h*.33),(w*.95,h*.33),(w*.95,h*.67),(w*.45,h*.67),(w*.45,h*.9)], hexc("fff3c4"), hexc("a86b00"), w*.05)
def i_curve(c,w,h,flip):
    pts = [(w*.5+w*.3*math.cos(math.radians(a)), h*.58+h*.28*math.sin(math.radians(a))) for a in range(200, 380, 10)]
    if flip: pts = [(w-x, y) for x, y in pts]
    c.line(pts, hexc("ffffff"), w*.1); x, y = pts[-1]; s = -1 if flip else 1
    c.poly([(x-s*w*.17, y-h*.12), (x+s*w*.1, y+h*.14), (x+s*w*.2, y-h*.1)], hexc("ffffff"))
def i_trash(c,w,h):
    c.rr((w*.2,h*.28,w*.8,h*.92),6,hexc("ffffff"),None,0); c.rr((w*.12,h*.15,w*.88,h*.28),5,hexc("ffffff"))
    c.rr((w*.38,h*.04,w*.62,h*.17),4,hexc("ffffff"))
    for x in (.36,.5,.64): c.line([(w*x,h*.4),(w*x,h*.8)], hexc("e53935"), w*.06)
def i_save(c,w,h):
    c.rr((w*.1,h*.1,w*.9,h*.9),8,hexc("ffffff")); c.rr((w*.28,h*.1,w*.7,h*.36),3,hexc("5b8fd9")); c.rr((w*.22,h*.55,w*.78,h*.9),4,hexc("5b8fd9"))
def i_bulb(c,w,h): c.circle(w*.5,h*.42,w*.3,hexc("ffd54a"),hexc("c79100"),3); c.rr((w*.36,h*.68,w*.64,h*.9),4,hexc("9aa6b6"),hexc("5b6778"),2)
def i_gear(c,w,h):
    for a in range(0,360,45): 
        r=math.radians(a); c.circle(w*.5+w*.37*math.cos(r),h*.5+h*.37*math.sin(r),w*.11,hexc("aab6c6"))
    c.circle(w*.5,h*.5,w*.34,hexc("aab6c6"),hexc("5b6778"),4); c.circle(w*.5,h*.5,w*.14,hexc("2a3a63"))
def i_music(c,w,h):
    c.circle(w*.32,h*.78,w*.16,hexc("ffffff")); c.circle(w*.74,h*.68,w*.16,hexc("ffffff"))
    c.line([(w*.46,h*.78),(w*.46,h*.18),(w*.88,h*.08),(w*.88,h*.68)], hexc("ffffff"), w*.07)
def i_speaker(c,w,h):
    c.poly([(w*.1,h*.38),(w*.3,h*.38),(w*.5,h*.2),(w*.5,h*.8),(w*.3,h*.62),(w*.1,h*.62)], hexc("ffffff"))
    for r in (.2,.34): c.d.arc([(w*.5-w*r+w*.12)*c.S,(h*.5-h*r)*c.S,(w*.5+w*r+w*.12)*c.S,(h*.5+h*r)*c.S],-45,45,fill=hexc("ffffff"),width=int(w*.06*c.S))
def i_door(c,w,h): c.rr((w*.22,h*.08,w*.78,h*.92),6,hexc("ffb3a7"),hexc("8a1c10"),4); c.rr((w*.32,h*.2,w*.68,h*.8),4,hexc("4aa3df")); c.circle(w*.62,h*.52,w*.04,hexc("ffd54a"))
def i_planet(c,w,h,col="ff9f1c",ring="ffd9a0"):
    c.circle(w*.5,h*.5,w*.28,hexc(col),OUT,4); c.ell((w*.04,h*.38,w*.96,h*.64),None,hexc(ring),w*.06)
    c.circle(w*.5,h*.5,w*.28,None,OUT,4)
def i_blueprint(c,w,h):
    c.rr((w*.1,h*.12,w*.78,h*.88),6,hexc("3b82d6"),hexc("ffffff"),3)
    c.poly(star_pts(w*.44,h*.5,w*.2,w*.08,3,-90), None, hexc("ffffff"), 3)
    c.line([(w*.35,h*.9),(w*.9,h*.3)], hexc("ffc933"), w*.12); c.circle(w*.9,h*.27,w*.1,hexc("ffc933"),OUT,3)
def i_hangar(c,w,h):
    c.poly([(w*.05,h*.4),(w*.5,h*.1),(w*.95,h*.4),(w*.95,h*.92),(w*.05,h*.92)], hexc("e8eef7"), OUT, 4)
    c.rr((w*.22,h*.5,w*.78,h*.92),4,hexc("8a98ad"),OUT,3)
    for y in (.6,.7,.8): c.line([(w*.24,h*y),(w*.76,h*y)], hexc("5b6778"), 3)
def i_badge(c,w,h):
    c.poly([(w*.3,h*.55),(w*.18,h*.95),(w*.38,h*.85),(w*.5,h*.95),(w*.5,h*.6)], hexc("4a90d9"), OUT, 3)
    c.poly([(w*.7,h*.55),(w*.82,h*.95),(w*.62,h*.85),(w*.5,h*.95),(w*.5,h*.6)], hexc("2f6fd0"), OUT, 3)
    c.circle(w*.5,h*.4,w*.32,hexc("ffc933"),hexc("a86b00"),4); c.poly(star_pts(w*.5,h*.4,w*.18,w*.08), hexc("fff3b0"), hexc("a86b00"), 2)
def i_scope(c,w,h):
    c.line([(w*.5,h*.45),(w*.3,h*.95)], hexc("cfd8e6"), w*.06); c.line([(w*.5,h*.45),(w*.7,h*.95)], hexc("cfd8e6"), w*.06)
    c.poly([(w*.1,h*.35),(w*.75,h*.05),(w*.88,h*.3),(w*.23,h*.6)], hexc("6f86a8"), OUT, 3)
def i_tab_cone(c,w,h): c.poly([(w*.1,h*.85)]+[(w*.5-w*.4*(t/20)**.55*1, h*.1+h*.75*t/20) for t in range(0,21)][::-1][:0]+[(w*.5,h*.1),(w*.9,h*.85),(w*.1,h*.85)], hexc("e53935"), OUT, 4)
def i_tab_body(c,w,h): c.rr((w*.18,h*.1,w*.82,h*.9),w*.2,hexc("e8eef7"),OUT,4); c.circle(w*.5,h*.5,w*.15,hexc("5aa9e6"),OUT,3)
def i_tab_fin(c,w,h): c.poly([(w*.2,h*.1),(w*.9,h*.5),(w*.2,h*.9),(w*.4,h*.5)], hexc("e8eef7"), OUT, 4)
def i_tab_engine(c,w,h):
    c.poly([(w*.5,h*.0),(w*.72,h*.5),(w*.5,h*.62),(w*.28,h*.5)], hexc("e8eef7"), OUT, 3)
    c.poly([(w*.38,h*.62),(w*.5,h*.98),(w*.62,h*.62)], hexc("ff9f1c"), hexc("c25a00"), 3)
def i_tab_sticker(c,w,h): c.poly(star_pts(w/2,h/2+2,w*.46,w*.22), hexc("ffc933"), hexc("e08a00"), 4); c.circle(w*.4,h*.5,3,OUT); c.circle(w*.6,h*.5,3,OUT); c.line([(w*.4,h*.62),(w*.5,h*.7),(w*.6,h*.62)],OUT,3)

def toggle(name, on):
    c = Cv(116, 60); c.rr((2,6,114,54), 24, hexc("3fb950" if on else "5a6f94"), hexc("1c2a55"), 4)
    x = 86 if on else 30; c.circle(x, 30, 19, hexc("ffffff"), hexc("1c2a55"), 3); save(c.done(), "Assets","UI",name+".png")

def gen_icons():
    for n,w,h,f in [("star",96,96,i_star),("bolt",96,96,i_bolt),("lock",96,96,i_lock),("arrow_back",72,72,i_back),
        ("trash",64,64,i_trash),("save",64,64,i_save),("bulb",48,48,i_bulb),("gear",80,80,i_gear),("music",56,56,i_music),
        ("speaker",56,56,i_speaker),("door",64,64,i_door),("menu_fly",110,110,i_planet),("menu_build",120,120,i_blueprint),
        ("menu_hangar",72,72,i_hangar),("menu_map",80,80,lambda c,w,h:i_planet(c,w,h,"a855f7","e9c9ff")),("menu_badge",72,72,i_badge),
        ("menu_scope",72,72,i_scope),
        ("tab_nose",72,72,i_tab_cone),("tab_body",72,72,i_tab_body),("tab_fins",72,72,i_tab_fin),("tab_engine",72,72,i_tab_engine),("tab_sticker",72,72,i_tab_sticker)]:
        icon(n,w,h,f)
    icon("undo",64,64,lambda c,w,h:i_curve(c,w,h,False)); icon("redo",64,64,lambda c,w,h:i_curve(c,w,h,True))
    toggle("toggle_on", True); toggle("toggle_off", False)
    c = Cv(56,56); c.poly([(10,6),(50,28),(10,50)], hexc("fff3c4"), hexc("a86b00"), 3); save(c.done(),"Assets","UI","play.png")

# ------------------------------------------------------------------ CHARACTERS
def gen_robot():
    c = Cv(300, 360)
    c.line([(150,20),(150,60)], hexc("8a98ad"), 8); c.circle(150,18,13,hexc("e53935"),OUT,4)
    c.rr((60,56,240,190),44,hexc("e8eef7"),OUT,6); c.rr((82,78,218,168),30,hexc("1b2a4e"),OUT,5)
    for x in (122,178): c.d.arc([(x-16)*c.S,(112-14)*c.S,(x+16)*c.S,(112+18)*c.S],200,340,fill=hexc("3be0ff"),width=9*c.S)
    c.d.arc([122*c.S,118*c.S,178*c.S,156*c.S],20,160,fill=hexc("3be0ff"),width=8*c.S)
    c.rr((92,196,208,290),30,hexc("c9d4e3"),OUT,6); c.rr((112,214,188,262),10,hexc("2a8fbd"),OUT,4)
    c.line([(122,242),(138,226),(152,246),(166,222),(178,238)], hexc("c9f6ff"), 4)
    c.line([(92,222),(40,268),(20,230)], hexc("9aa7b8"), 18); c.circle(20,226,16,hexc("c9d4e3"),OUT,5)
    c.line([(208,222),(262,262),(280,320)], hexc("9aa7b8"), 18); c.circle(280,322,16,hexc("c9d4e3"),OUT,5)
    c.poly([(125,296),(175,296),(158,350),(142,350)], hexc("5ee0ff", 200))
    save(c.done(), "Assets","UI","robot.png")

def head(c, cx, cy, r):
    c.circle(cx, cy, r, hexc("e9f2ff"), OUT, 6); c.circle(cx, cy+4, r*.78, hexc("26406e"))
    c.circle(cx, cy+6, r*.68, hexc("ffd7b3")); c.ell((cx-r*.68, cy-r*.72, cx+r*.68, cy-r*.05), hexc("6b3e26"))
    c.circle(cx-r*.26, cy+r*.08, r*.09, OUT); c.circle(cx+r*.26, cy+r*.08, r*.09, OUT)
    c.line([(cx-r*.28,cy+r*.34),(cx,cy+r*.5),(cx+r*.28,cy+r*.34)], hexc("b3421f"), r*.07)
    c.ell((cx-r*.55, cy-r*.62, cx-r*.05, cy-r*.28), hexc("ffffff",150))

def gen_astronaut():
    c = Cv(280, 400)
    c.rr((190,120,262,250),18,hexc("9aa7b8"),OUT,5)
    c.rr((70,160,210,320),46,hexc("f4f7fc"),OUT,6)
    c.rr((90,190,190,250),12,hexc("dfe7f3"),OUT,4)
    for i,col in enumerate(("e53935","4aa3df","ffc933")): c.circle(110+i*28,214,8,hexc(col),OUT,2)
    c.line([(80,190),(30,230)], hexc("f4f7fc"), 34); c.line([(200,190),(228,262)], hexc("f4f7fc"), 34)
    c.circle(30,232,19,hexc("9aa7b8"),OUT,4); c.circle(230,268,19,hexc("9aa7b8"),OUT,4)
    c.rr((88,300,138,388),18,hexc("f4f7fc"),OUT,5); c.rr((144,300,194,388),18,hexc("f4f7fc"),OUT,5)
    c.rr((84,366,142,392),10,hexc("e53935"),OUT,4); c.rr((140,366,198,392),10,hexc("e53935"),OUT,4)
    head(c, 140, 100, 90); save(c.done(), "Assets","UI","astronaut.png")
    a = Cv(128,128); head(a, 64, 66, 54); save(a.done(), "Assets","UI","avatar.png")

# ------------------------------------------------------------------ BACKGROUNDS
def vgrad(w, h, top, bot):
    g = Image.linspace if False else None
    im = Image.new("RGBA", (w, h)); d = ImageDraw.Draw(im)
    for y in range(h):
        t = y/(h-1); d.line([(0,y),(w,y)], fill=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3))+(255,))
    return im

def sparkle(d, x, y, r, col):
    d.polygon([(x,y-r),(x+r*.25,y-r*.25),(x+r,y),(x+r*.25,y+r*.25),(x,y+r),(x-r*.25,y+r*.25),(x-r,y),(x-r*.25,y-r*.25)], fill=col)

def gen_menu_bg():
    W, H = 1920, 1080; random.seed(7)
    im = vgrad(W, H, (22,34,92), (38,28,96))
    glow = Image.new("RGBA", (W, H), (0,0,0,0)); g = ImageDraw.Draw(glow)
    g.ellipse([-200,-100,900,700], fill=(120,70,190,70)); g.ellipse([1200,300,2300,1300], fill=(110,60,180,80)); g.ellipse([300,500,1300,1200], fill=(40,90,190,50))
    im = Image.alpha_composite(im, glow.filter(ImageFilter.GaussianBlur(120)))
    grid = Image.new("RGBA", (W, H), (0,0,0,0)); gd = ImageDraw.Draw(grid)
    for x in range(1250, W, 48): gd.line([(x,0),(x,H)], fill=(120,170,255,22), width=1)
    for y in range(0, H, 48): gd.line([(1250,y),(W,y)], fill=(120,170,255,22), width=1)
    im = Image.alpha_composite(im, grid)
    d = ImageDraw.Draw(im)
    for _ in range(170):
        x, y = random.randint(0,W), random.randint(0,H-200); r = random.choice([1,1,1,2,2,3]); d.ellipse([x-r,y-r,x+r,y+r], fill=(255,255,255,random.randint(120,230)))
    for (x,y,r,col) in [(390,200,16,(255,220,120)),(1000,150,13,(160,220,255)),(1640,820,16,(255,230,140)),(1060,640,11,(200,230,255)),(1830,620,12,(255,220,120)),(100,600,14,(160,220,255))]:
        sparkle(d, x, y, r*1.6, col+(255,))
    c = Cv(W, H, 2)
    dashed(c, [(300+ (i)*12, 760 - 150*math.sin(i/30*math.pi)) for i in range(0,31)], hexc("a9c4ff",110), 3)
    dashed(c, [(1250+i*14, 860 - 70*math.sin(i/28*math.pi)) for i in range(0,29)], hexc("a9c4ff",110), 3)
    dashed(c, [(1700+i*(-12), 330 - 50*math.sin(i/24*math.pi)) for i in range(0,25)], hexc("a9c4ff",110), 3)
    # ringed planet
    c.ell((330,330,520,520), hexc("f0a35e"), hexc("a95b2a"), 5)
    for i, col in enumerate(("e57a9b","f6c177","e57a9b")): c.line([(342+i*8,380+i*45),(508-i*8,380+i*45)], hexc(col,160), 12)
    c.ell((220,380,640,470), None, hexc("ffc4e1",230), 12)
    c.d.pieslice([330*c.S,330*c.S,520*c.S,520*c.S], 0, 180, fill=None)
    # earth
    c.circle(1065, 660, 72, hexc("2f78d6"), hexc("1c4f9a"), 5)
    for (x,y,rx,ry) in [(1040,635,30,22),(1090,690,26,18),(1070,610,18,12)]: c.ell((x-rx,y-ry,x+rx,y+ry), hexc("49b05a"))
    # moon with a smile
    c.circle(1685, 235, 78, hexc("d6dbe4"), hexc("8a93a6"), 5)
    for (x,y,r) in [(1650,205,13),(1720,260,15),(1690,300,9),(1730,205,8)]: c.circle(x,y,r,hexc("b9c0cd"))
    c.circle(1665,235,6,OUT); c.circle(1710,235,6,OUT); c.line([(1664,260),(1688,272),(1712,260)], OUT, 5)
    # asteroids
    for (x,y,r) in [(1040,160,24),(350,1130-250,34),(330,1080,0),(1900-440,1080-160,26)]:
        if r: c.ell((x-r,y-r*.8,x+r,y+r*.8), hexc("8b8f9e"), OUT, 4)
    ast = c.done(); im = Image.alpha_composite(im, ast)
    # moon surface + launch pad
    g = Cv(W, H, 2)
    g.poly([(0,1010),(160,950),(420,935),(760,945),(1100,980),(1500,1010),(1920,1030),(1920,1080),(0,1080)], hexc("5e7390"), hexc("9fb3cc"), 5)
    g.poly([(0,1040),(300,1010),(700,1020),(1200,1050),(1920,1060),(1920,1080),(0,1080)], hexc("3c4d73"))
    for (x,y,rx,ry) in [(250,1040,120,26),(820,1030,90,18),(1380,1052,110,22)]: g.ell((x-rx,y-ry,x+rx,y+ry), hexc("4a5d80"), hexc("8aa0c0"), 3)
    g.ell((300,900,780,1010), hexc("8896ad"), OUT, 5); g.ell((330,905,750,985), hexc("b7c2d3"))
    for i in range(10): g.poly([(330+i*42,985),(372+i*42,985),(392+i*42,1010),(350+i*42,1010)], hexc("e53935" if i%2==0 else "ffc933"))
    g.ell((330,905,750,985), None, hexc("ffc933"), 4)
    im = Image.alpha_composite(im, g.done())
    save(im.convert("RGB"), "Assets","UI","Backgrounds","menu_bg.png")

def gen_workshop_bg():
    W, H = 1920, 1080; random.seed(11)
    im = vgrad(W, H, (24,36,86), (52,72,110)); d = ImageDraw.Draw(im)
    # starry skylight
    for _ in range(140):
        x, y = random.randint(0,W), random.randint(0,420); r = random.choice([1,1,2,2,3]); d.ellipse([x-r,y-r,x+r,y+r], fill=(255,255,255,random.randint(110,230)))
    for (x,y) in [(310,220),(1580,160),(640,90)]: sparkle(d, x, y, 16, (255,220,120,255))
    c = Cv(W, H, 2)
    # arched steel ribs
    for k, off in enumerate((0, 70, 140)):
        c.d.arc([(150+off)*c.S, (90+off*.6)*c.S, (1770-off)*c.S, (1500)*c.S], 180, 360, fill=hexc("6f86b0" if k else "8aa2cc"), width=int((26-k*6)*c.S))
    for a in range(200, 345, 16):
        r = math.radians(a); x0, y0 = 960+810*math.cos(r), 800+710*math.sin(r); x1, y1 = 960+600*math.cos(r), 800+520*math.sin(r)
        c.line([(x0,y0),(x1,y1)], hexc("6f86b0"), 12)
    c.rr((0,780,1920,1080), 0, hexc("8d9bb5"))
    for x in range(-200, 2200, 160): c.line([(x,860),(x*1.35-340,1080)], hexc("7a88a4"), 3)
    for y in (880, 940, 1010): c.line([(0,y),(1920,y)], hexc("7a88a4"), 3)
    # blueprint board
    c.rr((738,171,1737,806), 40, hexc("2a63b0"), hexc("8fb4e8"), 6)
    im = Image.alpha_composite(im, c.done())
    bp = Image.new("RGBA", (W, H), (0,0,0,0)); b = ImageDraw.Draw(bp)
    for x in range(740, 1737, 36): b.line([(x,176),(x,800)], fill=(160,200,255,40), width=1)
    for y in range(176, 800, 36): b.line([(740,y),(1735,y)], fill=(160,200,255,40), width=1)
    for x in (900, 1235, 1570): b.line([(x,200),(x,790)], fill=(255,200,60,150), width=2)
    for y in (300, 545): b.line([(760,y),(1715,y)], fill=(255,200,60,120), width=2)
    im = Image.alpha_composite(im, bp)
    c = Cv(W, H, 2)
    # lamps
    for (x,y,rot) in [(1260,0,0)]: pass
    # launch pad
    c.poly([(960,870),(1510,870),(1580,960),(890,960)], hexc("9aa7bd"), OUT, 5)
    c.ell((1040,880,1430,940), hexc("6c788d"), hexc("ffc933"), 5)
    c.poly([(930,960),(1540,960),(1560,1010),(910,1010)], hexc("2b2f3a"))
    for i in range(14): c.poly([(930+i*44,960),(956+i*44,960),(944+i*44,1010),(918+i*44,1010)], hexc("ffc933"))
    # robot arms
    for sgn, base in ((-1, 880), (1, 1590)):
        j1 = (base, 1010); j2 = (base+sgn*(-40), 900); j3 = (base+sgn*(-150), 730 if sgn==-1 else 740)
        c.line([j1,j2], hexc("f2b134"), 46); c.line([j2,j3], hexc("f2b134"), 38)
        for (x,y,r) in (j1+(34,), j2+(28,), j3+(24,)): c.circle(x,y,r,hexc("8896ad"),OUT,5)
        c.line([j3, (j3[0]+sgn*-60, j3[1]-40)], hexc("8896ad"), 12); c.line([j3, (j3[0]+sgn*-70, j3[1]+20)], hexc("8896ad"), 12)
    # pegboards and tools
    for x0 in (30, 1780):
        pass
    c.rr((1790,640,1900,860), 8, hexc("97a4bb"), OUT, 4)
    for i,x in enumerate((1815,1850,1880)): c.line([(x,665),(x,800-i*20)], hexc("cfd8e6"), 10)
    c.rr((1790,880,1900,990), 6, hexc("b5834f"), OUT, 4)
    im = Image.alpha_composite(im, c.done())
    save(im.convert("RGB"), "Assets","UI","Backgrounds","workshop_bg.png")

def gen_flight_bg():
    random.seed(3); im = vgrad(1920,1080,(8,12,40),(30,18,80)); d = ImageDraw.Draw(im)
    for _ in range(260): x,y=random.randint(0,1920),random.randint(0,1080); r=random.choice([1,1,2,3]); d.ellipse([x-r,y-r,x+r,y+r],fill=(255,255,255,200))
    save(im.convert("RGB"), "Assets","UI","Backgrounds","flight_bg.png")

if __name__ == "__main__":
    gen_parts(); gen_ghost(); gen_icons(); gen_robot(); gen_astronaut(); gen_menu_bg(); gen_workshop_bg(); gen_flight_bg()
    print("art done")
