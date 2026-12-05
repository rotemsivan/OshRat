"""Tops (`outfit` slot). Parts:

    torso            on the body, over the fur and the pants' waist
    collar           over the torso: lapels, collars, a hood's rim
    upper-left/right the sleeve on the upper arm (turns at the shoulder)
    lower-left/right the sleeve on the forearm (turns at the elbow)

Sleeves are hulls of the joint circles, so a long sleeve bends at the elbow
with no gap, and a short one is the same hull cut straight across.
"""

from __future__ import annotations

from kit import (DEEP, INK_DARK, LINE, LINE_W, LIT, MID, SHADE, SOFT, Piece, along,
                 clip_poly, hull_points, mirror_d, poly_d, side_point, symmetric, volume)

NECKS = {
    "crew": "M180 310 C168 310 160 303 156 292",
    "v": "M180 350 C172 334 162 312 156 292",
    "high": "M180 300 C168 300 160 296 154 286",
    "scoop": "M180 330 C166 330 158 318 155 300",
}


def body_left(neck="crew", hem=452, flare=0, shoulder=0):
    s = shoulder
    return (NECKS[neck] + f" C{146 - s} 292 {134 - s} 296 {126 - s} 306 "
            f"C{120 - s} 314 {116 - s} 330 {115 - s} 350 "
            f"C114 380 {111 - flare} {hem - 36} {110 - flare} {hem - 6} "
            f"C{112 - flare} {hem + 4} 150 {hem + 8} 180 {hem + 8}")


def tank_left(hem=452):
    return ("M180 334 C166 334 158 320 156 300 C154 296 146 296 142 300 "
            "C140 318 130 334 119 350 "
            f"C114 380 111 {hem - 36} 110 {hem - 6} C112 {hem + 4} 150 {hem + 8} 180 {hem + 8}")


def torso(p: Piece, left_d, part="torso", channel="main"):
    d = symmetric(left_d)
    volume(p(part, channel), d, light=(0.25, 0.0), dark=(0.85, 1.0))
    return d


def folds(layer, lines, width=2.2, opacity=0.8):
    for d in lines:
        layer.path(d, stroke=SHADE, width=width, opacity=opacity)
        layer.path(mirror_d(d), stroke=SHADE, width=width, opacity=opacity)


def hem_band(p: Piece, hem, flare=0, channel="trim", depth=12):
    """A ribbed band along the hem (bombers, sweaters)."""
    y0, y1 = hem - depth + 4, hem + 8
    d = (f"M{111 - flare} {y0} C150 {y0 + 6} 210 {y0 + 6} {249 + flare} {y0} "
         f"L{250 + flare} {hem - 6} C{248 + flare} {hem + 4} 210 {y1} 180 {y1} "
         f"C150 {y1} {112 - flare} {hem + 4} {110 - flare} {hem - 6} Z")
    volume(p("torso", channel), d)
    for x in range(118, 246, 9):
        p("torso", channel).path(f"M{x} {y0 + 5} L{x} {y1 - 3}", stroke=SHADE, width=1.4, opacity=0.8)


# ------------------------------------------------------------------ sleeves

def upper_sleeve(p: Piece, side, length="short", loose=4, channel="main"):
    sh, el = side_point("shoulder", side), side_point("elbow", side)
    pts = hull_points([(sh, 18 + loose + 2), (el, 15 + loose)])
    if length == "short":
        at, u = along(sh, el, 0.55)
        pts = clip_poly(pts, at, (-u[0], -u[1]))
    elif length == "cap":
        at, u = along(sh, el, 0.3)
        pts = clip_poly(pts, at, (-u[0], -u[1]))
    d = poly_d(pts)
    layer = p(f"upper-{side}", channel)
    volume(layer, d, light=(0.0, 0.0), dark=(1.0, 0.3))
    if length == "short":
        # The hem's turn-up: a line just above the cut.
        at2, u = along(sh, el, 0.47)
        n = (-u[1], u[0])
        w = 22
        layer.path(f"M{at2[0] - n[0] * w} {at2[1] - n[1] * w} L{at2[0] + n[0] * w} {at2[1] + n[1] * w}",
                   stroke=SHADE, width=2.4)
    return pts


