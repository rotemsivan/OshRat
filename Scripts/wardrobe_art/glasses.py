"""Glasses (`glasses` slot). One part, in the head group, over the eyes and
under the hat. Eyes sit at (150, 196) and (210, 196).

Frames are tinted (`main`); lenses are ink — clear glass is a faint
reflection so the eyes show through, sunglasses a dark gradient.
"""

from __future__ import annotations

import math

from kit import LINE, LINE_W, LIT, SHADE, SOFT, Piece, mirror_d, poly_d, volume

EYES = ((150, 196), (210, 196))


def _ring(cx, cy, rx, ry, t):
    """An elliptical frame as one closed band, `t` thick."""
    outer = f"M{cx - rx} {cy} A{rx} {ry} 0 1 1 {cx + rx} {cy} A{rx} {ry} 0 1 1 {cx - rx} {cy} Z"
    inner = f"M{cx - rx + t} {cy} A{rx - t} {ry - t} 0 1 0 {cx + rx - t} {cy} A{rx - t} {ry - t} 0 1 0 {cx - rx + t} {cy} Z"
    return outer + " " + inner


def clear_lens(ink, d, tint="#BFE3FF", strength=0.22):
    g = ink.linear([(0, tint, strength), (1, tint, strength * 0.4)], 0, 0, 1, 1)
    ink.path(d, fill=g)


def glint(ink, cx, cy, r):
    ink.path(f"M{cx - r * 0.6} {cy - r * 0.2} L{cx - r * 0.2} {cy - r * 0.6}", stroke="#FFFFFF", width=3, opacity=0.7)


def dark_lens(ink, d, colour="#1E2A33"):
    g = ink.linear([(0, colour, 0.92), (1, "#4A5A66", 0.85)], 0, 0, 0, 1)
    ink.path(d, fill=g)


def temples(layer, y=192, x_in=(122, 238)):
    layer.path(f"M{x_in[0]} {y} L98 {y - 4}", stroke=LINE, width=4.2)
    layer.path(f"M{x_in[1]} {y} L262 {y - 4}", stroke=LINE, width=4.2)


def round_frames(name, r=24, t=4, lens="clear"):
    p = Piece(name)
    m, ink = p(None, "main"), p(None, "ink")
    for cx, cy in EYES:
        d = f"M{cx - r} {cy} A{r} {r} 0 1 1 {cx + r} {cy} A{r} {r} 0 1 1 {cx - r} {cy} Z"
        clear_lens(ink, d) if lens == "clear" else dark_lens(ink, d)
        glint(ink, cx, cy, r)
        m.path(_ring(cx, cy, r, r, t), fill=SOFT, stroke=LINE, width=1.4, extra=' fill-rule="evenodd"')
    m.path(f"M{EYES[0][0] + r - 2} 190 Q180 180 {EYES[1][0] - r + 2} 190", stroke=SOFT, width=4)
    temples(m, 192, (EYES[0][0] - r, EYES[1][0] + r))
    return p


def reading():
    p = Piece("glasses-reading")
    m, ink = p(None, "main"), p(None, "ink")
    for cx, cy in EYES:
        d = f"M{cx - 24} {cy - 14} C{cx - 24} {cy - 20} {cx + 24} {cy - 20} {cx + 24} {cy - 14} L{cx + 22} {cy + 12} C{cx + 20} {cy + 20} {cx - 20} {cy + 20} {cx - 22} {cy + 12} Z"
        clear_lens(ink, d)
        glint(ink, cx, cy, 20)
        m.path(d, stroke=LINE, width=6.4)
        m.path(d, stroke=SOFT, width=3.6)
    m.path("M174 188 Q180 182 186 188", stroke=SOFT, width=3.6)
    temples(m, 186, (126, 234))
    return p


def aviator():
    """Teardrops, drooping toward the outside; drawn left and mirrored."""
    p = Piece("glasses-aviator")
    m, ink = p(None, "main"), p(None, "ink")
    cx, cy = EYES[0]
    d = (f"M{cx + 24} {cy - 14} C{cx + 10} {cy - 20} {cx - 14} {cy - 20} {cx - 26} {cy - 14} "
         f"C{cx - 30} {cy + 6} {cx - 14} {cy + 26} {cx} {cy + 26} C{cx + 14} {cy + 26} {cx + 26} {cy + 8} {cx + 24} {cy - 14} Z")
    for dd, (ex, ey) in ((d, EYES[0]), (mirror_d(d), EYES[1])):
        dark_lens(ink, dd, "#3E5446")
        glint(ink, ex, ey, 20)
        m.path(dd, stroke=LINE, width=4.6)
        m.path(dd, stroke=SOFT, width=2.6)
    m.path("M172 182 Q180 176 188 182", stroke=SOFT, width=2.6)
    m.path("M172 182 Q180 176 188 182", stroke=LINE, width=0.8, opacity=0.6)
    temples(m, 184, (124, 236))
    return p


