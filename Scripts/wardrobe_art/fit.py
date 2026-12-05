"""Fitting the wardrobe onto the rat.

The garments are drawn once, on a *source* body (the joints in
`kit.SKELETON`, a straight-armed rat with its feet at y 568). The rat in the
app is the hand-drawn Bare rat, on two canvases with different proportions:
the bust (400×520) and the full body (360×660). Each layer is placed onto
each canvas by an affine map fitted to that body's landmarks — eyes and crown
for the head, shoulders and hem for the torso, shoulder→wrist for an arm,
hip→ankle for a leg, the foot for a shoe. The maps are written as a
`matrix(...)` on the layer, so the drawings stay untouched.

Landmarks of the Bare rat (from its SVGs):
- bust head: crown y 98, eyes (168, 157) / (232, 157), chin 266; the full
  body's head is the same drawing at `translate(0,3) scale(0.9)`.
- bust torso: shoulders from y 288 at x 168, 148 wide at y 366; full torso:
  shoulders y 248–268, 144 wide at y 388, bottom y 450.
- arms (pivot → top of the paw): bust (143, 358) → (114, 496); full
  (134, 276) → (118, 420); right arms mirrored (bust about x 200, full 180).
- full legs: hip (166, 444) → ankle (164, 548); foot (160, 560), 52 wide.
"""

from __future__ import annotations

import math

from kit import side_point, SKELETON

Matrix = tuple  # (a, b, c, d, e, f): x' = a x + c y + e, y' = b x + d y + f


def scale_about(src, dst, sx, sy=None) -> Matrix:
    sy = sx if sy is None else sy
    return (sx, 0, 0, sy, dst[0] - src[0] * sx, dst[1] - src[1] * sy)


def compose(m2: Matrix, m1: Matrix) -> Matrix:
    """m2 after m1."""
    a1, b1, c1, d1, e1, f1 = m1
    a2, b2, c2, d2, e2, f2 = m2
    return (a2 * a1 + c2 * b1, b2 * a1 + d2 * b1,
            a2 * c1 + c2 * d1, b2 * c1 + d2 * d1,
            a2 * e1 + c2 * f1 + e2, b2 * e1 + d2 * f1 + f2)


def along(src_a, src_b, dst_a, dst_b, across=1.0) -> Matrix:
    """Carry the segment src_a→src_b onto dst_a→dst_b: stretched along it to
    fit, scaled across it by `across`, turned to its angle."""
    ux, uy = src_b[0] - src_a[0], src_b[1] - src_a[1]
    ls = math.hypot(ux, uy); ux, uy = ux / ls, uy / ls
    wx, wy = dst_b[0] - dst_a[0], dst_b[1] - dst_a[1]
    ld = math.hypot(wx, wy); wx, wy = wx / ld, wy / ld
    s = ld / ls
    # p' = dst_a + s (p-a)·u u' + across (p-a)·v v',  v = (-uy, ux), v' = (-wy, wx)
    a = s * ux * wx + across * (-uy) * (-wy)
    c = s * uy * wx + across * ux * (-wy)
    b = s * ux * wy + across * (-uy) * wx
    d = s * uy * wy + across * ux * wx
    e = dst_a[0] - (a * src_a[0] + c * src_a[1])
    f = dst_a[1] - (b * src_a[0] + d * src_a[1])
    return (a, b, c, d, e, f)


FULL_HEAD_OF_BUST: Matrix = (0.9, 0, 0, 0.9, 0, 3)

HAT_BUST = scale_about((180, 150), (200, 120), 1.05, 1.0)
GLASSES_BUST = scale_about((180, 196), (200, 157), 1.067, 0.85)
TORSO_BUST = scale_about((180, 300), (200, 300), 1.38, 1.36)
TORSO_FULL = scale_about((180, 292), (180, 262), 1.07, 1.05)
BACKGROUND_BUST = scale_about((0, 40), (0, 0), 400 / 360)
IDENTITY: Matrix = (1, 0, 0, 1, 0, 0)


def _mirror(p, centre):
    return (2 * centre - p[0], p[1])


def arm(side, canvas) -> Matrix:
    src_a = side_point("shoulder", side)
    src_b = side_point("wrist", side)
    if canvas == "bust":
        a, b, c = (141, 358), (111, 496), 200
    else:
        a, b, c = (134, 276), (118, 420), 180
    if side == "right":
        a, b = _mirror(a, c), _mirror(b, c)
    return along(src_a, src_b, a, b, across=1.05 if canvas == "bust" else 0.85)


def leg(side) -> Matrix:
    a, b = (166, 444), (164, 548)
    if side == "right":
        a, b = _mirror(a, 180), _mirror(b, 180)
    return along(side_point("hip", side), side_point("ankle", side), a, b, across=0.72)


def shoe(side) -> Matrix:
    # The source foot's middle, and the Bare rat's.
    src, dst = (225, 554), (200, 560)
    if side == "left":
        src, dst = _mirror(src, 180), _mirror(dst, 180)
    return scale_about(src, dst, 0.95, 0.85)


def matrix(slot: str, part: str, canvas: str) -> Matrix:
    """Where `slot`'s `part` goes on `canvas`."""
    if slot in ("hat", "glasses"):
        m = HAT_BUST if slot == "hat" else GLASSES_BUST
        return m if canvas == "bust" else compose(FULL_HEAD_OF_BUST, m)
    if slot in ("outfit", "neck", "pants") and not part.startswith(("sleeve", "leg")):
        return TORSO_BUST if canvas == "bust" else TORSO_FULL
    if part.startswith("sleeve-"):
        return arm(part.split("-")[1], canvas)
    if slot == "prop":
        return arm("right", canvas)
    if part.startswith("leg-"):
        return leg(part.split("-")[1])
    if slot == "shoes":
        return shoe(part)
    if slot == "background":
        return BACKGROUND_BUST if canvas == "bust" else IDENTITY
    raise ValueError((slot, part, canvas))
