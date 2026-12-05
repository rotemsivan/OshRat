"""Neckwear (`neck`), props held in the right paw (`prop`) and backgrounds.

- Neckwear sits on the body, over the top and under the chin's shadow.
- A prop rides the right forearm (it's drawn in that group), so it swings
  with a wave. The right paw is at (236, 436).
- A background fills the whole canvas, behind the rat; it's only drawn where
  the rat has room around him (the wardrobe, the profile picture).
"""

from __future__ import annotations

import math

from kit import (CANVAS_H, CANVAS_W, DEEP, LINE, LINE_W, LIT, MID, SHADE, SOFT, Piece,
                 mirror_d, poly_d, symmetric, volume)
from tops import _star

GOLD = [(0, "#FFE58A"), (0.5, "#F2C94C"), (1, "#C8962A")]
GOLD_LINE = "#8A6A1E"

# ------------------------------------------------------------------ neck


def scarf():
    p = Piece("neck-scarf")
    m, t = p(None, "main"), p(None, "trim")
    wrap = "M132 292 C150 312 210 312 228 292 L234 314 C212 338 148 338 126 314 Z"
    tail = "M142 318 C152 322 162 324 172 324 L170 410 L138 404 Z"
    volume(m, tail)
    for y in (350, 372):
        t.path(f"M141 {y} L171 {y + 2} L171 {y + 10} L140 {y + 8} Z", fill=SOFT, stroke=LINE, width=1.4)
    volume(m, wrap, light=(0.3, 0), dark=(0.7, 1))
    for x in (150, 166, 194, 210):
        m.path(f"M{x} {316 + abs(x - 180) * 0.1} L{x + 2} {328 + abs(x - 180) * 0.05}", stroke=SHADE, width=1.6)
    ink = p(None, "ink")
    for x in range(140, 172, 5):
        ink.path(f"M{x} {404 + (x - 140) * 0.18} L{x} {414 + (x - 140) * 0.18}", stroke="#00000033", width=2.4)
    return p


def tie():
    p = Piece("neck-tie")
    m, t = p(None, "main"), p(None, "trim")
    knot = "M170 304 L190 304 L186 322 L174 322 Z"
    blade = "M174 322 L186 322 L196 400 L180 418 L164 400 Z"
    volume(m, blade)
    for k in range(4):
        y = 336 + k * 20
        t.path(f"M{172 - k * 2} {y + 6} L{188 + k * 2} {y - 4} L{189 + k * 2} {y + 2} L{171 - k * 2} {y + 12} Z",
               fill=SOFT, opacity=0.9)
    volume(m, knot)
    return p


def bowtie():
    p = Piece("neck-bowtie")
    m, t = p(None, "main"), p(None, "trim")
    left = "M180 312 C170 302 154 296 150 300 C146 308 146 318 150 326 C154 330 170 322 180 312 Z"
    for d in (left, mirror_d(left)):
        volume(m, d)
    m.path("M158 304 C164 308 168 310 172 312", stroke=SHADE, width=1.8)
    m.path(mirror_d("M158 304 C164 308 168 310 172 312"), stroke=SHADE, width=1.8)
    volume(t, "M173 304 C176 302 184 302 187 304 L187 320 C184 322 176 322 173 320 Z")
    return p


def bandana():
    p = Piece("neck-bandana")
    m = p(None, "main")
    d = "M134 294 C156 310 204 310 226 294 L216 312 C204 336 192 350 180 362 C168 350 156 336 144 312 Z"
    volume(m, d)
    m.path("M150 312 C164 326 172 340 180 350", stroke=SHADE, width=1.8)
    ink = p(None, "ink")
    for x, y in ((160, 314), (180, 320), (200, 314), (172, 334), (190, 334), (180, 346)):
        ink.ellipse(x, y, 3, 3, fill="#FFFFFF", opacity=0.85)
        ink.ellipse(x, y, 1.2, 1.2, fill="#FFFFFF")
    return p


def medal():
    p = Piece("neck-medal")
    m = p(None, "main")
    ribbon = "M146 292 L160 292 L184 370 L176 370 Z"
    for d in (ribbon, mirror_d(ribbon)):
        volume(m, d)
    ink = p(None, "ink")
    g = ink.linear(GOLD, 0, 0, 1, 1)
    ink.ellipse(180, 390, 24, 24, fill=g, stroke=GOLD_LINE, width=2.6)
    ink.ellipse(180, 390, 17, 17, fill="none", stroke=GOLD_LINE, width=1.4)
    ink.path(_star(180, 391, 11, 5), fill="#FFF3C4", stroke=GOLD_LINE, width=1.2)
    return p