def lower_sleeve(p: Piece, side, loose=4, cuff_channel="main", end=0.86, cuff=0.16, channel="main"):
    el, wr = side_point("elbow", side), side_point("wrist", side)
    full = hull_points([(el, 15 + loose), (wr, 12 + loose + 1)])
    at, u = along(el, wr, end)
    pts = clip_poly(full, at, (-u[0], -u[1]))
    volume(p(f"lower-{side}", channel), poly_d(pts), light=(0.0, 0.0), dark=(1.0, 0.3))
    # A fold at the inside of the elbow.
    p(f"lower-{side}", channel).path(
        f"M{el[0] - 8} {el[1] + 6} Q{el[0]} {el[1] + 12} {el[0] + 8} {el[1] + 6}", stroke=SHADE, width=2.2)
    if cuff:
        c0, _ = along(el, wr, end - cuff)
        band = clip_poly(pts, c0, u)
        volume(p(f"lower-{side}", cuff_channel), poly_d(band), light=(0.0, 0.0), dark=(1.0, 0.3))
    return pts


def sleeves(p: Piece, length="long", loose=4, cuff_channel="main", cuff=0.16, channel="main"):
    for side in ("left", "right"):
        if length == "long":
            upper_sleeve(p, side, "long", loose, channel)
            lower_sleeve(p, side, loose, cuff_channel, cuff=cuff, channel=channel)
        else:
            upper_sleeve(p, side, length, loose, channel)


# ------------------------------------------------------------------ inner shirt for jackets

def shirt_v(layer, depth=420, tie=None):
    """The white shirt in a jacket's opening (ink, untinted), with an
    optional tie colour."""
    d = f"M156 292 C164 300 172 304 180 304 C188 304 196 300 204 292 L196 {depth} L164 {depth} Z"
    g = layer.linear([(0, "#FFFFFF"), (1, "#DCDDE6")], 0, 0, 1, 1)
    layer.path(d, fill=g, stroke="#8C8C99", width=2)
    # Collar points.
    layer.path("M156 292 L170 318 L180 306 Z", fill="#FFFFFF", stroke="#8C8C99", width=2)
    layer.path("M204 292 L190 318 L180 306 Z", fill="#FFFFFF", stroke="#8C8C99", width=2)
    if tie:
        layer.path("M174 308 L186 308 L183 318 L177 318 Z", fill=tie, stroke=INK_DARK, width=1.6)
        layer.path(f"M177 318 L183 318 L190 {depth - 26} L180 {depth - 12} L170 {depth - 26} Z", fill=tie, stroke=INK_DARK, width=1.6)
        layer.gloss(178, 340, 3, 14, 0.35)


def lapels(layer, depth=410, notch=True, width=22):
    """Jacket lapels, left half drawn and mirrored."""
    d = (f"M156 290 C152 300 150 310 150 318 L{156 - width / 2} 330 "
         f"C{160 - width / 4} 360 170 {depth - 30} 176 {depth} L170 {depth - 4} "
         f"C160 370 150 340 146 318 C146 306 150 296 156 290 Z")
    if not notch:
        d = (f"M156 290 C150 310 150 330 152 350 C158 380 168 {depth - 20} 176 {depth} "
             f"L170 {depth - 4} C156 380 144 340 146 312 C146 302 150 294 156 290 Z")
    for dd in (d, mirror_d(d)):
        volume(layer, dd, light=(0.2, 0.0), dark=(0.9, 1.0))


def buttons(layer, xs_ys, r=4.2, colour="#3A3440"):
    for x, y in xs_ys:
        layer.ellipse(x, y, r, r, fill=colour)
        layer.ellipse(x - 1.2, y - 1.2, r * 0.4, r * 0.4, fill="#FFFFFF", opacity=0.5)


def pocket(layer, x, y, w=26, h=8, stroke=SHADE):
    layer.path(f"M{x - w / 2} {y} L{x + w / 2} {y}", stroke=stroke, width=2.4)


# ------------------------------------------------------------------ designs

def tee(v=False):
    p = Piece("outfit-vtee" if v else "outfit-tee")
    left = body_left("v" if v else "crew")
    torso(p, left)
    folds(p("torso", "main"), ["M128 380 C134 396 136 412 134 430", "M150 440 C156 446 166 448 172 448"])
    # The neckband, in the trim colour.
    if v:
        band = "M156 292 C162 312 172 334 180 350 C188 334 198 312 204 292 L198 292 C192 310 186 326 180 338 C174 326 168 310 162 292 Z"
    else:
        band = "M156 292 C160 303 168 310 180 310 C192 310 200 303 204 292 L198 292 C194 300 188 303 180 303 C172 303 166 300 162 292 Z"
    volume(p("torso", "trim"), band)
    sleeves(p, "short")
    return p


