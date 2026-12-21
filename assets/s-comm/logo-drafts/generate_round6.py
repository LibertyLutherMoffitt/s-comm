# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round six: iterations on round five's Cameo, with a round slice: the rind
# is a semicircle, not half a hexagon. The hexagon stays in the frame.
# Usage: python3 generate_round6.py <output folder>
import math
import os
import sys

from generate_round5 import f, hexp, poly, seed, svg

logos = {}
cx = 128


def semi(cx, cy, r, fill, **kw):
    a = " ".join(f'{k.replace("_", "-")}="{v}"' for k, v in kw.items())
    return (f'<path d="M{f(cx-r)},{f(cy)} A{f(r)},{f(r)} 0 0 0 {f(cx+r)},{f(cy)} Z" '
            f'fill="{fill}" {a}/>')


def frame(p, flat=True, r=116):
    """Gold hexagon frame with an onyx field and a fine inner rule."""
    b = poly(hexp(cx, 128, r, flat), f"url(#{p}gold)")
    b += poly(hexp(cx, 128, r - 7, flat), f"url(#{p}onyx)")
    b += poly(hexp(cx, 128, r - 15, flat), "none", stroke=f"url(#{p}gold)",
              stroke_width=1, stroke_opacity="0.55")
    return b


def slice_(p, sy, R, rind=13, seeds=None, cut_ext=6, sheen=True):
    """Round half slice, flat side up: black rind, gold rim, crimson flesh."""
    b = semi(cx, sy, R, "#020102", stroke=f"url(#{p}gold)", stroke_width=2)
    if sheen:
        # a soft highlight along the rind, lower left
        b += (f'<path d="M{f(cx-R+5)},{f(sy+14)} A{f(R-5)},{f(R-5)} 0 0 0 {f(cx-R*0.42)},{f(sy+R*0.84)}" '
              f'fill="none" stroke="#2E2732" stroke-width="2.5" stroke-linecap="round"/>')
    b += semi(cx, sy, R - rind, f"url(#{p}redR2)")
    b += (f'<line x1="{f(cx-R-cut_ext)}" y1="{f(sy)}" x2="{f(cx+R+cut_ext)}" y2="{f(sy)}" '
          f'stroke="url(#{p}gold)" stroke-width="2.5" stroke-linecap="round"/>')
    for (a, rr) in seeds or [(40, .5), (65, .62), (90, .5), (115, .62), (140, .5), (90, .22)]:
        x = cx + (R - rind) * rr * math.cos(math.radians(a))
        y = sy + (R - rind) * rr * math.sin(math.radians(a))
        b += seed(x, y, a + 90, (R - rind) / 70)
    return b


def red_defs(p, sy, R):
    # crimson lit from the centre of the cut, in user space
    return (f'<radialGradient id="{p}redR2" gradientUnits="userSpaceOnUse" cx="{cx}" cy="{f(sy)}" r="{f(R)}">'
            f'<stop offset="0" stop-color="#F0485D"/><stop offset="0.65" stop-color="#CF1C37"/>'
            f'<stop offset="1" stop-color="#9C0F25"/></radialGradient>')


def star_arc(p, sy, rad, n=5, spread=120, big=4.4, small=2.9):
    b = ""
    for k in range(n):
        a = math.radians(-90 - spread / 2 + spread / (n - 1) * k)
        x, y = cx + rad * math.cos(a), sy + rad * math.sin(a)
        r = big if k == n // 2 else small
        b += poly(hexp(x, y, r), f"url(#{p}gold)")
    return b


# C1. Cameo, round: round five's Cameo with a round slice
p, sy, R = "c1", 124, 82
b = frame(p) + slice_(p, sy, R) + star_arc(p, sy + 8, 52)
logos["c1-cameo-round"] = svg(p, b, red_defs(p, sy, R))

# C2. Upright Cameo: the frame turned to a pointed hexagon, the slice set high
p, sy, R = "c2", 120, 78
b = frame(p, flat=False, r=118) + slice_(p, sy, R) + star_arc(p, sy + 6, 48)
logos["c2-upright-cameo"] = svg(p, b, red_defs(p, sy, R))

# C3. Full Moon: a dotted gold arc completes the slice into a whole circle
p, sy, R = "c3", 132, 78
b = frame(p)
for k in range(11):
    a = math.radians(-180 + 180 / 10 * k)
    x, y = cx + R * math.cos(a), sy + R * math.sin(a)
    if 0 < k < 10:
        b += poly(hexp(x, y, 4.6 if k == 5 else 2.6), f"url(#{p}gold)")
b += slice_(p, sy, R, cut_ext=0)
logos["c3-full-moon"] = svg(p, b, red_defs(p, sy, R))

# C4. Horizon: a larger slice, the gold cut runs to the frame like a horizon,
#     one gold hexagon rising above it
p, sy, R = "c4", 118, 86
b = frame(p)
b += poly(hexp(cx, 82, 13), f"url(#{p}gold)")
b += poly(hexp(cx, 82, 7), "#0A0709")
b += slice_(p, sy, R, rind=14, cut_ext=10,
            seeds=[(35, .52), (62, .64), (90, .52), (118, .64), (145, .52), (90, .2)])
logos["c4-horizon"] = svg(p, b, red_defs(p, sy, R))

# C5. Medallion: a beaded inner rule, like a struck coin, and a single star
p, sy, R = "c5", 126, 78
b = poly(hexp(cx, 128, 116, True), f"url(#{p}gold)")
b += poly(hexp(cx, 128, 109, True), f"url(#{p}onyx)")
P = hexp(cx, 128, 99, True)
for k in range(6):
    a0, a1 = P[k], P[(k + 1) % 6]
    for t in range(9):
        u = t / 9
        b += (f'<circle cx="{f(a0[0]+(a1[0]-a0[0])*u)}" cy="{f(a0[1]+(a1[1]-a0[1])*u)}" '
              f'r="1.6" fill="url(#{p}gold)"/>')
b += slice_(p, sy, R)
b += poly(hexp(cx, 82, 7), f"url(#{p}gold)")
logos["c5-medallion"] = svg(p, b, red_defs(p, sy, R))

# C6. Sunrise: fine gold rays fan out from the cut, like an imperial sunburst
p, sy, R = "c6", 132, 78
b = frame(p)
for k in range(13):
    a = math.radians(-180 + 180 / 12 * (k))
    if k in (0, 12):
        continue
    r0, r1 = 30, (84 if k % 2 == 0 else 70)
    b += (f'<line x1="{f(cx + r0*math.cos(a))}" y1="{f(sy + r0*math.sin(a))}" '
          f'x2="{f(cx + r1*math.cos(a))}" y2="{f(sy + r1*math.sin(a))}" '
          f'stroke="url(#{p}gold)" stroke-width="{2.2 if k % 2 == 0 else 1.2}" stroke-linecap="round"/>')
b += poly(hexp(cx, sy - 16, 9), f"url(#{p}gold)")
b += slice_(p, sy, R)
logos["c6-sunrise"] = svg(p, b, red_defs(p, sy, R))

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
