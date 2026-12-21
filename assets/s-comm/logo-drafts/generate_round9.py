# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round nine: E2 (Full Burst) and E3 (Sunburst) simplified for small icons.
# Fewer, heavier rays; bigger stars; a bigger slice; a heavier frame with no
# inner rule; three seeds or none; no sheen.
# Usage: python3 generate_round9.py <output folder>
import math
import os
import sys

from generate_round5 import f, hexp, poly, palette, seed

logos = {}
CX = 128


def doc(p, body, defs="", ground=True):
    bg = f'<rect width="256" height="256" fill="url(#{p}bg)"/>' if ground else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            f'<defs>{palette(p)}{defs}</defs>{bg}{body}</svg>')


def red_defs(p, sy, R):
    return (f'<radialGradient id="{p}redR2" gradientUnits="userSpaceOnUse" cx="{CX}" cy="{f(sy)}" r="{f(R)}">'
            f'<stop offset="0" stop-color="#F0485D"/><stop offset="0.7" stop-color="#D01D38"/>'
            f'<stop offset="1" stop-color="#A3122A"/></radialGradient>')


def frame(p, r=120, edge=11):
    """A heavier gold hexagon frame, no inner rule."""
    return (poly(hexp(CX, 128, r), f"url(#{p}gold)") +
            poly(hexp(CX, 128, r - edge), f"url(#{p}onyx)"))


def clip_inside(p, r):
    return f'<clipPath id="{p}in"><polygon points="{" ".join(f"{f(x)},{f(y)}" for x, y in hexp(CX, 128, r))}"/></clipPath>'


def slice_(p, sy, R, rind=16, seeds=3):
    b = (f'<path d="M{f(CX-R)},{f(sy)} A{f(R)},{f(R)} 0 0 0 {f(CX+R)},{f(sy)} Z" fill="#020102" '
         f'stroke="url(#{p}gold)" stroke-width="3"/>')
    r = R - rind
    b += f'<path d="M{f(CX-r)},{f(sy)} A{f(r)},{f(r)} 0 0 0 {f(CX+r)},{f(sy)} Z" fill="url(#{p}redR2)"/>'
    b += (f'<line x1="{f(CX-R-4)}" y1="{f(sy)}" x2="{f(CX+R+4)}" y2="{f(sy)}" '
          f'stroke="url(#{p}gold)" stroke-width="4.5" stroke-linecap="round"/>')
    spots = {3: [(60, .5), (90, .62), (120, .5)], 0: []}[seeds]
    for (a, rr) in spots:
        x = CX + r * rr * math.cos(math.radians(a))
        y = sy + r * rr * math.sin(math.radians(a))
        b += seed(x, y, a + 90, r / 48)
    return b


def stars(p, P, size, halo=4.5):
    b = ""
    for (x, y) in P:
        b += poly(hexp(x, y, size + halo), "#070508")
        b += poly(hexp(x, y, size), f"url(#{p}gold)")
    return b


def line_rays(p, sy, n, length, w):
    b = ""
    for k in range(1, n):
        a = math.radians(-180 + 180 / n * k)
        b += (f'<line x1="{CX}" y1="{f(sy)}" x2="{f(CX + length*math.cos(a))}" y2="{f(sy + length*math.sin(a))}" '
              f'stroke="url(#{p}gold)" stroke-width="{w}" stroke-linecap="round"/>')
    return b


def beams(p, sy, n, length, half_w, opacity):
    b = ""
    for k in range(1, n):
        a = -180 + 180 / n * k
        l, r = math.radians(a - half_w), math.radians(a + half_w)
        b += poly([(CX, sy), (CX + length * math.cos(l), sy + length * math.sin(l)),
                   (CX + length * math.cos(r), sy + length * math.sin(r))],
                  f"url(#{p}gold)", fill_opacity=opacity)
    return b


def row(sy, gap, lift):
    return [(CX - gap, sy - lift), (CX, sy - lift), (CX + gap, sy - lift)]


def arc(sy, rad, spread):
    return [(CX + rad * math.cos(math.radians(a)), sy + rad * math.sin(math.radians(a)))
            for a in (-90 - spread / 2, -90, -90 + spread / 2)]


SY, R = 124, 86  # a bigger slice than E2/E3 (78)

# S1. Full Burst, simple: nine heavier rays, bigger stars in a row, three seeds
p = "s1"
b = frame(p) + f'<g clip-path="url(#{p}in)">{line_rays(p, SY, 10, 96, 3.6)}</g>'
b += stars(p, row(SY, 34, 46), 8)
b += slice_(p, SY, R)
logos["s1-burst-simple"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# S2. Full Burst, minimal: seven bold rays, no seeds
p = "s2"
b = frame(p) + f'<g clip-path="url(#{p}in)">{line_rays(p, SY, 8, 96, 5)}</g>'
b += stars(p, row(SY, 36, 48), 9.5)
b += slice_(p, SY, R, seeds=0)
logos["s2-burst-minimal"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# S3. Sunburst, simple: nine broad beams, stars on an arc, three seeds
p = "s3"
b = frame(p) + f'<g clip-path="url(#{p}in)">{beams(p, SY, 10, 110, 4.2, 0.7)}</g>'
b += stars(p, arc(SY, 50, 84), 8)
b += slice_(p, SY, R)
logos["s3-beam-simple"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# S4. Sunburst, minimal: five wide beams, no seeds
p = "s4"
b = frame(p) + f'<g clip-path="url(#{p}in)">{beams(p, SY, 6, 110, 7.5, 0.75)}</g>'
b += stars(p, arc(SY, 52, 90), 9.5)
b += slice_(p, SY, R, seeds=0)
logos["s4-beam-minimal"] = doc(p, b, red_defs(p, SY, R) + clip_inside(p, 108))

# S5/S6. The hexagon is the icon: no square behind it, the corners clear, so
# the whole silhouette is the hexagon. For favicons and the smallest sizes.
SY2, R2 = 128, 92
p = "s5"
b = poly(hexp(CX, 128, 127), f"url(#{p}gold)") + poly(hexp(CX, 128, 115), f"url(#{p}onyx)")
b += f'<g clip-path="url(#{p}in)">{line_rays(p, SY2, 8, 110, 6)}</g>'
b += stars(p, row(SY2, 38, 50), 10.5)
b += slice_(p, SY2, R2, rind=17, seeds=0)
logos["s5-burst-hex-only"] = doc(p, b, red_defs(p, SY2, R2) + clip_inside(p, 114), ground=False)

p = "s6"
b = poly(hexp(CX, 128, 127), f"url(#{p}gold)") + poly(hexp(CX, 128, 115), f"url(#{p}onyx)")
b += f'<g clip-path="url(#{p}in)">{beams(p, SY2, 6, 120, 8, 0.75)}</g>'
b += stars(p, arc(SY2, 56, 92), 10.5)
b += slice_(p, SY2, R2, rind=17, seeds=0)
logos["s6-beam-hex-only"] = doc(p, b, red_defs(p, SY2, R2) + clip_inside(p, 114), ground=False)

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
