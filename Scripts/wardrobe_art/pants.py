"""Pants (`pants` slot). Parts:

    hips             on the body, over the fur, under the top
    leg-left/right   on each leg (turns at the hip), under the shoe

Legs are drawn for the right leg and mirrored, so both match.
"""

from __future__ import annotations

from kit import (LINE, SHADE, SOFT, Piece, along, clip_poly, hull_points, mirror_d,
                 mirror_layer_body, poly_d, side_point, symmetric, volume)

HIPS_LEFT = "M180 414 C150 414 128 412 113 408 C110 426 111 444 118 458 C128 472 152 478 180 480"
SKIRT_LEFT = "M180 414 C150 414 128 412 113 408 C106 440 96 488 88 518 C118 532 150 536 180 536"


def waistband(layer, channel_layer=None, depth=14, loops=True):
    d = "M113 408 C130 412 150 414 180 414 C210 414 230 412 247 408 L248 422 C230 427 210 428 180 428 C150 428 130 427 112 422 Z"
    volume(channel_layer or layer, d)
    if loops:
        for x in (132, 228):
            layer.path(f"M{x} 410 L{x} 428", stroke=SHADE, width=3)


def hips(p: Piece, left=HIPS_LEFT, fly=True):
    d = symmetric(left)
    volume(p("hips", "main"), d, light=(0.25, 0), dark=(0.8, 1))
    if fly:
        p("hips", "main").path("M180 430 C181 450 182 466 178 480", stroke=SHADE, width=2.4)
    return d


def leg(p: Piece, length="long", loose=5, cuff_channel=None, cuff=0.0, stripe_channel=None):
    """The right pant leg; mirrored into the left at the end of the design."""
    hip, ank = side_point("hip", "right"), side_point("ankle", "right")
    thigh = (hip[0] + 5, hip[1] + 30)
    pts = hull_points([(hip, 23 + loose), (thigh, 24 + loose), (ank, 13 + loose)])
    if length == "short":
        at, u = along(thigh, ank, 0.28)
        pts = clip_poly(pts, at, (-u[0], -u[1]))
    else:
        at, u = along(thigh, ank, 0.96)
        pts = clip_poly(pts, at, (-u[0], -u[1]))
    layer = p("leg-right", "main")
    volume(layer, poly_d(pts), light=(0.1, 0), dark=(1, 0.3))
    # A crease where the thigh meets the hip.
    layer.path(f"M{hip[0] - 18} {hip[1] + 24} C{hip[0] - 10} {hip[1] + 30} {hip[0]} {hip[1] + 32} {hip[0] + 6} {hip[1] + 30}",
               stroke=SHADE, width=2.2)
    if cuff:
        end = 0.28 if length == "short" else 0.96
        c0, u2 = along(thigh, ank, end - cuff)
        band = clip_poly(pts, c0, u2)
        volume(p("leg-right", cuff_channel or "main"), poly_d(band), light=(0.1, 0), dark=(1, 0.3))
    if stripe_channel:
        # A stripe down the outer seam.
        top = (hip[0] + 24, hip[1] + 4)
        bot = (ank[0] + 16, ank[1] - 4)
        d = (f"M{top[0] - 3} {top[1]} L{top[0] + 3} {top[1] + 2} L{bot[0] + 1} {bot[1]} L{bot[0] - 5} {bot[1]} Z")
        p("leg-right", stripe_channel).path(d, fill=SOFT, stroke=LINE, width=1.6)
    return pts, thigh, ank


def finish(p: Piece):
    """Mirror the right leg's layers into the left."""
    for (part, ch), layer in list(p.layers.items()):
        if part == "leg-right":
            left = p("leg-left", ch)
            left.defs = list(layer.defs)
            left.body = list(layer.body)
            mirror_layer_body(left)
    return p


# ------------------------------------------------------------------ designs