# ------------------------------------------------------------------ props (right paw at 236, 436)

PX, PY = 236, 436


def shekel(ink, cx, cy, s=1.0, colour=GOLD_LINE, w=3):
    """The ₪ sign, two interlocking hooks."""
    a = (f"M{cx - 9 * s} {cy + 9 * s} L{cx - 9 * s} {cy - 8 * s} L{cx + 1 * s} {cy - 8 * s} "
         f"C{cx + 4 * s} {cy - 8 * s} {cx + 4 * s} {cy - 6 * s} {cx + 4 * s} {cy - 3 * s} L{cx + 4 * s} {cy + 4 * s}")
    b = (f"M{cx + 9 * s} {cy - 9 * s} L{cx + 9 * s} {cy + 8 * s} L{cx - 1 * s} {cy + 8 * s} "
         f"C{cx - 4 * s} {cy + 8 * s} {cx - 4 * s} {cy + 6 * s} {cx - 4 * s} {cy + 3 * s} L{cx - 4 * s} {cy - 4 * s}")
    for d in (a, b):
        ink.path(d, stroke=colour, width=w)


def coin():
    p = Piece("prop-coin")
    ink = p(None, "ink")
    cx, cy = PX + 4, PY + 4
    ink.ellipse(cx + 3, cy + 2, 21, 21, fill="#B07E1E")
    g = ink.radial([(0, "#FFF0A8"), (0.6, "#F2C94C"), (1, "#C8962A")], cx=0.35, cy=0.3, r=0.8)
    ink.ellipse(cx, cy, 21, 21, fill=g, stroke=GOLD_LINE, width=2.6)
    ink.ellipse(cx, cy, 15, 15, fill="none", stroke=GOLD_LINE, width=1.4, opacity=0.7)
    shekel(ink, cx, cy, 0.85)
    ink.gloss(cx - 8, cy - 9, 6, 3, 0.8)
    return p


def coffee():
    p = Piece("prop-coffee")
    m, ink = p(None, "main"), p(None, "ink")
    x, y = PX + 6, PY - 6
    cup = f"M{x - 16} {y - 22} L{x + 16} {y - 22} L{x + 12} {y + 26} C{x + 6} {y + 30} {x - 6} {y + 30} {x - 12} {y + 26} Z"
    g = ink.linear([(0, "#FFFFFF"), (1, "#DAD6CE")], 0, 0, 1, 0)
    ink.path(cup, fill=g, stroke="#8C8A86", width=2)
    sleeve = f"M{x - 15} {y - 6} L{x + 15} {y - 6} L{x + 13} {y + 12} L{x - 13} {y + 12} Z"
    volume(m, sleeve)
    lid = ink
    lid.path(f"M{x - 19} {y - 22} C{x - 19} {y - 32} {x + 19} {y - 32} {x + 19} {y - 22} Z", fill="#4A3A34", stroke="#2A1E1A", width=2)
    for k, dx in enumerate((-6, 4)):
        lid.path(f"M{x + dx} {y - 36} C{x + dx - 6} {y - 46} {x + dx + 6} {y - 52} {x + dx} {y - 62}", stroke="#FFFFFF", width=3, opacity=0.6)
    return p


def bag():
    p = Piece("prop-bag")
    m, t = p(None, "main"), p(None, "trim")
    x, y = PX + 4, PY + 6
    for dx in (-8, 8):
        m.path(f"M{x + dx - 6} {y + 10} C{x + dx - 6} {y - 8} {x + dx + 6} {y - 8} {x + dx + 6} {y + 10}", stroke=LINE, width=3.4)
    body = f"M{x - 26} {y + 6} L{x + 26} {y + 6} L{x + 30} {y + 66} L{x - 30} {y + 66} Z"
    volume(m, body)
    m.path(f"M{x - 26} {y + 6} L{x - 30} {y + 66}", stroke=SHADE, width=2)
    t.ellipse(x, y + 36, 11, 11, fill=SOFT, stroke=LINE, width=1.6)
    return p