def tank():
    p = Piece("outfit-tank")
    torso(p, tank_left())
    band = "M156 300 C158 320 166 334 180 334 C194 334 202 320 204 300 L199 300 C197 316 190 327 180 327 C170 327 163 316 161 300 Z"
    volume(p("torso", "trim"), band)
    folds(p("torso", "main"), ["M132 390 C136 404 138 420 136 436"])
    return p


def polo():
    p = Piece("outfit-polo")
    torso(p, body_left("crew"))
    folds(p("torso", "main"), ["M128 380 C134 396 136 412 134 430"])
    collar = ("M156 290 C150 296 146 304 146 312 L170 318 L180 308 Z")
    for d in (collar, mirror_d(collar)):
        volume(p("collar", "trim"), d)
    p("collar", "main").path("M174 308 L174 350 L186 350 L186 308 Z", fill=SOFT, stroke=LINE, width=2)
    buttons(p("collar", "ink"), [(180, 322), (180, 340)], r=3.2, colour="#F4F2EE")
    sleeves(p, "short")
    for side in ("left", "right"):
        sh, el = side_point("shoulder", side), side_point("elbow", side)
        at, u = along(sh, el, 0.48)
        pts = hull_points([(sh, 24), (el, 19)])
        pts = clip_poly(pts, at, u)
        at2, _ = along(sh, el, 0.55)
        pts = clip_poly(pts, at2, (-u[0], -u[1]))
        volume(p(f"upper-{side}", "trim"), poly_d(pts))
    return p


def sweater():
    """Crew sweater with two bands of stripes in the trim colour."""
    p = Piece("outfit-sweater")
    torso(p, body_left("crew", 456))
    for y in (360, 384):
        d = f"M115 {y} C150 {y + 6} 210 {y + 6} 245 {y} L245 {y + 12} C210 {y + 18} 150 {y + 18} 115 {y + 12} Z"
        volume(p("torso", "trim"), d)
    hem_band(p, 456, channel="main")
    band = "M156 292 C160 303 168 312 180 312 C192 312 200 303 204 292 L196 290 C192 298 188 302 180 302 C172 302 168 298 164 290 Z"
    volume(p("torso", "main"), band)
    sleeves(p, "long", cuff=0.2)
    for side in ("left", "right"):
        el, wr = side_point("elbow", side), side_point("wrist", side)
        pts = hull_points([(el, 20), (wr, 17)])
        a, u = along(el, wr, 0.3)
        b, _ = along(el, wr, 0.46)
        band = clip_poly(clip_poly(pts, a, u), b, (-u[0], -u[1]))
        volume(p(f"lower-{side}", "trim"), poly_d(band))
    return p


def hoodie():
    p = Piece("outfit-hoodie")
    # The hood, bunched behind the neck and up both sides of it.
    hood = ("M180 282 C160 282 140 286 130 300 C122 312 128 324 142 324 "
            "C156 324 166 316 180 316 C194 316 204 324 218 324 C232 324 238 312 230 300 C220 286 200 282 180 282 Z")
    torso(p, body_left("crew", 456))
    volume(p("collar", "main"), hood, light=(0.3, 0), dark=(0.7, 1))
    p("collar", "main").path("M142 318 C156 312 168 308 180 308 C192 308 204 312 218 318", stroke=SHADE, width=2.4)
    # Kangaroo pocket.
    pk = "M140 404 C148 396 212 396 220 404 L228 444 C200 448 160 448 132 444 Z"
    volume(p("torso", "main"), pk, light=(0.3, 0), dark=(0.8, 1))
    folds(p("torso", "main"), ["M138 360 C140 374 140 386 138 396"])
    hem_band(p, 456, channel="trim")
    # Drawstrings.
    ink = p("torso", "ink")
    for x in (170, 190):
        ink.path(f"M{x} 316 C{x - 1} 336 {x + 1} 350 {x} 364", stroke="#F2F0EA", width=3)
        ink.ellipse(x, 368, 2.6, 4, fill="#C9C6BE")
    sleeves(p, "long", cuff_channel="trim", cuff=0.18)
    return p


