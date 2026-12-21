# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round four: bolder, sleek and minimal. Black rind (no green), hexagons,
# dark imperial palette: deep plum ground, onyx, crimson, a little gold.
# Usage: python3 generate_round4.py <output folder>
import math
import os
import sys

GROUND = "#160D1A"   # deep imperial plum
ONYX = "#050405"     # the rind
CRIMSON = "#D11F3A"  # the flesh
CRIMSON_DK = "#8A1022"
GOLD = "#D2AE5C"

logos = {}


def f(x):
    return f"{x:.2f}".rstrip("0").rstrip(".")


def pts(P):
    return " ".join(f"{f(x)},{f(y)}" for x, y in P)


def hexp(cx, cy, r, flat=False):
    off = 0 if flat else -90
    return [(cx + r * math.cos(math.radians(off + 60 * k)),
             cy + r * math.sin(math.radians(off + 60 * k))) for k in range(6)]


def poly(P, fill, extra=""):
    return f'<polygon points="{pts(P)}" fill="{fill}" {extra}/>'


def svg(body, defs=""):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            f'<defs>{defs}</defs><rect width="256" height="256" fill="{GROUND}"/>{body}</svg>')


def line(x1, y1, x2, y2, w=2.5, col=GOLD):
    return (f'<line x1="{f(x1)}" y1="{f(y1)}" x2="{f(x2)}" y2="{f(y2)}" '
            f'stroke="{col}" stroke-width="{w}" stroke-linecap="round"/>')


def half_flat(cx, cy, r):
    """Lower half of a flat-top hexagon (the cut along its middle)."""
    P = hexp(cx, cy, r, flat=True)
    return [P[0], P[1], P[2], P[3]]


def half_pointy(cx, cy, r):
    """Lower half of a pointed hexagon, cut straight across its middle."""
    w = r * math.sqrt(3) / 2
    return [(cx - w, cy), (cx - w, cy + r / 2), (cx, cy + r), (cx + w, cy + r / 2), (cx + w, cy)]


# 1. Hex Cut: an onyx hexagon, its lower half cut open to the crimson
cx, cy, r = 128, 128, 100
b = poly(hexp(cx, cy, r), ONYX)
b += poly(half_pointy(cx, cy + 2, r - 18), CRIMSON)
b += line(cx - r * 0.866, cy, cx + r * 0.866, cy, 3)
for x, y in [(106, 154), (150, 154), (128, 180)]:
    b += poly(hexp(x, y, 6), ONYX)
logos["m1-hex-cut"] = svg(b)

# 2. Negative Seed: a bold half-hexagon slice, one seed cut clean through
cx, cy, r = 128, 92, 96
b = poly(half_flat(cx, cy, r), ONYX)
b += poly(half_flat(cx, cy, r - 18), CRIMSON)
b += poly(hexp(128, 128, 15), GROUND)
b += line(cx - r, cy, cx + r, cy, 3)
logos["m2-negative-seed"] = svg(b)

# 3. Crowned Slice: three gold hexagons rise over the cut like a crown
cx, cy, r = 128, 124, 100
b = poly(half_flat(cx, cy, r), ONYX)
b += poly(half_flat(cx, cy, r - 18), CRIMSON)
b += poly(hexp(92, 98, 10), GOLD) + poly(hexp(128, 80, 14), GOLD) + poly(hexp(164, 98, 10), GOLD)
b += line(cx - r, cy, cx + r, cy, 3)
logos["m3-crowned-slice"] = svg(b)

# 4. Hex Seal: onyx rind, a gold hairline, crimson core, one gold seed
cx, cy = 128, 128
b = poly(hexp(cx, cy, 104), ONYX)
b += f'<polygon points="{pts(hexp(cx, cy, 86))}" fill="none" stroke="{GOLD}" stroke-width="2"/>'
b += poly(hexp(cx, cy, 79), CRIMSON)
b += poly(hexp(cx, cy, 14), GOLD)
logos["m4-hex-seal"] = svg(b)