def jeans():
    p = Piece("pants-jeans")
    hips(p)
    waistband(p("hips", "main"))
    ink = p("hips", "ink")
    for d in ("M124 432 C140 440 150 440 160 432", "M236 432 C220 440 210 440 200 432"):
        ink.path(d, stroke="#E2B04A", width=1.6)
    ink.path("M184 430 C186 450 186 466 182 478", stroke="#E2B04A", width=1.4)
    ink.ellipse(180, 421, 3.4, 3.4, fill="#C9A24A")
    leg(p, "long", cuff=0.08)
    _, thigh, ank = None, None, None
    p("leg-right", "ink").path("M228 470 C230 500 228 520 222 540", stroke="#E2B04A", width=1.4, opacity=0.9)
    return finish(p)


def shorts():
    p = Piece("pants-shorts")
    hips(p)
    waistband(p("hips", "main"))
    leg(p, "short", loose=7, cuff=0.08)
    p("hips", "main").path("M132 444 C140 452 150 454 160 452", stroke=SHADE, width=2.2)
    p("hips", "main").path(mirror_d("M132 444 C140 452 150 454 160 452"), stroke=SHADE, width=2.2)
    return finish(p)


def sweats():
    p = Piece("pants-sweats")
    hips(p, fly=False)
    waistband(p("hips", "main"), p("hips", "trim"), loops=False)
    ink = p("hips", "ink")
    for x, dx in ((174, -6), (186, 6)):
        ink.path(f"M{x} 422 C{x + dx * 0.4} 432 {x + dx} 440 {x + dx * 1.2} 448", stroke="#F2F0EA", width=2.6)
    leg(p, "long", loose=7, cuff_channel="trim", cuff=0.12, stripe_channel="trim")
    return finish(p)


def trousers(kind="trousers"):
    p = Piece(f"pants-{kind}")
    hips(p)
    waistband(p("hips", "main"))
    stripe = "trim" if kind == "tuxedo" else None
    pts, thigh, ank = leg(p, "long", loose=6, stripe_channel=stripe)
    # The front crease.
    p("leg-right", "main").path(f"M{thigh[0] - 2} {thigh[1] - 10} L{ank[0] - 3} {ank[1] - 4}", stroke=SHADE, width=2)
    if kind == "suit-classic":
        p("hips", "ink").path("M168 412 L192 412 L192 430 L168 430 Z", fill="none", stroke="#C9A24A", width=2.4)
    return finish(p)


def skirt():
    p = Piece("pants-skirt")
    d = hips(p, SKIRT_LEFT, fly=False)
    waistband(p("hips", "main"), p("hips", "trim"), loops=False)
    m = p("hips", "main")
    for x0, x1 in ((150, 132), (166, 160), (194, 200), (210, 228)):
        m.path(f"M{x0} 430 L{x1} 528", stroke=SHADE, width=2.2)
    return p


def overalls():
    """Dungarees: a bib up to the chest and straps over the shoulders, all on
    the body — a top worn over them hides the bib, as it would."""
    p = Piece("pants-overalls")
    hips(p, fly=False)
    bib = "M146 346 L214 346 L216 414 C200 416 160 416 144 414 Z"
    volume(p("hips", "main"), bib)
    pk = "M160 364 L200 364 L198 392 C190 396 170 396 162 392 Z"
    volume(p("hips", "main"), pk)
    strap = "M146 346 L154 346 L148 300 L136 304 Z"
    for dd in (strap, mirror_d(strap)):
        volume(p("hips", "main"), dd)
    ink = p("hips", "ink")
    for x in (151, 209):
        ink.path(f"M{x - 7} 340 L{x + 7} 340 L{x + 7} 354 L{x - 7} 354 Z", fill="#D8B45A", stroke="#8A6A22", width=1.6)
    ink.path("M164 366 L196 366", stroke="#E2B04A", width=1.4)
    leg(p, "long", loose=7, cuff=0.1)
    return finish(p)


DESIGNS = {
    "pants-jeans": jeans,
    "pants-shorts": shorts,
    "pants-sweats": sweats,
    "pants-trousers": lambda: trousers("trousers"),
    "pants-skirt": skirt,
    "pants-overalls": overalls,
    "pants-tuxedo": lambda: trousers("tuxedo"),
    "pants-suit-classic": lambda: trousers("suit-classic"),
}
