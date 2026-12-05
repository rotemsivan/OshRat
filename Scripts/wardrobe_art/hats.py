"""Hats (`hat` slot). One part, in the head group, so it tilts with the head.

The skull's crown is at (180, 104); the ears stand at (116, 116) and
(244, 116), r 46, behind the head, so a hat sits between them and covers
their inner edges as a real one would. Each hat casts a soft shadow onto the
forehead (ink, under the hat itself).
"""

from __future__ import annotations

import math

from kit import (DEEP, LINE, LINE_W, LIT, MID, SHADE, SOFT, Piece, mirror_d, poly_d, symmetric, volume)


def brow_shadow(layer, y=150, rx=70, ry=12, strength=0.28):
    layer.shadow(180, y, rx, ry, strength)


def dome(layer, top=78, base=146, half=64, light=(0.25, 0.0)):
    d = symmetric(f"M180 {top} C{180 - half * 0.7} {top} {180 - half} {top + (base - top) * 0.45} {180 - half} {base} "
                  f"C{180 - half * 0.6} {base + 6} {180 - half * 0.3} {base + 8} 180 {base + 8}")
    volume(layer, d, light=light, dark=(0.9, 1))
    return d


def _shadow_layer(p, y=152, rx=70, ry=12, s=0.26):
    """The brim's shadow on the forehead: drawn first, in its own part so it
    sits under the hat but over the face."""
    brow_shadow(p("shadow", "ink"), y, rx, ry, s)


def cap():
    p = Piece("hat-cap")
    _shadow_layer(p, 158)
    m = p(None, "main")
    dome(m, 74, 140, 66)
    for d in ("M180 76 C176 100 176 124 180 146", "M180 76 C150 86 134 110 128 142", "M180 76 C210 86 226 110 232 142"):
        m.path(d, stroke=SHADE, width=2.2)
    # The peak, seen from the front: a flattened arc over the brow.
    peak = "M110 146 C130 134 230 134 250 146 C254 156 240 166 180 166 C120 166 106 156 110 146 Z"
    volume(p(None, "trim"), peak, light=(0.3, 0), dark=(0.7, 1))
    p(None, "trim").path("M118 150 C150 142 210 142 242 150", stroke=SHADE, width=2)
    p(None, "main").ellipse(180, 74, 7, 4.5, fill=SOFT, stroke=LINE, width=2)
    return p


def beanie():
    p = Piece("hat-beanie")
    _shadow_layer(p, 152, 74, 10)
    m = p(None, "main")
    d = symmetric("M180 76 C140 76 108 98 104 140 C130 144 156 146 180 146")
    volume(m, d)
    for x in range(118, 246, 12):
        m.path(f"M{x} {108 if 140 < x < 220 else 116} L{x + (x - 180) * 0.12} 138", stroke=SHADE, width=1.8, opacity=0.8)
    cuff = "M102 130 C130 138 230 138 258 130 L258 156 C230 164 130 164 102 156 Z"
    volume(p(None, "trim"), cuff, light=(0.3, 0), dark=(0.7, 1))
    for x in range(108, 256, 8):
        p(None, "trim").path(f"M{x} {134 + abs(x - 180) * 0.02} L{x} {158 - abs(x - 180) * 0.02}", stroke=SHADE, width=1.6)
    pom = "M180 46 C196 46 206 56 206 68 C206 82 194 90 180 90 C166 90 154 82 154 68 C154 56 164 46 180 46 Z"
    volume(p(None, "trim"), pom)
    for a in range(0, 360, 40):
        x = 180 + 16 * math.cos(math.radians(a))
        y = 68 + 14 * math.sin(math.radians(a))
        p(None, "trim").path(f"M{180 + 6 * math.cos(math.radians(a)):.1f} {68 + 5 * math.sin(math.radians(a)):.1f} L{x:.1f} {y:.1f}", stroke=SHADE, width=1.4)
    return p


def propeller():
    p = Piece("hat-propeller")
    _shadow_layer(p, 148, 64, 10)
    m, t = p(None, "main"), p(None, "trim")
    dome(m, 84, 138, 62)
    # Alternate panels in the trim colour.
    for d in ("M180 84 C166 96 160 116 160 146 L200 146 C200 116 194 96 180 84 Z",):
        volume(t, d)
    for d in ("M118 138 C120 112 140 92 162 86 C150 102 144 120 142 144 Z",):
        volume(t, d)
        volume(t, mirror_d(d))
    ink = p(None, "ink")
    ink.path("M178 62 L182 62 L182 86 L178 86 Z", fill="#8C8A86")
    for d, c in (("M180 62 C160 50 128 52 124 60 C130 68 160 68 180 62 Z", "#E6463F"),
                 ("M180 62 C200 50 232 52 236 60 C230 68 200 68 180 62 Z", "#F2C94C")):
        ink.path(d, fill=c, stroke="#3A3440", width=2)
    ink.ellipse(180, 62, 6, 5, fill="#3A9AD9", stroke="#3A3440", width=1.6)
    return p


