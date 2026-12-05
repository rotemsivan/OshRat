"""Shared drawing kit for the wardrobe.

Every design is drawn once on a *source* canvas, 360x660: a straight-armed
body whose joints are `SKELETON`, feet at y 568. `fit.py` then places each
layer on the Bare rat's own bust and full-body canvases.

**Colour channels.** A layer is either *tinted* or *ink*:

- A tinted layer (`-main`, `-trim`) is
  drawn in neutral greys only — white where the light hits, darker in shade,
  darker still for its outline — and the app multiplies it by a colour
  (`colorMultiply`). So one drawing comes in any colour, shading and all, and
  the outline is always a darker tone of the fill rather than a black line.
- An ink layer (`-ink`) is drawn in its final colours and is never tinted:
  buttons, lenses, highlights and soft contact shadows.

**Light** comes from the top left on every design.

**Sleeves and pant legs** are hulls of circles centred on the source joints
(`SKELETON`), so they follow the limb; `fit.py` carries them onto the Bare
rat's arms and legs.

Only paths, ellipses, gradients and opacity are used — CoreSVG (what the asset
catalogue renders with) boxes blur filters into squares, so soft shadows are
radial gradients instead.
"""

from __future__ import annotations

import json
import math
import pathlib
import re

CANVAS_W, CANVAS_H = 360, 660

# The neutral tones a tinted layer is drawn in. Multiplied by a colour C they
# give C itself (LIT), then progressively darker tones of C.
LIT = "#FFFFFF"
SOFT = "#EEEEEE"
MID = "#DADADA"
SHADE = "#C2C2C2"
DEEP = "#A4A4A4"
LINE = "#5E5E5E"

INK_DARK = "#2A2630"
INK_LINE = "#3A3440"

LINE_W = 3.2

# The source body's joints, in canvas units — what `fit.py` maps from.
SKELETON = {
    "neck": (180, 300),
    "shoulder_l": (132, 312),
    "elbow_l": (121, 372),
    "wrist_l": (124, 424),
    "hip_l": (157, 446),
    "ankle_l": (151, 538),
    "ear_l": (138, 146),
}


def mirror_x(x: float) -> float:
    return CANVAS_W - x


def side_point(name: str, side: str) -> tuple[float, float]:
    """A left-side skeleton point, or its mirror for the right side."""
    x, y = SKELETON[f"{name}_l"]
    return (x, y) if side == "left" else (mirror_x(x), y)


# ---------------------------------------------------------------- geometry

def fmt(v: float) -> str:
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def poly_d(points, close=True) -> str:
    """A path through `points` (already dense enough to look smooth)."""
    head, *rest = points
    d = f"M{fmt(head[0])} {fmt(head[1])}" + "".join(f" L{fmt(x)} {fmt(y)}" for x, y in rest)
    return d + (" Z" if close else "")


def circle_points(c, r, step_deg=4):
    return [(c[0] + r * math.cos(math.radians(a)), c[1] + r * math.sin(math.radians(a)))
            for a in range(0, 360, step_deg)]


def convex_hull(points):
    pts = sorted(set((round(x, 2), round(y, 2)) for x, y in points))
    if len(pts) <= 2:
        return pts

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def hull_d(circles) -> str:
    """The smooth outline wrapping a chain of circles: a limb whose ends are
    exactly the joint caps."""
    pts = []
    for c, r in circles:
        pts += circle_points(c, r, 3)
    return poly_d(convex_hull(pts))


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def mirror_d(d: str) -> str:
    """Mirror path data about the canvas's vertical centre line. Handles the
    absolute commands this kit writes (M L C Q Z, A with its flags)."""
    out = []
    tokens = re.findall(r"[MLCQSTAZHV]|-?\d+(?:\.\d+)?", d)
    i, cmd = 0, None
    arg_index = 0
    while i < len(tokens):
        t = tokens[i]
        if t.isalpha():
            cmd = t
            arg_index = 0
            out.append(t)
            i += 1
            continue
        v = float(t)
        if cmd == "A":
            # rx ry rot large sweep x y
            k = arg_index % 7
            if k == 2:
                v = -v
            elif k == 4:
                v = 1 - v
            elif k == 5:
                v = mirror_x(v)
        elif cmd == "H":
            v = mirror_x(v)
        elif cmd != "V":
            if arg_index % 2 == 0:
                v = mirror_x(v)
        out.append(fmt(v))
        arg_index += 1
        i += 1
    return " ".join(out)


def mirror_svg(fragment: str) -> str:
    """Mirror a whole fragment by wrapping it — for parts too fiddly to
    mirror coordinate by coordinate (gradients mirror with it)."""
    return f'<g transform="matrix(-1 0 0 1 {CANVAS_W} 0)">{fragment}</g>'


# ---------------------------------------------------------------- layers