def jersey():
    p = Piece("outfit-jersey")
    torso(p, body_left("v", 456))
    band = "M156 292 C162 312 172 334 180 350 C188 334 198 312 204 292 L196 292 C190 310 186 324 180 336 C174 324 170 310 164 292 Z"
    volume(p("torso", "trim"), band)
    # A side panel and a number-plate star on the chest.
    for d in ("M116 352 C118 380 116 420 112 446 L122 452 C126 420 126 380 124 350 Z",):
        volume(p("torso", "trim"), d)
        volume(p("torso", "trim"), mirror_d(d))
    star = _star(180, 392, 20, 9)
    p("torso", "ink").path(star, fill="#FFFFFF", stroke="#2A2630", width=2, opacity=0.95)
    sleeves(p, "short")
    for side in ("left", "right"):
        sh, el = side_point("shoulder", side), side_point("elbow", side)
        pts = hull_points([(sh, 24), (el, 19)])
        a, u = along(sh, el, 0.38)
        b, _ = along(sh, el, 0.48)
        band = clip_poly(clip_poly(pts, a, u), b, (-u[0], -u[1]))
        volume(p(f"upper-{side}", "trim"), poly_d(band))
    return p


def _star(cx, cy, r_out, r_in, n=5):
    import math
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = math.radians(-90 + i * 180 / n)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return poly_d(pts)


def denim():
    p = Piece("outfit-denim")
    torso(p, body_left("crew", 452))
    shirt_v(p("torso", "ink"), depth=452)
    # The jacket's two fronts over the shirt.
    front = ("M156 292 C150 300 150 312 154 322 C160 350 166 400 170 456 "
             "L110 446 C112 410 114 380 115 350 C116 330 120 312 126 306 C134 296 146 292 156 292 Z")
    for d in (front, mirror_d(front)):
        volume(p("collar", "main"), d)
    # Pointed collar.
    col = "M156 290 C148 296 140 306 138 318 L156 324 L166 306 Z"
    for d in (col, mirror_d(col)):
        volume(p("collar", "main"), d)
    ink = p("collar", "ink")
    for x in (140, 220):
        ink.path(f"M{x - 16} 350 L{x + 16} 350 L{x + 14} 372 L{x - 14} 372 Z", fill="none", stroke="#E2B04A", width=1.6)
        ink.path(f"M{x - 16} 350 L{x} 360 L{x + 16} 350", fill="none", stroke="#E2B04A", width=1.6)
    for d in ("M168 330 C170 380 172 420 174 452", "M192 330 C190 380 188 420 186 452"):
        ink.path(d, stroke="#E2B04A", width=1.4, opacity=0.9)
    buttons(ink, [(167, 340), (169, 380), (171, 420)], r=3.6, colour="#B9B4AC")
    hem_band(p, 452, channel="main", depth=10)
    sleeves(p, "long", cuff=0.16)
    return p


def cardigan():
    p = Piece("outfit-cardigan")
    torso(p, body_left("crew", 458))
    shirt_v(p("torso", "ink"), depth=458)
    front = ("M156 292 C160 320 168 360 172 400 C174 430 174 450 174 464 "
             "L110 452 C112 410 114 380 115 350 C116 330 120 312 126 306 C134 296 146 292 156 292 Z")
    for d in (front, mirror_d(front)):
        volume(p("collar", "main"), d)
    edge = "M156 292 C160 320 168 360 172 400 C174 430 174 450 174 464 L166 462 C166 440 164 410 162 390 C158 350 152 316 150 294 Z"
    for d in (edge, mirror_d(edge)):
        volume(p("collar", "trim"), d)
    buttons(p("collar", "ink"), [(171, 380), (173, 410), (174, 440)], r=3.6, colour="#F4EFE6")
    pocket(p("collar", "main"), 136, 420)
    pocket(p("collar", "main"), 224, 420)
    sleeves(p, "long", cuff_channel="trim", cuff=0.2)
    return p


def bomber():
    p = Piece("outfit-bomber")
    torso(p, body_left("high", 452, shoulder=4))
    hem_band(p, 452, channel="trim", depth=14)
    collar = "M150 286 C160 296 170 300 180 300 C190 300 200 296 210 286 L214 296 C204 306 192 310 180 310 C168 310 156 306 146 296 Z"
    volume(p("collar", "trim"), collar)
    ink = p("collar", "ink")
    ink.path("M180 308 L180 444", stroke="#C9C6BE", width=3.2)
    ink.path("M180 308 L180 444", stroke="#6E6A66", width=1, opacity=0.8)
    ink.path("M176 320 L184 320 L184 334 L176 334 Z", fill="#D8D4CC", stroke="#6E6A66", width=1.2)
    folds(p("torso", "main"), ["M136 340 C140 360 140 380 136 400", "M150 420 C160 430 170 434 176 434"])
    # A pocket zip on the sleeve.
    sleeves(p, "long", loose=6, cuff_channel="trim", cuff=0.2)
    return p


