# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round ten: the round-nine small-size marks with exactly thirteen rays and
# three hexagonal stars. Rays fan from the slice behind the stars.
# Usage: python3 generate_round10.py <output folder>
import math
import os
import sys

from generate_round5 import hexp, poly
from generate_round9 import CX, doc, red_defs, frame, clip_inside, slice_, stars

RAYS = 13
STEP = 180 / (RAYS + 1)  # 12.86 degrees; the middle ray is vertical
logos = {}


def ray_angles():
    return [-180 + STEP * k for k in range(1, RAYS + 1)]


def line_rays(p, sy, length, w):
    return "".join(
        f'<line x1="{CX}" y1="{sy}" x2="{CX + length*math.cos(math.radians(a)):.2f}" '
        f'y2="{sy + length*math.sin(math.radians(a)):.2f}" stroke="url(#{p}gold)" '
        f'stroke-width="{w}" stroke-linecap="round"/>' for a in ray_angles())


def beams(p, sy, length, half_w, opacity):
    b = ""
    for a in ray_angles():
        l, r = math.radians(a - half_w), math.radians(a + half_w)
        b += poly([(CX, sy), (CX + length * math.cos(l), sy + length * math.sin(l)),
                   (CX + length * math.cos(r), sy + length * math.sin(r))],
                  f"url(#{p}gold)", fill_opacity=opacity)
    return b


def on_rays(sy, rad, steps):
    """Three stars sitting on rays: the vertical one and the rays `steps` either side."""
    return [(CX + rad * math.cos(math.radians(-90 + d * STEP * steps)),
             sy + rad * math.sin(math.radians(-90 + d * STEP * steps))) for d in (-1, 0, 1)]


def row(sy, gap, lift):
    return [(CX - gap, sy - lift), (CX, sy - lift), (CX + gap, sy - lift)]


SY, R = 124, 86

# U1. Thirteen fine rays, stars in a row, three seeds
p = "u1"
b = frame(p) + f'<g clip-path="url(#{p}in)">{line_rays(p, SY, 96, 2.8)}</g>'
b += stars(p, row(SY, 34, 46), 8) + slice_(p, SY, R)
logos["u1-13-rays-row"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# U2. Thirteen rays, each star riding a ray, no seeds
p = "u2"
b = frame(p) + f'<g clip-path="url(#{p}in)">{line_rays(p, SY, 96, 3.4)}</g>'
b += stars(p, on_rays(SY, 54, 3), 9) + slice_(p, SY, R, seeds=0)
logos["u2-13-rays-on-ray"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# U3. Thirteen beams, stars riding beams, three seeds
p = "u3"
b = frame(p) + f'<g clip-path="url(#{p}in)">{beams(p, SY, 110, 3.2, 0.72)}</g>'
b += stars(p, on_rays(SY, 54, 3), 8.5) + slice_(p, SY, R)
logos["u3-13-beams"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# U4. Thirteen beams, bigger stars in a row, no seeds
p = "u4"
b = frame(p) + f'<g clip-path="url(#{p}in)">{beams(p, SY, 110, 3.6, 0.75)}</g>'
b += stars(p, row(SY, 36, 48), 9.5) + slice_(p, SY, R, seeds=0)
logos["u4-13-beams-row"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# U5/U6. Hexagon only (clear corners), for favicons
SY2, R2 = 128, 92
p = "u5"
b = poly(hexp(CX, 128, 127), f"url(#{p}gold)") + poly(hexp(CX, 128, 115), f"url(#{p}onyx)")
b += f'<g clip-path="url(#{p}in)">{line_rays(p, SY2, 110, 3.8)}</g>'
b += stars(p, on_rays(SY2, 58, 3), 10) + slice_(p, SY2, R2, rind=17, seeds=0)
logos["u5-13-rays-hex-only"] = doc(p, b, red_defs(p, SY2, R2) + clip_inside(p, 114), ground=False)

p = "u6"
b = poly(hexp(CX, 128, 127), f"url(#{p}gold)") + poly(hexp(CX, 128, 115), f"url(#{p}onyx)")
b += f'<g clip-path="url(#{p}in)">{beams(p, SY2, 120, 3.8, 0.78)}</g>'
b += stars(p, on_rays(SY2, 58, 3), 10) + slice_(p, SY2, R2, rind=17, seeds=0)
logos["u6-13-beams-hex-only"] = doc(p, b, red_defs(p, SY2, R2) + clip_inside(p, 114), ground=False)

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