class Layer:
    """One SVG file on the shared canvas, with its own gradient defs."""

    def __init__(self, name: str, canvas=(None, None)):
        self.name = name
        # The canvas this layer is written for; the source canvas by default.
        self.canvas = (canvas[0] or CANVAS_W, canvas[1] or CANVAS_H)
        self.defs: list[str] = []
        self.body: list[str] = []
        self._n = 0

    def gid(self, stem="g"):
        self._n += 1
        return f"{stem}{self._n}"

    def linear(self, stops, x1=0, y1=0, x2=1, y2=1, user=False):
        """A linear gradient; `stops` is [(offset, colour, opacity?)]."""
        i = self.gid("l")
        units = ' gradientUnits="userSpaceOnUse"' if user else ""
        s = "".join(_stop(st) for st in stops)
        self.defs.append(f'<linearGradient id="{i}" x1="{fmt(x1)}" y1="{fmt(y1)}" x2="{fmt(x2)}" y2="{fmt(y2)}"{units}>{s}</linearGradient>')
        return f"url(#{i})"

    def radial(self, stops, cx=0.5, cy=0.5, r=0.5, user=False, fx=None, fy=None):
        i = self.gid("r")
        units = ' gradientUnits="userSpaceOnUse"' if user else ""
        focus = f' fx="{fmt(fx)}" fy="{fmt(fy)}"' if fx is not None else ""
        s = "".join(_stop(st) for st in stops)
        self.defs.append(f'<radialGradient id="{i}" cx="{fmt(cx)}" cy="{fmt(cy)}" r="{fmt(r)}"{focus}{units}>{s}</radialGradient>')
        return f"url(#{i})"

    def clip(self, d):
        i = self.gid("c")
        self.defs.append(f'<clipPath id="{i}"><path d="{d}"/></clipPath>')
        return f"url(#{i})"

    def add(self, fragment: str):
        self.body.append(fragment)
        return self

    def path(self, d, fill="none", stroke=None, width=LINE_W, opacity=None, extra=""):
        a = f'<path d="{d}" fill="{fill}"'
        if stroke:
            a += f' stroke="{stroke}" stroke-width="{fmt(width)}" stroke-linejoin="round" stroke-linecap="round"'
        if opacity is not None:
            a += f' opacity="{fmt(opacity)}"' if opacity >= 0.1 else f' opacity="{opacity:.2f}"'
        return self.add(a + extra + "/>")

    def ellipse(self, cx, cy, rx, ry, fill="none", stroke=None, width=LINE_W, opacity=None, rotate=None):
        a = f'<ellipse cx="{fmt(cx)}" cy="{fmt(cy)}" rx="{fmt(rx)}" ry="{fmt(ry)}" fill="{fill}"'
        if stroke:
            a += f' stroke="{stroke}" stroke-width="{fmt(width)}"'
        if opacity is not None:
            a += f' opacity="{opacity:.2f}"'
        if rotate is not None:
            a += f' transform="rotate({fmt(rotate)} {fmt(cx)} {fmt(cy)})"'
        return self.add(a + "/>")

    def shape(self, d, fill_grad=True, base=None, stroke=LINE, width=LINE_W, light=(0.25, 0.1), dark=(0.85, 1.0)):
        """A tinted volume: lit-to-shade gradient fill and a darker outline."""
        fill = base or self.linear([(0, LIT), (0.55, SOFT), (1, SHADE)], *light, *dark)
        return self.path(d, fill=fill, stroke=stroke, width=width)

    def shadow(self, cx, cy, rx, ry, strength=0.22, rotate=None, color="#000000"):
        """A soft contact shadow (ink): a radial fade, no hard edge."""
        g = self.radial([(0, color, strength), (0.6, color, strength * 0.55), (1, color, 0)])
        return self.ellipse(cx, cy, rx, ry, fill=g, rotate=rotate)

    def gloss(self, cx, cy, rx, ry, strength=0.55, rotate=None):
        g = self.radial([(0, "#FFFFFF", strength), (1, "#FFFFFF", 0)])
        return self.ellipse(cx, cy, rx, ry, fill=g, rotate=rotate)

    @property
    def empty(self):
        return not self.body

    def svg(self, nominal=True) -> str:
        cw, ch = self.canvas
        w, h = (cw // 4, ch // 4) if nominal else (cw, ch)
        defs = f"<defs>{''.join(self.defs)}</defs>" if self.defs else ""
        return (f'<svg width="{w}" height="{h}" viewBox="0 0 {cw} {ch}" '
                f'xmlns="http://www.w3.org/2000/svg">{defs}{"".join(self.body)}</svg>\n')


def _stop(st):
    off, col, *op = st
    o = f' stop-opacity="{op[0]:.2f}"' if op else ""
    return f'<stop offset="{off}" stop-color="{col}"{o}/>'


# ---------------------------------------------------------------- output

def write_imageset(folder: pathlib.Path, layer: Layer):
    s = folder / f"{layer.name}.imageset"
    s.mkdir(parents=True, exist_ok=True)
    (s / f"{layer.name}.svg").write_text(layer.svg())
    (s / "Contents.json").write_text(json.dumps({
        "images": [{"filename": f"{layer.name}.svg", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
        "properties": {"preserves-vector-representation": True},
    }, indent=2) + "\n")


def write_group(folder: pathlib.Path):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps(
        {"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


# ---------------------------------------------------------------- preview

HEX = re.compile(r"#([0-9A-Fa-f]{6})\b")


def multiply_hex(text: str, tint: str) -> str:
    """What `colorMultiply(tint)` does to a layer, done on its colours — so a
    preview sheet shows tinted layers as the app will."""
    tr, tg, tb = (int(tint[i:i + 2], 16) for i in (1, 3, 5))

    def sub(m):
        h = m.group(1)
        r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
        return "#%02X%02X%02X" % (r * tr // 255, g * tg // 255, b * tb // 255)

    return HEX.sub(sub, text)


def inline(layer: Layer, tint: str | None, prefix: str) -> str:
    """A layer's content for embedding in a preview sheet, ids namespaced."""
    def fix(text):
        text = re.sub(r'id="([^"]+)"', lambda m: f'id="{prefix}{m.group(1)}"', text)
        text = re.sub(r'url\(#([^)]+)\)', lambda m: f'url(#{prefix}{m.group(1)})', text)
        return multiply_hex(text, tint) if tint else text

    defs, body = fix("".join(layer.defs)), fix("".join(layer.body))
    return f"<defs>{defs}</defs>{body}" if defs else body


# ---------------------------------------------------------------- garments

def reverse_cubic(d: str) -> str:
    """Reverse an absolute 'M x y C … C …' path, without its M."""
    nums = [float(t) for t in d.replace("M", " ").replace("C", " ").split()]
    cur = (nums[0], nums[1])
    segs = []
    rest = nums[2:]
    for i in range(0, len(rest), 6):
        c1, c2, p = (rest[i], rest[i + 1]), (rest[i + 2], rest[i + 3]), (rest[i + 4], rest[i + 5])
        segs.append((cur, c1, c2, p))
        cur = p
    return " ".join(f"C{fmt(c2[0])} {fmt(c2[1])} {fmt(c1[0])} {fmt(c1[1])} {fmt(p0[0])} {fmt(p0[1])}"
                    for p0, c1, c2, p in reversed(segs))


def symmetric(left: str) -> str:
    """A closed outline from its left half: `left` runs from a point on the
    centre line, round the left side, to another point on the centre line."""
    return left + " " + reverse_cubic(mirror_d(left)) + " Z"


def hull_points(circles):
    pts = []
    for c, r in circles:
        pts += circle_points(c, r, 3)
    return convex_hull(pts)


def clip_poly(points, p, n):
    """Keep the part of a convex polygon on the side of the line through `p`
    that the normal `n` points to — a straight hem across a sleeve."""
    def inside(q):
        return (q[0] - p[0]) * n[0] + (q[1] - p[1]) * n[1] >= 0

    def cut(a, b):
        da = (a[0] - p[0]) * n[0] + (a[1] - p[1]) * n[1]
        db = (b[0] - p[0]) * n[0] + (b[1] - p[1]) * n[1]
        t = da / (da - db)
        return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)

    out = []
    for i, a in enumerate(points):
        b = points[(i + 1) % len(points)]
        if inside(a):
            out.append(a)
            if not inside(b):
                out.append(cut(a, b))
        elif inside(b):
            out.append(cut(a, b))
    return out


def along(a, b, t):
    """The point a fraction `t` from a to b, and the unit direction a→b."""
    p = lerp(a, b, t)
    dx, dy = b[0] - a[0], b[1] - a[1]
    ln = math.hypot(dx, dy)
    return p, (dx / ln, dy / ln)


class Piece:
    """One wardrobe design's layers, by part and channel:
    `item-<design>[-<part>]-<channel>`."""

    CHANNELS = ("main", "trim", "ink")

    def __init__(self, design: str):
        self.design = design
        self.layers: dict[tuple[str, str], Layer] = {}

    def __call__(self, part: str | None, channel: str) -> Layer:
        key = (part or "", channel)
        if key not in self.layers:
            stem = f"item-{self.design}" + (f"-{part}" if part else "")
            self.layers[key] = Layer(f"{stem}-{channel}")
        return self.layers[key]

    def all(self):
        return [l for l in self.layers.values() if not l.empty]

    def manifest(self):
        """Part → channels present, for the Swift manifest."""
        out: dict[str, list[str]] = {}
        for (part, ch), l in self.layers.items():
            if not l.empty:
                out.setdefault(part, []).append(ch)
        return {p: [c for c in self.CHANNELS if c in chs] for p, chs in out.items()}


def volume(layer: Layer, d, stroke=LINE, width=LINE_W, light=(0.2, 0.0), dark=(0.9, 1.0), base=None):
    """A tinted garment volume: lit top-left, shaded bottom-right, outlined
    in a darker tone of itself."""
    g = base or layer.linear([(0, LIT), (0.5, SOFT), (1, SHADE)], *light, *dark)
    return layer.path(d, fill=g, stroke=stroke, width=width)


def mirror_layer_body(layer: Layer):
    layer.body = [mirror_svg("".join(layer.body))]