def puffer():
    """A puffer vest: quilted, high collar, no sleeves."""
    p = Piece("outfit-puffer")
    d = symmetric("M180 300 C166 300 156 296 150 284 C138 288 128 294 124 304 "
                  "C130 322 122 340 113 352 C110 380 106 420 106 446 C112 462 150 466 180 466")
    volume(p("torso", "main"), d)
    m = p("torso", "main")
    for y in (340, 372, 404, 436):
        m.path(f"M112 {y} C150 {y + 8} 210 {y + 8} 248 {y}", stroke=SHADE, width=2.6)
        m.gloss(146, y + 14, 22, 6, 0.0)
    collar = "M148 282 C160 292 170 296 180 296 C190 296 200 292 212 282 L216 298 C204 308 192 312 180 312 C168 312 156 308 144 298 Z"
    volume(p("collar", "main"), collar)
    p("collar", "ink").path("M180 310 L180 462", stroke="#D8D4CC", width=3)
    p("torso", "ink").gloss(140, 330, 14, 26, 0.35)
    return p


def blazer(cropped=False):
    p = Piece("outfit-blazerw" if cropped else "outfit-blazer")
    hem = 442 if cropped else 462
    torso(p, body_left("crew", hem, flare=0 if cropped else 2, shoulder=4))
    shirt_v(p("torso", "ink"), depth=hem - 40 if cropped else 420)
    front = (f"M156 292 C160 320 166 360 172 {hem - 40} C176 {hem - 20} 176 {hem} 176 {hem + 6} "
             f"L108 {hem - 6} C110 410 114 380 115 350 C116 330 120 312 122 306 C134 296 146 292 156 292 Z")
    for d in (front, mirror_d(front)):
        volume(p("collar", "main"), d)
    lapels(p("collar", "main"), depth=hem - 50 if cropped else 400)
    pocket(p("collar", "main"), 136, hem - 30)
    pocket(p("collar", "main"), 224, hem - 30)
    if cropped:
        buttons(p("collar", "ink"), [(170, 404), (190, 404), (170, 424), (190, 424)], r=3.8, colour="#D8B45A")
    else:
        buttons(p("collar", "ink"), [(176, 418), (176, 440)], r=4)
    p("collar", "ink").path("M140 334 L150 334 L150 338 L140 338 Z", fill="#FFFFFF", opacity=0.8)
    sleeves(p, "long", cuff=0)
    for side in ("left", "right"):
        el, wr = side_point("elbow", side), side_point("wrist", side)
        a, u = along(el, wr, 0.74)
        n = (-u[1], u[0])
        for k in (0, 7):
            q = (a[0] + u[0] * k, a[1] + u[1] * k)
            buttons(p(f"lower-{side}", "ink"), [(q[0] + n[0] * 10, q[1] + n[1] * 10)], r=2.2)
    return p


def waistcoat():
    """A waistcoat over a white shirt — the shirt's sleeves are ink, so the
    arms read as shirtsleeves whatever the waistcoat's colour."""
    p = Piece("outfit-waistcoat")
    shirt = p("torso", "ink")
    d = symmetric(body_left("crew", 452))
    g = shirt.linear([(0, "#FFFFFF"), (1, "#DCDDE6")], 0, 0, 1, 1)
    shirt.path(d, fill=g, stroke="#8C8C99", width=2)
    shirt.path("M156 292 L170 318 L180 306 Z", fill="#FFFFFF", stroke="#8C8C99", width=2)
    shirt.path("M204 292 L190 318 L180 306 Z", fill="#FFFFFF", stroke="#8C8C99", width=2)
    vest = ("M164 300 C168 330 172 360 178 380 C178 420 178 440 178 470 "
            "C160 468 128 462 112 450 C114 410 116 380 118 352 C130 340 140 324 146 300 Z")
    for dd in (vest, mirror_d(vest)):
        volume(p("collar", "main"), dd)
    buttons(p("collar", "ink"), [(180, 392), (180, 414), (180, 436)], r=3.4, colour="#D8B45A")
    pocket(p("collar", "main"), 140, 410, w=20)
    pocket(p("collar", "main"), 220, 410, w=20)
    for side in ("left", "right"):
        sh, el = side_point("shoulder", side), side_point("elbow", side)
        wr = side_point("wrist", side)
        for part, a, b, r1, r2 in (("upper", sh, el, 23, 19), ("lower", el, wr, 19, 16)):
            pts = hull_points([(a, r1), (b, r2)])
            if part == "lower":
                at, u = along(el, wr, 0.88)
                pts = clip_poly(pts, at, (-u[0], -u[1]))
            l = p(f"{part}-{side}", "ink")
            g = l.linear([(0, "#FFFFFF"), (1, "#D6D7E2")], 0, 0, 1, 0.3)
            l.path(poly_d(pts), fill=g, stroke="#8C8C99", width=2)
    return p


