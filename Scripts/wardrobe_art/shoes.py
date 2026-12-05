"""Shoes (`shoes` slot). Parts `left` / `right`, each riding its leg.

Drawn round the right foot (ankle at the right leg's ankle point, toes out to
the right) and mirrored for the left.
"""

from __future__ import annotations

from kit import (LINE, SHADE, SOFT, LIT, Piece, mirror_layer_body, side_point, volume)

AX, AY = side_point("ankle", "right")


def foot_box(dx=0, dy=0, toe=46, height=0):
    """A shoe's outline: heel at the ankle, toe out to the right."""
    x, y = AX + dx, AY + dy
    return (f"M{x - 15} {y + 4 - height} C{x - 19} {y + 26} {x + 6} {y + 34} {x + 30} {y + 33} "
            f"C{x + toe} {y + 32} {x + toe + 4} {y + 16} {x + toe - 10} {y + 10} "
            f"C{x + 26} {y + 4} {x + 16} {y - 4 - height} {x + 8} {y - 6 - height} "
            f"C{x - 2} {y - 10 - height} {x - 13} {y - 6 - height} {x - 15} {y + 4 - height} Z")


def sole(layer, colour="#F4F2EC", thick=5, toe=46, heel_h=0, stroke="#8C8A86"):
    x, y = AX, AY
    d = (f"M{x - 18} {y + 26} C{x - 18} {y + 33} {x + 6} {y + 37 + thick} {x + 30} {y + 36 + thick} "
         f"C{x + toe + 2} {y + 35 + thick} {x + toe + 6} {y + 28} {x + toe + 4} {y + 24} "
         f"C{x + toe - 4} {y + 30} {x + 20} {y + 34} {x - 2} {y + 32} C{x - 10} {y + 31} {x - 16} {y + 28} {x - 18} {y + 26} Z")
    layer.path(d, fill=colour, stroke=stroke, width=1.8)


def finish(p: Piece):
    for (part, ch), layer in list(p.layers.items()):
        if part == "right":
            left = p("left", ch)
            left.defs = list(layer.defs)
            left.body = list(layer.body)
            mirror_layer_body(left)
    return p


def sneakers(high=False):
    p = Piece("shoes-hightops" if high else "shoes-sneakers")
    h = 22 if high else 0
    volume(p("right", "main"), foot_box(height=h))
    x, y = AX, AY
    # The toe cap and the side flash in the trim colour.
    volume(p("right", "trim"), f"M{x + 26} {y + 14} C{x + 40} {y + 12} {x + 48} {y + 22} {x + 44} {y + 30} C{x + 38} {y + 32} {x + 30} {y + 32} {x + 26} {y + 30} C{x + 22} {y + 24} {x + 22} {y + 16} {x + 26} {y + 14} Z")
    volume(p("right", "trim"), f"M{x - 8} {y + 18} C{x + 4} {y + 12} {x + 14} {y + 14} {x + 20} {y + 22} C{x + 10} {y + 22} {x} {y + 22} {x - 8} {y + 24} Z")
    ink = p("right", "ink")
    sole(ink)
    for k in range(3 + (2 if high else 0)):
        yy = y + 6 - k * 6
        ink.path(f"M{x + 6 + k * 3} {yy} L{x + 18 + k * 3} {yy + 2}", stroke="#F6F4EE", width=2.6)
    if high:
        ink.ellipse(x - 6, y - 4, 7, 7, fill="#F6F4EE", stroke="#8C8A86", width=1.4)
    return finish(p)


def flats():
    p = Piece("shoes-flats")
    x, y = AX, AY
    d = (f"M{x - 15} {y + 14} C{x - 19} {y + 28} {x + 6} {y + 34} {x + 30} {y + 33} "
         f"C{x + 46} {y + 32} {x + 50} {y + 18} {x + 36} {y + 14} C{x + 20} {y + 20} {x} {y + 20} {x - 15} {y + 14} Z")
    volume(p("right", "main"), d)
    p("right", "trim").path(f"M{x + 26} {y + 18} C{x + 30} {y + 12} {x + 36} {y + 12} {x + 38} {y + 18} C{x + 34} {y + 22} {x + 30} {y + 22} {x + 26} {y + 18} Z",
                           fill=SOFT, stroke=LINE, width=1.6)
    sole(p("right", "ink"), "#6E5A50", 2, stroke="#4A3A30")
    return finish(p)


def oxfords():
    p = Piece("shoes-oxfords")
    volume(p("right", "main"), foot_box(height=4))
    x, y = AX, AY
    m = p("right", "main")
    m.path(f"M{x + 22} {y + 12} C{x + 26} {y + 22} {x + 30} {y + 30} {x + 32} {y + 33}", stroke=SHADE, width=2)
    ink = p("right", "ink")
    sole(ink, "#2A2420", 4, stroke="#000000")
    ink.gloss(x + 34, y + 20, 8, 4, 0.7)
    for k in range(3):
        ink.path(f"M{x + 4 + k * 4} {y + 4 - k * 4} L{x + 14 + k * 4} {y + 6 - k * 4}", stroke="#2A2420", width=1.8)
    return finish(p)


