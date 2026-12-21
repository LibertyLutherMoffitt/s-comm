# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round eight: the Upright Cameo with rays shooting out of the watermelon
# itself, behind three equal hexagon stars in the foreground.
# Usage: python3 generate_round8.py <output folder>
import math
import os
import sys

from generate_round5 import f, hexp, poly, svg
from generate_round6 import frame, slice_, red_defs, cx

logos = {}
SY, R = 120, 78   # the Upright Cameo's slice
STAR = 5.6        # every star the same size


def inside(p, body):
    """Keep rays inside the frame's fine inner rule."""
    clip = f'<clipPath id="{p}in"><polygon points="{" ".join(f"{f(x)},{f(y)}" for x, y in hexp(cx, 128, 99, False))}"/></clipPath>'
    return clip + f'<g clip-path="url(#{p}in)">{body}</g>'


def stars(p, P, halo="#070508"):
    b = ""
    for (x, y) in P:
        b += poly(hexp(x, y, STAR + 3.2), halo)        # keeps the rays behind
        b += poly(hexp(x, y, STAR), f"url(#{p}gold)")
    return b


def arc(rad, spread, y_off=0):
    return [(cx + rad * math.cos(math.radians(a)), SY + y_off + rad * math.sin(math.radians(a)))
            for a in (-90 - spread / 2, -90, -90 + spread / 2)]


def line_rays(p, n, r0, long_, short, w=(1.9, 1.0)):
    """Rays fanning up out of the centre of the cut."""
    b = ""
    for k in range(1, n):
        a = math.radians(-180 + 180 / n * k)
        r1 = long_ if k % 2 == 0 else short
        b += (f'<line x1="{f(cx + r0*math.cos(a))}" y1="{f(SY + r0*math.sin(a))}" '
              f'x2="{f(cx + r1*math.cos(a))}" y2="{f(SY + r1*math.sin(a))}" '
              f'stroke="url(#{p}gold)" stroke-width="{w[0] if k % 2 == 0 else w[1]}" stroke-linecap="round"/>')
    return b


def wedge_rays(p, n, r1, half_w=2.2, opacity=0.5):
    """Tapered rays, each a thin wedge whose point sits on the cut."""
    b = ""
    for k in range(1, n):
        a = -180 + 180 / n * k
        l = math.radians(a - half_w)
        r_ = math.radians(a + half_w)
        b += poly([(cx, SY), (cx + r1 * math.cos(l), SY + r1 * math.sin(l)),
                   (cx + r1 * math.cos(r_), SY + r1 * math.sin(r_))],
                  f"url(#{p}gold)", fill_opacity=opacity)
    return b


# E1. Glory: fine rays rise out of the slice, three equal stars on an arc
p = "e1"
b = frame(p, flat=False, r=118)
b += inside(p, line_rays(p, 12, 3, 72, 58))
b += stars(p, arc(46, 90, 2))
b += slice_(p, SY, R)
logos["e1-glory"] = svg(p, b, red_defs(p, SY, R))

# E2. Full Burst: denser, longer rays reaching for the frame; stars in a row
p = "e2"
b = frame(p, flat=False, r=118)
b += inside(p, line_rays(p, 18, 3, 86, 66, (1.6, 0.9)))
b += stars(p, [(cx - 34, 80), (cx, 80), (cx + 34, 80)])
b += slice_(p, SY, R)
logos["e2-full-burst"] = svg(p, b, red_defs(p, SY, R))

# E3. Sunburst: tapered gold beams, like an old engraved sunrise
p = "e3"
b = frame(p, flat=False, r=118)
b += inside(p, wedge_rays(p, 14, 84, 2.4, 0.55))
b += stars(p, arc(48, 84, 2))
b += slice_(p, SY, R)
logos["e3-sunburst"] = svg(p, b, red_defs(p, SY, R))

# E4. Crown of Light: the three stars sit right on the tips of the three
#     longest rays, as if the rays carry them up out of the melon
p = "e4"
b = frame(p, flat=False, r=118)
b += inside(p, line_rays(p, 12, 3, 62, 48))
tips = []
for a in (-135, -90, -45):
    tips.append((cx + 66 * math.cos(math.radians(a)), SY + 66 * math.sin(math.radians(a))))
b += stars(p, tips)
b += slice_(p, SY, R)
logos["e4-crown-of-light"] = svg(p, b, red_defs(p, SY, R))

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
