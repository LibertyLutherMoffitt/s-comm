# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round seven: the Upright Cameo's spacing (round six, C2) with three
# hexagonal stars that give off rays, as in C6 Sunrise.
# Usage: python3 generate_round7.py <output folder>
import math
import os
import sys

from generate_round5 import f, hexp, poly, svg
from generate_round6 import frame, slice_, red_defs, cx

logos = {}
SY, R = 120, 78  # C2's slice


def burst(p, x, y, r, rays=12, r0=None, r1=None, alt=None, arc=None, w=1.3):
    """A gold hexagon star with fine rays around it.
    arc=(a0, a1) limits the rays to that span of angles (0 = right, -90 = up)."""
    r0 = r0 or r * 1.7
    r1 = r1 or r * 3.2
    b = ""
    a0, a1 = arc or (0, 360)
    full = arc is None
    count = rays if full else rays + 1
    for k in range(count):
        a = math.radians(a0 + (a1 - a0) * k / (rays if full else rays))
        long_ = k % 2 == 0
        rr1 = r1 if long_ or alt is None else alt
        b += (f'<line x1="{f(x + r0*math.cos(a))}" y1="{f(y + r0*math.sin(a))}" '
              f'x2="{f(x + rr1*math.cos(a))}" y2="{f(y + rr1*math.sin(a))}" '
              f'stroke="url(#{p}gold)" stroke-width="{w if long_ else w*0.7}" stroke-linecap="round"/>')
    b += poly(hexp(x, y, r), f"url(#{p}gold)")
    return b


def three(rad=48, spread=80, y_off=6):
    out = []
    for k in range(3):
        a = math.radians(-90 - spread / 2 + spread / 2 * k)
        out.append((cx + rad * math.cos(a), SY + y_off + rad * math.sin(a)))
    return out


def base(p):
    return frame(p, flat=False, r=118) + slice_(p, SY, R)


# D1. Three Suns: three stars in an arc, each in a full ring of rays
p = "d1"
b = base(p)
(l, m, r_) = three(rad=56, spread=96, y_off=8)
b += burst(p, *l, 4, rays=12, alt=9, r1=12.5) + burst(p, *r_, 4, rays=12, alt=9, r1=12.5)
b += burst(p, *m, 5.8, rays=16, alt=13.5, r1=19)
logos["d1-three-suns"] = svg(p, b, red_defs(p, SY, R))

# D2. Rising: rays only on the upper side, as if the stars rise over the cut
p = "d2"
b = base(p)
(l, m, r_) = three()
b += burst(p, *l, 4.4, rays=6, arc=(-160, -20), alt=11, r1=15)
b += burst(p, *r_, 4.4, rays=6, arc=(-160, -20), alt=11, r1=15)
b += burst(p, *m, 6.2, rays=8, arc=(-165, -15), alt=16, r1=23)
logos["d2-rising"] = svg(p, b, red_defs(p, SY, R))

# D3. Tiara: the three stars in a straight row, the centre one raised and
#     carrying long rays, the outer two smaller with short rays
p = "d3"
b = base(p)
b += burst(p, 86, 96, 3.8, rays=10, alt=9, r1=12)
b += burst(p, 170, 96, 3.8, rays=10, alt=9, r1=12)
b += burst(p, cx, 76, 6.4, rays=16, alt=17, r1=25)
logos["d3-tiara"] = svg(p, b, red_defs(p, SY, R))

# D4. Glory: one shared fan of rays behind all three, like C6, with the
#     three hexagon stars standing on it
p = "d4"
b = frame(p, flat=False, r=118)
for k in range(1, 12):
    a = math.radians(-180 + 180 / 12 * k)
    r0, r1 = 34, (70 if k % 2 == 0 else 58)
    b += (f'<line x1="{f(cx + r0*math.cos(a))}" y1="{f(SY + r0*math.sin(a))}" '
          f'x2="{f(cx + r1*math.cos(a))}" y2="{f(SY + r1*math.sin(a))}" '
          f'stroke="url(#{p}gold)" stroke-width="{1.9 if k % 2 == 0 else 1}" stroke-linecap="round"/>')
(l, m, r_) = three(rad=44, spread=90)
for (x, y), rr in ((l, 4.4), (m, 6.4), (r_, 4.4)):
    b += poly(hexp(x, y, rr + 2.5), "#060407")  # a dark halo so the star sits on the rays
    b += poly(hexp(x, y, rr), f"url(#{p}gold)")
b += slice_(p, SY, R)
logos["d4-glory"] = svg(p, b, red_defs(p, SY, R))

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