def boots(kind="boots"):
    p = Piece(f"shoes-{kind}")
    h = 46 if kind == "rainboots" else 30
    volume(p("right", "main"), foot_box(height=h, toe=48))
    x, y = AX, AY
    if kind == "rainboots":
        p("right", "trim").path(f"M{x - 15} {y - 40} C{x - 4} {y - 46} {x + 4} {y - 46} {x + 10} {y - 52} L{x + 10} {y - 44} C{x + 2} {y - 38} {x - 6} {y - 34} {x - 15} {y - 32} Z",
                                fill=SOFT, stroke=LINE, width=1.6)
        ink = p("right", "ink")
        sole(ink, "#2E2A2C", 4, toe=48, stroke="#000000")
        ink.gloss(x - 2, y - 10, 4, 16, 0.6)
    else:
        ink = p("right", "ink")
        sole(ink, "#3A2E26", 5, toe=48, stroke="#1E1612")
        for k in range(4):
            yy = y + 2 - k * 7
            ink.path(f"M{x + 2} {yy} L{x + 14} {yy + 2}", stroke="#E9DCC6", width=2)
        p("right", "main").path(f"M{x - 15} {y - 18} C{x - 4} {y - 22} {x + 4} {y - 24} {x + 12} {y - 30}", stroke=SHADE, width=2)
    return finish(p)


def heels():
    p = Piece("shoes-heels")
    x, y = AX, AY
    d = (f"M{x - 12} {y + 4} C{x - 16} {y + 16} {x - 6} {y + 22} {x + 8} {y + 24} "
         f"C{x + 24} {y + 26} {x + 40} {y + 34} {x + 50} {y + 32} C{x + 56} {y + 28} {x + 50} {y + 18} {x + 38} {y + 16} "
         f"C{x + 28} {y + 18} {x + 18} {y + 14} {x + 8} {y + 6} C{x} {y} {x - 8} {y} {x - 12} {y + 4} Z")
    volume(p("right", "main"), d)
    ink = p("right", "ink")
    ink.path(f"M{x - 12} {y + 18} L{x - 4} {y + 20} L{x - 6} {y + 36} L{x - 11} {y + 36} Z", fill="#2A2630")
    ink.gloss(x + 36, y + 24, 8, 3, 0.7)
    p("right", "trim").path(f"M{x - 13} {y + 2} C{x - 4} {y - 2} {x + 4} {y - 2} {x + 10} {y + 4} L{x + 8} {y + 8} C{x + 2} {y + 3} {x - 6} {y + 3} {x - 12} {y + 7} Z",
                            fill=SOFT, stroke=LINE, width=1.4)
    return finish(p)


def slippers():
    p = Piece("shoes-slippers")
    x, y = AX, AY
    d = (f"M{x - 18} {y + 10} C{x - 24} {y + 30} {x + 6} {y + 38} {x + 32} {y + 37} "
         f"C{x + 52} {y + 36} {x + 58} {y + 18} {x + 42} {y + 8} C{x + 26} {y} {x + 8} {y - 2} {x - 6} {y} "
         f"C{x - 12} {y + 2} {x - 16} {y + 6} {x - 18} {y + 10} Z")
    volume(p("right", "main"), d)
    # A fluffy cuff in the trim colour, and two little ears on the toe.
    cuff = (f"M{x - 18} {y + 8} C{x - 14} {y - 4} {x + 6} {y - 8} {x + 20} {y - 2} C{x + 24} {y + 4} {x + 20} {y + 10} {x + 12} {y + 10} "
            f"C{x} {y + 12} {x - 12} {y + 16} {x - 18} {y + 8} Z")
    volume(p("right", "trim"), cuff)
    for ex in (30, 42):
        volume(p("right", "main"), f"M{x + ex - 6} {y + 10} C{x + ex - 8} {y - 6} {x + ex + 4} {y - 8} {x + ex + 6} {y + 6} Z")
    ink = p("right", "ink")
    ink.ellipse(x + 44, y + 22, 2.6, 2.6, fill="#2A2630")
    ink.ellipse(x + 52, y + 26, 3.2, 2.4, fill="#E88A9A")
    return finish(p)


DESIGNS = {
    "shoes-sneakers": sneakers,
    "shoes-flats": flats,
    "shoes-slippers": slippers,
    "shoes-oxfords": oxfords,
    "shoes-boots": lambda: boots("boots"),
    "shoes-rainboots": lambda: boots("rainboots"),
    "shoes-heels": heels,
    "shoes-hightops": lambda: sneakers(True),
}