# 5. Diagonal Cut: the hexagon sliced on a slant, crimson below the blade
cx, cy, r = 128, 128, 104
d = f'<clipPath id="m5c"><polygon points="{pts(hexp(cx, cy, r - 18))}"/></clipPath>'
b = poly(hexp(cx, cy, r), ONYX)
b += f'<polygon clip-path="url(#m5c)" points="0,172 256,92 256,256 0,256" fill="{CRIMSON}"/>'
# the blade: the cut line, carried across the whole hexagon
x0, x1 = cx - r * 0.866, cx + r * 0.866
y_at = lambda x: 172 - (172 - 92) * x / 256
b += line(x0, y_at(x0), x1, y_at(x1), 3)
for x, y, a in [(122, 172, -17), (150, 186, -17)]:
    b += (f'<ellipse cx="{x}" cy="{y}" rx="3.2" ry="6.2" transform="rotate({a} {x} {y})" fill="{ONYX}"/>')
logos["m5-diagonal-cut"] = svg(b, d)

# 6. Wedge in Gold: a single triangular wedge inside a fine gold hexagon
cx, cy = 128, 128
b = f'<polygon points="{pts(hexp(cx, cy, 108))}" fill="none" stroke="{GOLD}" stroke-width="2.5"/>'
T = [(70, 92), (186, 92), (128, 192)]
b += poly(T, ONYX, 'stroke="#050405" stroke-width="4" stroke-linejoin="round"')
b += poly([(86, 108), (170, 108), (128, 180)], CRIMSON)
for x, y in [(116, 128), (140, 128), (128, 150)]:
    b += poly(hexp(x, y, 4.5), ONYX)
logos["m6-wedge-in-gold"] = svg(b)

# 7. Shard: the hexagon as a cube: onyx top, crimson faces, gold seams
cx, cy, r = 128, 128, 104
V = hexp(cx, cy, r)
C = (cx, cy)
b = poly([V[0], V[1], C, V[5]], ONYX)
b += poly([V[5], C, V[3], V[4]], CRIMSON)
b += poly([C, V[1], V[2], V[3]], CRIMSON_DK)
b += line(V[5][0], V[5][1], cx, cy, 2.5) + line(cx, cy, V[1][0], V[1][1], 2.5) + line(cx, cy, V[3][0], V[3][1], 1.5)
logos["m7-shard"] = svg(b)

# 8. The Missing Slice: a hexagonal melon, one wedge pulled out of it
cx, cy, r = 124, 134, 92
V = hexp(cx, cy, r)
b = ""
for k in range(6):
    a, c2 = V[k], V[(k + 1) % 6]
    ox = oy = 0
    if k == 0:  # the upper-right wedge is lifted out along its middle
        mid = math.radians(-60)
        ox, oy = 18 * math.cos(mid), 18 * math.sin(mid)
    t = (cx + ox, cy + oy)
    A = (a[0] + ox, a[1] + oy)
    B = (c2[0] + ox, c2[1] + oy)
    kk = 0.80
    b += poly([t, A, B], ONYX)
    b += poly([t, (t[0] + (A[0] - t[0]) * kk, t[1] + (A[1] - t[1]) * kk),
               (t[0] + (B[0] - t[0]) * kk, t[1] + (B[1] - t[1]) * kk)], CRIMSON)
    if k == 0:
        sx = t[0] + ((A[0] + B[0]) / 2 - t[0]) * 0.45
        sy = t[1] + ((A[1] + B[1]) / 2 - t[1]) * 0.45
        b += poly(hexp(sx, sy, 6), ONYX)
# a gold hairline where the wedge was cut away
b += line(cx, cy, V[0][0], V[0][1], 2) + line(cx, cy, V[1][0], V[1][1], 2)
logos["m8-missing-slice"] = svg(b)

# 9. Dome: the slice turned over into an imperial dome, a gold hexagon finial
cx, cy, r = 128, 188, 92
P = hexp(cx, cy, r, flat=True)
upper = lambda rr: [hexp(cx, cy, rr, flat=True)[i] for i in (3, 4, 5, 0)]
b = poly(upper(r), ONYX) + poly(upper(r - 16), CRIMSON)
b += line(cx - r - 4, cy, cx + r + 4, cy, 3)
b += line(cx, cy - r * 0.866, cx, cy - r * 0.866 - 14, 2.5)
b += poly(hexp(cx, cy - r * 0.866 - 26, 11), GOLD)
logos["m9-dome"] = svg(b)

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