def bucket():
    p = Piece("hat-bucket")
    _shadow_layer(p, 156, 80, 12)
    m = p(None, "main")
    d = symmetric("M180 84 C150 84 126 92 122 112 C120 124 120 132 118 140 C150 146 170 146 180 146")
    volume(m, d)
    brim = "M96 140 C120 128 240 128 264 140 C272 152 268 164 254 168 C220 160 140 160 106 168 C92 164 88 152 96 140 Z"
    volume(m, brim, light=(0.3, 0), dark=(0.7, 1))
    for y in (150, 157):
        m.path(f"M104 {y + 4} C140 {y - 6} 220 {y - 6} 256 {y + 4}", stroke=SHADE, width=1.4, opacity=0.8)
    band = "M120 128 C150 134 210 134 240 128 L240 140 C210 146 150 146 120 140 Z"
    volume(p(None, "trim"), band)
    return p


def beret():
    p = Piece("hat-beret")
    _shadow_layer(p, 146, 62, 9, 0.22)
    m = p(None, "main")
    d = ("M104 128 C96 106 120 82 170 78 C220 74 266 90 268 112 C270 128 250 138 220 140 "
         "C190 142 150 142 124 140 C112 138 106 134 104 128 Z")
    volume(m, d)
    m.path("M114 130 C150 138 220 136 256 122", stroke=SHADE, width=2)
    m.path("M176 78 L182 64", stroke=LINE, width=4)
    return p


def fedora(kind="fedora"):
    p = Piece(f"hat-{kind}")
    _shadow_layer(p, 156, 84, 12)
    m = p(None, "main")
    if kind == "classic":
        crown = symmetric("M180 70 C150 70 132 84 130 108 C128 124 128 134 128 142 C156 146 170 146 180 146")
    else:
        crown = symmetric("M180 84 C172 70 150 66 136 76 C130 96 130 122 130 142 C156 146 170 146 180 146")
    volume(m, crown)
    if kind != "classic":
        m.path("M180 86 C178 100 178 112 180 122", stroke=SHADE, width=2.6)
    brim = ("M86 146 C110 134 250 134 274 146 C282 154 274 162 256 160 C220 154 140 154 104 160 "
            "C86 162 78 154 86 146 Z")
    if kind == "cowboy":
        brim = ("M76 120 C88 140 130 140 180 140 C230 140 272 140 284 120 C292 138 280 162 252 164 "
                "C220 158 140 158 108 164 C80 162 68 138 76 120 Z")
    volume(m, brim, light=(0.3, 0), dark=(0.7, 1))
    band = "M130 126 C156 132 204 132 230 126 L230 142 C204 148 156 148 130 142 Z"
    volume(p(None, "trim"), band)
    if kind == "classic":
        p(None, "ink").path("M140 126 L148 126 L152 142 L144 142 Z", fill="#F2C94C", opacity=0.9)
    return p


def cowboy():
    p = fedora("cowboy")
    return p


def graduation():
    p = Piece("hat-graduation")
    _shadow_layer(p, 150, 64, 10)
    m = p(None, "main")
    cap_d = "M124 112 C124 132 124 140 126 148 C160 154 200 154 234 148 C236 140 236 132 236 112 Z"
    volume(m, cap_d)
    board = "M180 62 L284 96 L180 126 L76 96 Z"
    volume(m, board, light=(0.2, 0), dark=(0.8, 1))
    t = p(None, "trim")
    t.ellipse(180, 94, 6, 4, fill=SOFT, stroke=LINE, width=1.6)
    t.path("M180 94 C220 98 250 104 262 110 L262 150", stroke=SOFT, width=3)
    t.path("M256 146 L268 146 L270 170 L254 170 Z", fill=SOFT, stroke=LINE, width=1.6)
    return p


def tophat():
    p = Piece("hat-tophat")
    _shadow_layer(p, 152, 76, 11)
    m = p(None, "main")
    body = "M128 30 C150 24 210 24 232 30 L226 140 C200 146 160 146 134 140 Z"
    volume(m, body)
    m.ellipse(180, 30, 52, 9, fill=SOFT, stroke=LINE, width=LINE_W)
    brim = "M92 144 C110 132 250 132 268 144 C274 154 262 160 244 158 C210 152 150 152 116 158 C98 160 86 154 92 144 Z"
    volume(m, brim, light=(0.3, 0), dark=(0.7, 1))
    band = "M132 112 C160 118 200 118 228 112 L227 132 C200 138 160 138 133 132 Z"
    volume(p(None, "trim"), band)
    p(None, "ink").gloss(150, 70, 6, 34, 0.35)
    return p