def piggy():
    p = Piece("prop-piggy")
    m, ink = p(None, "main"), p(None, "ink")
    x, y = PX + 8, PY + 4
    body = (f"M{x - 30} {y} C{x - 30} {y - 22} {x + 22} {y - 26} {x + 28} {y - 4} "
            f"C{x + 32} {y + 14} {x + 18} {y + 26} {x - 4} {y + 26} C{x - 22} {y + 26} {x - 30} {y + 16} {x - 30} {y} Z")
    for lx in (-16, 12):
        volume(m, f"M{x + lx} {y + 18} L{x + lx + 8} {y + 18} L{x + lx + 7} {y + 32} L{x + lx + 1} {y + 32} Z")
    volume(m, body)
    volume(m, f"M{x + 24} {y - 6} C{x + 34} {y - 8} {x + 38} {y + 2} {x + 34} {y + 8} C{x + 30} {y + 10} {x + 26} {y + 6} {x + 24} {y - 6} Z")
    volume(m, f"M{x - 4} {y - 20} L{x + 6} {y - 32} L{x + 10} {y - 18} Z")
    ink.path(f"M{x - 8} {y - 18} L{x + 6} {y - 19}", stroke="#4A2A30", width=3)
    ink.ellipse(x + 14, y - 6, 2.6, 2.6, fill="#2A2630")
    for dy in (-2, 4):
        ink.ellipse(x + 32, y + dy, 1.2, 1.6, fill="#4A2A30")
    ink.gloss(x - 14, y - 12, 10, 5, 0.6)
    return p


def wallet():
    p = Piece("prop-wallet")
    m, ink = p(None, "main"), p(None, "ink")
    x, y = PX + 4, PY + 2
    ink.path(f"M{x - 14} {y - 28} L{x + 16} {y - 30} L{x + 18} {y - 4} L{x - 12} {y - 2} Z", fill="#7FB4E0", stroke="#3A6A98", width=1.6)
    body = f"M{x - 24} {y - 16} L{x + 24} {y - 16} C{x + 28} {y - 16} {x + 30} {y - 14} {x + 30} {y - 10} L{x + 30} {y + 22} C{x + 30} {y + 26} {x + 28} {y + 28} {x + 24} {y + 28} L{x - 24} {y + 28} C{x - 28} {y + 28} {x - 30} {y + 26} {x - 30} {y + 22} L{x - 30} {y - 10} C{x - 30} {y - 14} {x - 28} {y - 16} {x - 24} {y - 16} Z"
    volume(m, body)
    m.path(f"M{x - 24} {y - 10} L{x + 24} {y - 10} L{x + 24} {y + 22} L{x - 24} {y + 22} Z", stroke=SHADE, width=1.4, extra=' stroke-dasharray="3 3"')
    volume(m, f"M{x + 6} {y} L{x + 30} {y} L{x + 30} {y + 14} L{x + 6} {y + 14} C{x + 2} {y + 14} {x} {y + 10} {x} {y + 7} C{x} {y + 3} {x + 2} {y} {x + 6} {y} Z")
    ink.ellipse(x + 10, y + 7, 3, 3, fill="#C8A64E", stroke=GOLD_LINE, width=1)
    return p


def donut():
    """A doughnut in the paw — round, so it reads the same at any angle the
    arm takes. The glaze takes the colour."""
    p = Piece("prop-donut")
    m, ink = p(None, "main"), p(None, "ink")
    cx, cy = PX + 6, PY + 2
    g = ink.radial([(0, "#F0C58A"), (0.7, "#D9994E"), (1, "#B07430")], cx=0.4, cy=0.35, r=0.7)
    ink.ellipse(cx, cy, 22, 22, fill=g, stroke="#8A5A22", width=2)
    glaze = (f"M{cx - 19} {cy - 4} C{cx - 20} {cy - 18} {cx - 8} {cy - 21} {cx} {cy - 20} "
             f"C{cx + 12} {cy - 21} {cx + 21} {cy - 12} {cx + 19} {cy + 2} "
             f"C{cx + 18} {cy + 10} {cx + 12} {cy + 8} {cx + 10} {cy + 14} C{cx + 6} {cy + 20} {cx - 4} {cy + 16} {cx - 8} {cy + 18} "
             f"C{cx - 16} {cy + 20} {cx - 18} {cy + 8} {cx - 19} {cy - 4} Z")
    volume(m, glaze, light=(0.2, 0.1), dark=(0.9, 1))
    ink.ellipse(cx, cy, 7, 7, fill="#C98A44", stroke="#8A5A22", width=1.8)
    ink.gloss(cx - 9, cy - 11, 6, 3, 0.7)
    for dx, dy, c, a in ((-10, -6, "#FFFFFF", 30), (8, -12, "#3A9AD9", -20), (12, 2, "#F2C94C", 60),
                         (-4, 12, "#E6463F", 10), (-14, 6, "#3E9D5F", -40)):
        ink.path(f"M{cx + dx} {cy + dy} l{3 if a > 0 else -3} 2", stroke=c, width=2.4)
    return p


