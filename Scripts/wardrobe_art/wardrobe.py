"""Every wardrobe design, by slot, fitted onto the Bare rat, and the
manifest Swift reads.

A design is drawn once (`tops.py` …) on the source body, then each of its
layers is placed on each canvas the slot is drawn on by `fit.matrix`. The
source sleeves come in two pieces (upper arm, forearm); the Bare rat's arm is
one piece, so they're merged into one `sleeve-<side>` layer per channel.
"""

from __future__ import annotations

import importlib
import re

import fit
from kit import Layer

MODULES = {"outfit": "tops", "pants": "pants", "shoes": "shoes", "hat": "hats",
           "glasses": "glasses", "neck": "extras", "prop": "extras", "background": "extras"}

FOLDERS = {"outfit": "Outfits", "pants": "Pants", "shoes": "Shoes", "hat": "Hats",
           "glasses": "Glasses", "neck": "Neck", "prop": "Props", "background": "Backgrounds"}

CHANNELS = ("main", "trim", "ink")


def canvases(slot):
    """Pants and shoes exist only on the full body: the bust stops at the waist."""
    return ("full",) if slot in ("pants", "shoes") else ("bust", "full")


def pieces():
    """slot → {design: Piece} — the source drawings."""
    out = {}
    for slot, mod in MODULES.items():
        m = importlib.import_module(mod)
        out[slot] = {k: f() for k, f in m.DESIGNS.items() if k.startswith(slot + "-")}
    return out


def rig_parts(piece):
    """(part, channel) → source layers, sleeves merged, upper arm first."""
    out: dict[tuple[str, str], list[Layer]] = {}
    for (part, ch), layer in piece.layers.items():
        if layer.empty:
            continue
        p = part
        if part.startswith(("upper-", "lower-")):
            p = "sleeve-" + part.split("-")[1]
        out.setdefault((p, ch), []).append(layer)
    for key in out:
        out[key].sort(key=lambda l: 0 if "-upper-" in l.name else 1)
    return out


def _namespaced(layer: Layer, prefix: str):
    def fix(text):
        text = re.sub(r'id="([^"]+)"', lambda m: f'id="{prefix}{m.group(1)}"', text)
        return re.sub(r'url\(#([^)]+)\)', lambda m: f'url(#{prefix}{m.group(1)})', text)
    return [fix(d) for d in layer.defs], fix("".join(layer.body))


def fitted(slot, design, piece):
    """The design's layers on every canvas, and its manifest entry."""
    layers, manifest = [], {}
    for (part, ch), sources in rig_parts(piece).items():
        manifest.setdefault(part, set()).add(ch)
        for canvas in canvases(slot):
            name = f"item-{design}" + (f"-{part}" if part else "") + f"-{ch}-{canvas}"
            out = Layer(name, (400, 520) if canvas == "bust" else (360, 660))
            body = ""
            for i, src in enumerate(sources):
                defs, b = _namespaced(src, f"s{i}")
                out.defs += defs
                body += b
            a, bb, c, d, e, f = fit.matrix(slot, part, canvas)
            out.add(f'<g transform="matrix({a:.4f} {bb:.4f} {c:.4f} {d:.4f} {e:.2f} {f:.2f})">{body}</g>')
            layers.append(out)
    return layers, {p: [c for c in CHANNELS if c in chs] for p, chs in manifest.items()}


def build():
    """folder → layers, and design id → part → channels."""
    by_folder, manifest = {}, {}
    for slot, designs in pieces().items():
        for design, piece in designs.items():
            layers, entry = fitted(slot, design, piece)
            by_folder.setdefault(FOLDERS[slot], []).extend(layers)
            manifest[f"item-{design}"] = entry
    return by_folder, manifest