def crown():
    p = Piece("hat-crown")
    _shadow_layer(p, 146, 60, 9, 0.2)
    ink = p(None, "ink")
    d = "M122 140 L118 80 L146 108 L162 66 L180 100 L198 66 L214 108 L242 80 L238 140 C210 146 150 146 122 140 Z"
    g = ink.linear([(0, "#FFE58A"), (0.5, "#F2C94C"), (1, "#C8962A")], 0, 0, 1, 1)
    ink.path(d, fill=g, stroke="#8A6A1E", width=LINE_W)
    ink.path("M122 124 C150 130 210 130 238 124", stroke="#8A6A1E", width=2)
    for (x, y), c in (((180, 116), "#E6463F"), ((146, 122), "#3A9AD9"), ((214, 122), "#3E9D5F")):
        ink.ellipse(x, y, 6, 6, fill=c, stroke="#5A3A10", width=1.4)
        ink.ellipse(x - 2, y - 2, 2, 2, fill="#FFFFFF", opacity=0.8)
    for x, y in ((118, 80), (162, 66), (198, 66), (242, 80)):
        ink.ellipse(x, y, 5, 5, fill="#FFF3C4", stroke="#8A6A1E", width=1.4)
    return p


def headphones():
    p = Piece("hat-headphones")
    m, t = p(None, "main"), p(None, "trim")
    band = "M96 180 C92 110 130 82 180 82 C230 82 268 110 264 180 L252 180 C254 120 224 96 180 96 C136 96 106 120 108 180 Z"
    volume(m, band)
    for cx in (98, 262):
        cup = f"M{cx - 16} 172 C{cx - 18} 160 {cx + 18} 160 {cx + 16} 172 L{cx + 16} 214 C{cx + 18} 226 {cx - 18} 226 {cx - 16} 214 Z"
        volume(m, cup)
        inner = cx + (10 if cx < 180 else -10)
        volume(t, f"M{inner - 6} 170 L{inner + 6} 170 L{inner + 6} 216 L{inner - 6} 216 Z")
    return p


def party():
    p = Piece("hat-party")
    m, t = p(None, "main"), p(None, "trim")
    cone = "M180 20 L226 136 C200 144 160 144 134 136 Z"
    volume(m, cone)
    for y0 in (52, 88, 120):
        w0 = (y0 - 20) * 46 / 116
        w1 = (y0 + 12 - 20) * 46 / 116
        t.path(f"M{180 - w0} {y0} L{180 + w0} {y0} L{180 + w1} {y0 + 12} L{180 - w1} {y0 + 12} Z", fill=SOFT, stroke=LINE, width=1.4)
    ink = p(None, "ink")
    for (x, y), c in (((180, 20), "#F2C94C"),):
        ink.ellipse(x, y, 11, 11, fill=c, stroke="#8A6A1E", width=1.6)
    ink.path("M134 136 L180 150 L226 136", stroke="#6A6470", width=1.4, opacity=0.6)
    return p


def chef():
    p = Piece("hat-chef")
    _shadow_layer(p, 152, 66, 10, 0.2)
    m = p(None, "main")
    puff = ("M128 120 C104 112 102 76 126 66 C130 38 166 28 182 46 C198 24 238 34 238 64 "
            "C262 70 262 112 234 120 Z")
    volume(m, puff)
    for d in ("M150 70 C150 90 152 104 156 120", "M206 70 C208 90 206 104 202 120"):
        m.path(d, stroke=SHADE, width=2)
    band = "M126 112 C150 118 210 118 234 112 L234 146 C210 152 150 152 126 146 Z"
    volume(m, band, light=(0.3, 0), dark=(0.7, 1))
    return p


def wizard():
    p = Piece("hat-wizard")
    _shadow_layer(p, 152, 80, 11)
    m, t = p(None, "main"), p(None, "trim")
    cone = "M206 0 C200 30 170 40 166 60 C160 90 140 120 132 140 C164 146 196 146 228 140 C222 100 214 60 206 0 Z"
    volume(m, cone)
    brim = "M88 144 C110 132 250 132 272 144 C278 154 266 160 246 158 C210 152 150 152 114 158 C94 160 82 154 88 144 Z"
    volume(m, brim, light=(0.3, 0), dark=(0.7, 1))
    band = "M136 126 C162 132 198 132 226 126 L227 140 C198 146 162 146 135 140 Z"
    volume(t, band)
    ink = p(None, "ink")
    from tops import _star
    for (x, y, r) in ((186, 70, 9), (172, 104, 6), (204, 104, 7), (196, 40, 5)):
        ink.path(_star(x, y, r, r * 0.45), fill="#F2C94C", stroke="#8A6A1E", width=1)
    return p


DESIGNS = {
    "hat-cap": cap,
    "hat-beanie": beanie,
    "hat-propeller": propeller,
    "hat-bucket": bucket,
    "hat-party": party,
    "hat-beret": beret,
    "hat-headphones": headphones,
    "hat-chef": chef,
    "hat-fedora": lambda: fedora("fedora"),
    "hat-cowboy": cowboy,
    "hat-graduation": graduation,
    "hat-tophat": tophat,
    "hat-wizard": wizard,
    "hat-crown": crown,
    "hat-classic": lambda: fedora("classic"),
}