def trophy():
    p = Piece("prop-trophy")
    ink = p(None, "ink")
    x, y = PX + 6, PY - 12
    g = ink.linear(GOLD, 0, 0, 1, 1)
    for s in (-1, 1):
        ink.path(f"M{x + s * 20} {y - 18} C{x + s * 36} {y - 18} {x + s * 36} {y + 4} {x + s * 16} {y + 8}", stroke="#C8962A", width=5)
    cup = f"M{x - 22} {y - 26} L{x + 22} {y - 26} C{x + 22} {y + 4} {x + 12} {y + 18} {x} {y + 18} C{x - 12} {y + 18} {x - 22} {y + 4} {x - 22} {y - 26} Z"
    ink.path(cup, fill=g, stroke=GOLD_LINE, width=2.6)
    ink.path(f"M{x - 5} {y + 18} L{x + 5} {y + 18} L{x + 7} {y + 32} L{x - 7} {y + 32} Z", fill=g, stroke=GOLD_LINE, width=2)
    ink.path(f"M{x - 18} {y + 32} L{x + 18} {y + 32} L{x + 18} {y + 44} L{x - 18} {y + 44} Z", fill="#5A3A24", stroke="#2A1E14", width=2)
    ink.path(_star(x, y - 8, 9, 4), fill="#FFF3C4", stroke=GOLD_LINE, width=1)
    ink.gloss(x - 10, y - 16, 5, 9, 0.7)
    return p


# ------------------------------------------------------------------ backgrounds

FULL = f"M0 0 L{CANVAS_W} 0 L{CANVAS_W} {CANVAS_H} L0 {CANVAS_H} Z"


def spotlight():
    p = Piece("background-spotlight")
    m = p(None, "main")
    g = m.radial([(0, LIT), (0.6, SOFT), (1, SHADE)], cx=0.5, cy=0.42, r=0.7)
    m.path(FULL, fill=g)
    m.ellipse(180, 600, 190, 60, fill=MID, opacity=0.6)
    p(None, "ink").shadow(180, 568, 90, 14, 0.25)
    return p


def sunburst():
    p = Piece("background-sunburst")
    m, t = p(None, "main"), p(None, "trim")
    m.path(FULL, fill=LIT)
    cx, cy = 180, 260
    for k in range(16):
        a0 = math.radians(k * 22.5)
        a1 = math.radians(k * 22.5 + 11.25)
        R = 800
        d = f"M{cx} {cy} L{cx + R * math.cos(a0):.1f} {cy + R * math.sin(a0):.1f} L{cx + R * math.cos(a1):.1f} {cy + R * math.sin(a1):.1f} Z"
        t.path(d, fill=SOFT)
    g = t.radial([(0, "#FFFFFF", 0.7), (1, "#FFFFFF", 0)], cx=0.5, cy=0.4, r=0.5)
    p(None, "ink").path(FULL, fill=g)
    p(None, "ink").shadow(180, 568, 90, 14, 0.22)
    return p


def stars():
    p = Piece("background-stars")
    m = p(None, "main")
    g = m.linear([(0, SHADE), (1, LIT)], 0, 0, 0, 1)
    m.path(FULL, fill=g)
    ink = p(None, "ink")
    import random
    rnd = random.Random(7)
    for _ in range(46):
        x, y, r = rnd.uniform(6, 354), rnd.uniform(6, 520), rnd.uniform(1.2, 3.2)
        ink.ellipse(x, y, r, r, fill="#FFFFFF", opacity=rnd.uniform(0.4, 0.95))
    for x, y, r in ((52, 80, 9), (300, 330, 7), (40, 420, 6)):
        ink.path(_star(x, y, r, r * 0.4), fill="#FFF3C4")
    ink.ellipse(292, 92, 30, 30, fill="#FFF6D6")
    ink.ellipse(280, 84, 27, 27, fill="#000000", opacity=0.0)
    ink.ellipse(304, 98, 6, 6, fill="#E8DDB4")
    ink.ellipse(284, 104, 4, 4, fill="#E8DDB4")
    ink.shadow(180, 568, 90, 14, 0.3)
    return p