def coat(kind):
    """trench (double-breasted, belted) or overcoat (long, lapels)."""
    p = Piece(f"outfit-{kind}")
    hem = 502
    torso(p, body_left("crew", hem, flare=8, shoulder=5))
    shirt_v(p("torso", "ink"), depth=400)
    front = (f"M156 292 C160 320 166 360 172 400 C174 440 176 480 178 {hem + 8} "
             f"L102 {hem - 6} C106 420 112 380 115 350 C116 330 120 312 121 306 C134 296 146 292 156 292 Z")
    for d in (front, mirror_d(front)):
        volume(p("collar", "main"), d)
    lapels(p("collar", "main"), depth=392, width=28)
    if kind == "trench":
        belt = "M110 418 C150 426 210 426 250 418 L251 434 C210 442 150 442 109 434 Z"
        volume(p("collar", "trim"), belt)
        p("collar", "ink").path("M172 420 L188 420 L188 440 L172 440 Z", fill="none", stroke="#C8A64E", width=3)
        buttons(p("collar", "ink"), [(160, 392), (200, 392), (162, 460), (198, 460)], r=4)
    else:
        buttons(p("collar", "ink"), [(176, 420), (176, 452)], r=4.4)
        pocket(p("collar", "main"), 132, 452, w=30)
        pocket(p("collar", "main"), 228, 452, w=30)
    sleeves(p, "long", loose=6, cuff_channel="trim" if kind == "trench" else "main", cuff=0.16)
    return p


def tuxedo(classic=False):
    p = Piece("outfit-suit-classic" if classic else "outfit-tuxedo")
    hem = 458
    torso(p, body_left("crew", hem, shoulder=4))
    shirt_v(p("torso", "ink"), depth=420, tie=None if not classic else "#C8323C")
    front = (f"M156 292 C160 320 166 360 172 400 C176 430 176 450 176 {hem + 6} "
             f"L108 {hem - 6} C110 410 114 380 115 350 C116 330 120 312 122 306 C134 296 146 292 156 292 Z")
    for d in (front, mirror_d(front)):
        volume(p("collar", "main"), d)
    lapels(p("collar", "trim"), depth=404, notch=classic)
    if not classic:
        # Bow tie and studs.
        ink = p("collar", "ink")
        ink.path("M180 312 L160 302 L160 324 Z", fill="#1E1B22", stroke="#000000", width=1.2)
        ink.path("M180 312 L200 302 L200 324 Z", fill="#1E1B22", stroke="#000000", width=1.2)
        ink.ellipse(180, 313, 5, 6, fill="#2A2630")
        for y in (338, 358, 378):
            ink.ellipse(180, y, 2.4, 2.4, fill="#2A2630")
        buttons(ink, [(176, 420)], r=4)
    else:
        ink = p("collar", "ink")
        buttons(ink, [(176, 418), (176, 440)], r=4, colour="#D8B45A")
        # A pocket square.
        ink.path("M216 344 L236 344 L232 336 L226 342 L220 334 Z", fill="#FFFFFF", stroke="#8C8C99", width=1.4)
        pocket(p("collar", "main"), 226, 346, w=22)
    sleeves(p, "long", cuff=0)
    return p


DESIGNS = {
    "outfit-tee": lambda: tee(False),
    "outfit-vtee": lambda: tee(True),
    "outfit-tank": tank,
    "outfit-polo": polo,
    "outfit-sweater": sweater,
    "outfit-hoodie": hoodie,
    "outfit-jersey": jersey,
    "outfit-denim": denim,
    "outfit-cardigan": cardigan,
    "outfit-bomber": bomber,
    "outfit-puffer": puffer,
    "outfit-blazer": lambda: blazer(False),
    "outfit-blazerw": lambda: blazer(True),
    "outfit-waistcoat": waistcoat,
    "outfit-trench": lambda: coat("trench"),
    "outfit-overcoat": lambda: coat("overcoat"),
    "outfit-tuxedo": lambda: tuxedo(False),
    "outfit-suit-classic": lambda: tuxedo(True),
}
