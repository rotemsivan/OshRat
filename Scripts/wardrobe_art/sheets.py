"""The contact sheets `make_wardrobe_art.py --sheet` writes: every design on
the Bare rat, full body (resting and waving) and bust."""

from preview import Composer, sheet
import wardrobe

SAMPLE = ["#D9433C", "#2C3E6B", "#F4F2EC", "#3C8A50", "#D9A63A", "#2A2830", "#B9A3D9", "#8EC3E8"]
TRIM = ["#F4F2EC", "#D9A63A", "#2C3E6B", "#D9433C"]


def build():
    comp = Composer()
    out = {}
    for slot, designs in wardrobe.pieces().items():
        full, bust = [], []
        for i, d in enumerate(designs):
            outfit = {slot: (d, SAMPLE[i % len(SAMPLE)], TRIM[i % len(TRIM)])}
            full.append(comp.rat(outfit, "full", arm_right=-135 if i % 2 else 0))
            if slot not in ("pants", "shoes"):
                bust.append(comp.rat(outfit, "bust", arm_right=-135 if i % 2 else 0))
        out[f"{slot}-full"] = sheet(full, 6, 360, 660, 0.45)
        if bust:
            out[f"{slot}-bust"] = sheet(bust, 6, 400, 520, 0.45)
    return out