def city():
    p = Piece("background-city")
    m, t, ink = p(None, "main"), p(None, "trim"), p(None, "ink")
    g = m.linear([(0, SOFT), (1, LIT)], 0, 0, 0, 1)
    m.path(FULL, fill=g)
    blocks = [(0, 330, 50), (44, 260, 46), (86, 300, 40), (122, 220, 54), (172, 280, 42), (210, 240, 50),
              (256, 310, 44), (296, 200, 64)]
    for x, top, w in blocks:
        t.path(f"M{x} {CANVAS_H} L{x} {top} L{x + w} {top} L{x + w} {CANVAS_H} Z", fill=SHADE, stroke=DEEP, width=1.4)
        for wy in range(top + 14, 560, 22):
            for wx in range(x + 8, x + w - 8, 14):
                if (wx * 7 + wy * 3) % 5:
                    ink.path(f"M{wx} {wy} L{wx + 7} {wy} L{wx + 7} {wy + 10} L{wx} {wy + 10} Z", fill="#FFE9A8", opacity=0.85)
    ink.path(f"M0 560 L{CANVAS_W} 560 L{CANVAS_W} {CANVAS_H} L0 {CANVAS_H} Z", fill="#5A5660", opacity=0.55)
    ink.shadow(180, 568, 90, 14, 0.3)
    return p


def beach():
    p = Piece("background-beach")
    m, t, ink = p(None, "main"), p(None, "trim"), p(None, "ink")
    g = m.linear([(0, SOFT), (1, LIT)], 0, 0, 0, 1)
    m.path(FULL, fill=g)
    ink.ellipse(280, 120, 40, 40, fill="#FFD66B")
    ink.ellipse(280, 120, 54, 54, fill="#FFD66B", opacity=0.3)
    g2 = t.linear([(0, SOFT), (1, SHADE)], 0, 0, 0, 1)
    t.path(f"M0 420 C60 412 120 428 180 420 C240 412 300 428 360 420 L360 520 L0 520 Z", fill=g2)
    for y in (446, 474):
        ink.path(f"M20 {y} C50 {y - 6} 80 {y + 6} 110 {y} M220 {y + 10} C250 {y + 4} 280 {y + 16} 310 {y + 10}", stroke="#FFFFFF", width=2.4, opacity=0.6)
    ink.path(f"M0 500 C80 490 280 490 360 500 L360 {CANVAS_H} L0 {CANVAS_H} Z", fill="#F3DCA6")
    ink.shadow(180, 568, 90, 14, 0.25)
    return p


def vault():
    p = Piece("background-vault")
    m, t, ink = p(None, "main"), p(None, "trim"), p(None, "ink")
    g = m.linear([(0, SOFT), (1, MID)], 0, 0, 0, 1)
    m.path(FULL, fill=g)
    for y in range(40, 560, 60):
        m.path(f"M0 {y} L{CANVAS_W} {y}", stroke=SHADE, width=1.4)
    cx, cy, r = 180, 250, 150
    volume(t, f"M{cx - r} {cy} A{r} {r} 0 1 1 {cx + r} {cy} A{r} {r} 0 1 1 {cx - r} {cy} Z")
    t.ellipse(cx, cy, r - 22, r - 22, fill="none", stroke=SHADE, width=4)
    for k in range(6):
        a = math.radians(k * 60)
        t.path(f"M{cx} {cy} L{cx + 60 * math.cos(a):.1f} {cy + 60 * math.sin(a):.1f}", stroke=DEEP, width=7)
    g = ink.linear(GOLD, 0, 0, 1, 1)
    for x0, n in ((20, 5), (64, 3), (276, 4), (318, 6)):
        for k in range(n):
            y = 556 - k * 9
            ink.ellipse(x0 + 12, y, 18, 6, fill=g, stroke=GOLD_LINE, width=1.4)
    ink.path(f"M0 560 L{CANVAS_W} 560 L{CANVAS_W} {CANVAS_H} L0 {CANVAS_H} Z", fill="#000000", opacity=0.12)
    ink.shadow(180, 568, 90, 14, 0.3)
    return p


DESIGNS = {
    "neck-scarf": scarf,
    "neck-tie": tie,
    "neck-bowtie": bowtie,
    "neck-bandana": bandana,
    "neck-medal": medal,
    "prop-coin": coin,
    "prop-coffee": coffee,
    "prop-bag": bag,
    "prop-wallet": wallet,
    "prop-piggy": piggy,
    "prop-donut": donut,
    "prop-trophy": trophy,
    "background-spotlight": spotlight,
    "background-sunburst": sunburst,
    "background-beach": beach,
    "background-city": city,
    "background-stars": stars,
    "background-vault": vault,
}
