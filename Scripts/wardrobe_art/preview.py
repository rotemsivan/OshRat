"""Contact sheets of the Bare rat in the wardrobe, stacked as `AvatarLayers`
stacks them, tinted layers multiplied by their colour."""

from __future__ import annotations

import math
import pathlib
import re

from kit import multiply_hex

CATALOG = pathlib.Path(__file__).resolve().parents[2] / "OshRat/Assets.xcassets"


def _svg_inner(path: pathlib.Path, prefix: str, tint=None, canvas=None) -> str:
    """A layer as a nested <svg> sized to the canvas it's drawn on, so it's
    scaled by its own viewBox exactly as `Image(...).scaledToFit()` does —
    a layer cut for the wrong canvas shows up here, not only in the app."""
    t = path.read_text()
    t = re.sub(r"<\?xml.*?\?>", "", t)
    if canvas:
        t = re.sub(r'<svg[^>]*?(viewBox="[^"]*")[^>]*>', lambda m: f'<svg width="{canvas[0]}" height="{canvas[1]}" {m.group(1)} preserveAspectRatio="xMidYMid meet">', t, count=1)
    else:
        t = re.sub(r"<svg[^>]*>", "", t, count=1).replace("</svg>", "")
    t = re.sub(r"<title>.*?</title>", "", t)
    t = re.sub(r'id="([^"]+)"', lambda m: f'id="{prefix}{m.group(1)}"', t)
    t = re.sub(r'url\(#([^)]+)\)', lambda m: f'url(#{prefix}{m.group(1)})', t)
    return multiply_hex(t, tint) if tint else t


class Composer:
    def __init__(self):
        self.files = {p.stem: p for p in CATALOG.rglob("*.svg")}
        self.n = 0

    canvas = (360, 660)

    def put(self, name, tint=None):
        p = self.files.get(name)
        if not p:
            return ""
        self.n += 1
        return _svg_inner(p, f"p{self.n}_", tint, self.canvas)

    def item(self, outfit, slot, part, canvas):
        if slot not in outfit:
            return ""
        design, main, trim = outfit[slot]
        stem = f"item-{design}" + (f"-{part}" if part else "")
        return "".join(self.put(f"{stem}-{ch}-{canvas}", {"main": main, "trim": trim or main}.get(ch))
                       for ch in ("main", "trim", "ink"))

    def rat(self, outfit=None, canvas="full", arm_right=0, arm_left=0, leg_left=0, background=True):
        """Mirrors `AvatarLayers`; angles as `AvatarRig`."""
        o = outfit or {}
        full = canvas == "full"
        self.canvas = (360, 660) if full else (400, 520)
        pre = "bare-fullbody-rig" if full else "bare-bust-rig"
        sh = {"left": (134, 276), "right": (226, 276)} if full else {"left": (143, 358), "right": (257, 358)}

        def rot(a, p, inner):
            return f'<g transform="rotate({a} {p[0]} {p[1]})">{inner}</g>'

        s = self.item(o, "background", "", canvas) if background else ""
        if full:
            s += self.put(f"{pre}-tail")
            for side, hip in (("left", (166, 444)), ("right", (194, 444))):
                inner = self.put(f"{pre}-leg-{side}") + self.item(o, "pants", f"leg-{side}", canvas) + self.item(o, "shoes", side, canvas)
                s += rot(leg_left if side == "left" else 0, hip, inner)
        s += self.put(f"{pre}-body") + self.item(o, "pants", "hips", canvas)
        s += self.item(o, "outfit", "torso", canvas) + self.item(o, "outfit", "collar", canvas) + self.item(o, "neck", "", canvas)
        for side in ("left", "right"):
            inner = self.put(f"{pre}-arm-{side}") + self.item(o, "outfit", f"sleeve-{side}", canvas)
            if side == "right":
                inner += self.item(o, "prop", "", canvas)
            s += rot(arm_right if side == "right" else arm_left, sh[side], inner)
        s += self.put(f"{pre}-head") + self.item(o, "hat", "shadow", canvas) + self.item(o, "glasses", "", canvas) + self.item(o, "hat", "", canvas)
        return s


def sheet(cells, cols, cell_w, cell_h, scale=0.5):
    rows = math.ceil(len(cells) / cols)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{cols * cell_w * scale:g}" height="{rows * cell_h * scale:g}" '
           f'viewBox="0 0 {cols * cell_w} {rows * cell_h}"><rect width="{cols * cell_w}" height="{rows * cell_h}" fill="#F4F1EA"/>']
    for i, cell in enumerate(cells):
        x, y = (i % cols) * cell_w, (i // cols) * cell_h
        out.append(f'<svg x="{x}" y="{y}" width="{cell_w}" height="{cell_h}" viewBox="0 0 {cell_w} {cell_h}">{cell}</svg>')
    out.append("</svg>")
    return "".join(out)