def wayfarer():
    p = Piece("glasses-wayfarer")
    m, ink = p(None, "main"), p(None, "ink")
    for cx, cy in EYES:
        o = 1 if cx > 180 else -1
        d = (f"M{cx - 26 * o} {cy - 16} L{cx + 28 * o} {cy - 20} L{cx + 24 * o} {cy + 10} "
             f"C{cx + 20 * o} {cy + 20} {cx - 18 * o} {cy + 20} {cx - 22 * o} {cy + 10} Z")
        dark_lens(ink, d)
        glint(ink, cx, cy, 20)
        m.path(d, stroke=LINE, width=9)
        m.path(d, stroke=SOFT, width=6)
    m.path("M172 182 L188 182", stroke=SOFT, width=6)
    temples(m, 180, (122, 238))
    return p


def cateye():
    p = Piece("glasses-cateye")
    m, ink = p(None, "main"), p(None, "ink")
    for cx, cy in EYES:
        o = 1 if cx > 180 else -1
        d = (f"M{cx - 22 * o} {cy - 12} C{cx - 8 * o} {cy - 18} {cx + 18 * o} {cy - 22} {cx + 32 * o} {cy - 26} "
             f"C{cx + 28 * o} {cy - 6} {cx + 22 * o} {cy + 16} {cx} {cy + 18} C{cx - 18 * o} {cy + 18} {cx - 24 * o} {cy + 4} {cx - 22 * o} {cy - 12} Z")
        clear_lens(ink, d)
        glint(ink, cx, cy, 20)
        m.path(d, stroke=LINE, width=8)
        m.path(d, stroke=SOFT, width=5)
    m.path("M174 186 Q180 182 186 186", stroke=SOFT, width=4)
    temples(m, 180, (124, 236))
    return p


def oversized():
    p = round_frames("glasses-oversized", r=30, t=6)
    return p


def round_glasses():
    return round_frames("glasses-round", r=21, t=3)


def _shape_frames(name, shape_d_fn, lens_tint):
    p = Piece(name)
    m, ink = p(None, "main"), p(None, "ink")
    for cx, cy in EYES:
        d = shape_d_fn(cx, cy)
        clear_lens(ink, d, lens_tint, 0.5)
        glint(ink, cx, cy, 18)
        m.path(d, stroke=LINE, width=8)
        m.path(d, stroke=SOFT, width=5)
    m.path("M172 188 Q180 182 188 188", stroke=SOFT, width=4)
    temples(m, 186, (124, 236))
    return p


def party_star():
    from tops import _star
    return _shape_frames("glasses-party-star", lambda cx, cy: _star(cx, cy + 2, 32, 15), "#FF9AD5")


def party_heart():
    def heart(cx, cy):
        return (f"M{cx} {cy + 24} C{cx - 30} {cy + 4} {cx - 32} {cy - 22} {cx - 14} {cy - 24} "
                f"C{cx - 6} {cy - 25} {cx} {cy - 18} {cx} {cy - 12} C{cx} {cy - 18} {cx + 6} {cy - 25} {cx + 14} {cy - 24} "
                f"C{cx + 32} {cy - 22} {cx + 30} {cy + 4} {cx} {cy + 24} Z")
    return _shape_frames("glasses-party-heart", heart, "#FF5C7A")


def monocle():
    p = Piece("glasses-monocle")
    m, ink = p(None, "main"), p(None, "ink")
    cx, cy = EYES[1]
    r = 25
    d = f"M{cx - r} {cy} A{r} {r} 0 1 1 {cx + r} {cy} A{r} {r} 0 1 1 {cx - r} {cy} Z"
    clear_lens(ink, d)
    glint(ink, cx, cy, r)
    m.path(_ring(cx, cy, r, r, 4), fill=SOFT, stroke=LINE, width=1.4, extra=' fill-rule="evenodd"')
    # A chain down to the waistcoat pocket.
    ink.path(f"M{cx + 18} {cy + 18} C{cx + 34} {cy + 70} {cx + 20} {cy + 120} {cx + 6} {cy + 150}",
             stroke="#C8A64E", width=2.2)
    return p


def goggles():
    p = Piece("glasses-goggles")
    m, t, ink = p(None, "main"), p(None, "trim"), p(None, "ink")
    t.path("M96 186 C120 180 240 180 264 186 L264 204 C240 198 120 198 96 204 Z", fill=SOFT, stroke=LINE, width=2)
    frame = "M118 178 C130 160 230 160 242 178 C250 200 242 222 222 224 C206 226 196 214 180 214 C164 214 154 226 138 224 C118 222 110 200 118 178 Z"
    volume(m, frame)
    lens = "M128 182 C138 170 222 170 232 182 C238 198 232 212 220 214 C206 216 196 204 180 204 C164 204 154 216 140 214 C128 212 122 198 128 182 Z"
    g = ink.linear([(0, "#FF9A3C", 0.85), (0.5, "#C24CC8", 0.85), (1, "#3A6AD9", 0.85)], 0, 0, 1, 1)
    ink.path(lens, fill=g)
    ink.path("M140 184 C150 178 166 176 176 178", stroke="#FFFFFF", width=4, opacity=0.6)
    return p


DESIGNS = {
    "glasses-reading": reading,
    "glasses-round": round_glasses,
    "glasses-aviator": aviator,
    "glasses-wayfarer": wayfarer,
    "glasses-cateye": cateye,
    "glasses-oversized": oversized,
    "glasses-goggles": goggles,
    "glasses-party-star": party_star,
    "glasses-party-heart": party_heart,
    "glasses-monocle": monocle,
}
