# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round five: sleek, refined, classic. Builds on round four's Hex Seal,
# Wedge in Gold and Shard. Black rind (no green), hexagons, dark imperial:
# onyx, crimson and gold, with restrained gradients for polish.
# Usage: python3 generate_round5.py <output folder>
import math
import os
import sys

GROUND = "#120A16"
GROUND_HI = "#22142A"
SEED = "#0A0709"

logos = {}


def f(x):
    return f"{x:.2f}".rstrip("0").rstrip(".")


def pts(P):
    return " ".join(f"{f(x)},{f(y)}" for x, y in P)


def hexp(cx, cy, r, flat=False):
    off = 0 if flat else -90
    return [(cx + r * math.cos(math.radians(off + 60 * k)),
             cy + r * math.sin(math.radians(off + 60 * k))) for k in range(6)]


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def poly(P, fill, **kw):
    a = " ".join(f'{k.replace("_", "-")}="{v}"' for k, v in kw.items())
    return f'<polygon points="{pts(P)}" fill="{fill}" {a}/>'


def lin(id_, stops, x1=0, y1=0, x2=0, y2=1):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<linearGradient id="{id_}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">{s}</linearGradient>'


def rad(id_, stops, cx=0.5, cy=0.45, r=0.6):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return f'<radialGradient id="{id_}" cx="{cx}" cy="{cy}" r="{r}">{s}</radialGradient>'


def palette(p):
    """Shared gradients, prefixed so several SVGs can sit in one page."""
    return (
        rad(f"{p}bg", [(0, GROUND_HI), (1, GROUND)]) +
        # gold in user space: lines with a flat bounding box still get it
        '<linearGradient id="' + p + 'gold" gradientUnits="userSpaceOnUse" x1="0" y1="12" x2="0" y2="244">'
        '<stop offset="0" stop-color="#F7E4A6"/><stop offset="0.45" stop-color="#D6AE57"/>'
        '<stop offset="1" stop-color="#9E7426"/></linearGradient>' +
        lin(f"{p}onyx", [(0, "#2C2530"), (0.55, "#0B090C"), (1, "#040304")], 0, 0, 1, 1) +
        lin(f"{p}red", [(0, "#EC3B52"), (1, "#B3132C")]) +
        lin(f"{p}redDk", [(0, "#A6122A"), (1, "#6A0919")]) +
        rad(f"{p}redR", [(0, "#F0485D"), (0.7, "#C91A34"), (1, "#9C0F25")], 0.5, 0.5, 0.55)
    )


def svg(p, body, extra_defs=""):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            f'<defs>{palette(p)}{extra_defs}</defs>'
            f'<rect width="256" height="256" fill="url(#{p}bg)"/>{body}</svg>')


def seed(x, y, ang, s=1.0, fill=SEED):
    """A teardrop seed; ang points the tip (0 = up)."""
    w, h = 3.0 * s, 6.0 * s
    path = (f"M0,{-h} C{w*0.9},{-h*0.4} {w},{h*0.35} 0,{h*0.75} "
            f"C{-w},{h*0.35} {-w*0.9},{-h*0.4} 0,{-h} Z")
    return (f'<path d="{path}" fill="{fill}" '
            f'transform="translate({f(x)} {f(y)}) rotate({f(ang)})"/>')


# R1. Crown Jewel: the flesh cut like a gemstone, set in an onyx bezel
p = "r1"
cx, cy = 128, 128
b = poly(hexp(cx, cy, 114), "none", stroke=f"url(#{p}gold)", stroke_width=2)
b += poly(hexp(cx, cy, 106), f"url(#{p}onyx)")
b += poly(hexp(cx, cy, 88), "none", stroke=f"url(#{p}gold)", stroke_width=2.5)
outer, table = hexp(cx, cy, 84), hexp(cx, cy, 42)
shades = ["#F25A6C", "#E23149", "#BD1730", "#8F0D22", "#A8122A", "#D42540"]
for k in range(6):
    b += poly([table[k], outer[k], outer[(k + 1) % 6], table[(k + 1) % 6]], shades[k])
b += poly(table, f"url(#{p}redR)")
b += poly(table, "none", stroke="#F7E4A6", stroke_opacity="0.35", stroke_width=1)
for k in range(6):
    m = lerp(lerp(table[k], table[(k + 1) % 6], 0.5), lerp(outer[k], outer[(k + 1) % 6], 0.5), 0.5)
    b += seed(m[0], m[1], 60 * k + 30 + 180, 0.8)
logos["r1-crown-jewel"] = svg(p, b)

# R2. Imperial Seal: Hex Seal refined: bezel, gold ring, a ring of seeds
p = "r2"
b = poly(hexp(cx, cy, 116), "none", stroke=f"url(#{p}gold)", stroke_width=1.5)
b += poly(hexp(cx, cy, 108), f"url(#{p}onyx)")
for (x, y) in hexp(cx, cy, 99):
    b += f'<circle cx="{f(x)}" cy="{f(y)}" r="2.6" fill="url(#{p}gold)"/>'
b += poly(hexp(cx, cy, 88), f"url(#{p}gold)")
b += poly(hexp(cx, cy, 83), f"url(#{p}redR)")
for k in range(6):
    a = math.radians(-90 + 60 * k + 30)
    b += seed(cx + 48 * math.cos(a), cy + 48 * math.sin(a), 60 * k + 30 + 180, 1.15)
b += poly(hexp(cx, cy, 11), f"url(#{p}gold)")
logos["r2-imperial-seal"] = svg(p, b)

# R3. Golden Wedge: Wedge in Gold refined: a sixth of a hexagon in a double frame
p = "r3"
b = poly(hexp(cx, cy, 114), "none", stroke=f"url(#{p}gold)", stroke_width=3.5)
b += poly(hexp(cx, cy, 105), "none", stroke=f"url(#{p}gold)", stroke_width=1, stroke_opacity="0.6")
L, top = 132, 80
h = L * math.sqrt(3) / 2
T = [(cx - L / 2, top), (cx + L / 2, top), (cx, top + h)]
b += poly(T, f"url(#{p}onyx)", stroke="#050405", stroke_width=3, stroke_linejoin="round")
rind = 15
k = rind / h
Ti = [(cx - L / 2 * (1 - k) + 3, top + rind), (cx + L / 2 * (1 - k) - 3, top + rind), (cx, top + h - 5)]
b += poly(Ti, f"url(#{p}red)")
b += f'<line x1="{f(Ti[0][0])}" y1="{f(top+rind)}" x2="{f(Ti[1][0])}" y2="{f(top+rind)}" stroke="url(#{p}gold)" stroke-width="2"/>'
b += f'<line x1="{f(T[0][0]+10)}" y1="{top+4}" x2="{f(T[1][0]-10)}" y2="{top+4}" stroke="#3A3340" stroke-width="1.5" stroke-linecap="round"/>'
for (x, y) in [(110, 118), (146, 118), (128, 138), (128, 168)]:
    b += seed(x, y, 180, 0.95)
logos["r3-golden-wedge"] = svg(p, b)


def cube(p, cx, cy, r, edge=2.2, stripes=True, seeds=True, uid=""):
    V = hexp(cx, cy, r)
    C = (cx, cy)
    top = [V[0], V[1], C, V[5]]
    left = [V[5], C, V[3], V[4]]
    right = [C, V[1], V[2], V[3]]
    defs = f'<clipPath id="{p}{uid}top"><polygon points="{pts(top)}"/></clipPath>'
    b = poly(top, f"url(#{p}onyx)")
    if stripes:
        # the rind's stripes, onyx on onyx, running pole to pole
        bands = ""
        for t in (0.22, 0.5, 0.78):
            a0, a1 = lerp(V[5], V[0], t), lerp(C, V[1], t)
            bands += (f'<line x1="{f(a0[0])}" y1="{f(a0[1])}" x2="{f(a1[0])}" y2="{f(a1[1])}" '
                      f'stroke="#251F29" stroke-width="{f(r*0.09)}" stroke-linecap="round"/>')
        b += f'<g clip-path="url(#{p}{uid}top)">{bands}</g>'
    b += poly(left, f"url(#{p}red)") + poly(right, f"url(#{p}redDk)")
    if seeds:
        for (u, v) in [(0.35, 0.32), (0.65, 0.5), (0.35, 0.68)]:
            # place on the left face: from V5..C (u) and down (v)
            a = lerp(lerp(V[5], C, u), lerp(V[4], V[3], u), v)
            b += (f'<g transform="translate({f(a[0])} {f(a[1])}) skewY(30)">'
                  f'{seed(0, 0, 180, r/100*0.95)}</g>')
            a = lerp(lerp(C, V[1], 1 - u), lerp(V[3], V[2], 1 - u), v)
            b += (f'<g transform="translate({f(a[0])} {f(a[1])}) skewY(-30)">'
                  f'{seed(0, 0, 180, r/100*0.95, "#050304")}</g>')
    g = f"url(#{p}gold)"
    b += poly(V, "none", stroke=g, stroke_width=edge, stroke_linejoin="round")
    b += (f'<polyline points="{pts([V[5], C, V[1]])}" fill="none" stroke="{g}" stroke-width="{f(edge*0.85)}" stroke-linejoin="round"/>'
          f'<line x1="{cx}" y1="{cy}" x2="{f(V[3][0])}" y2="{f(V[3][1])}" stroke="{g}" stroke-width="{f(edge*0.6)}"/>')
    return defs, b


# R4. The Block: Shard refined: a cube of melon, striped onyx rind, gold edges
p = "r4"
d, b = cube(p, 128, 130, 102, 2.6)
logos["r4-the-block"] = svg(p, b, d)

# R5. Gyronny: the hexagon divided like a heraldic shield, onyx and crimson
p = "r5"
V = hexp(cx, cy, 102)
b = poly(hexp(cx, cy, 114), "none", stroke=f"url(#{p}gold)", stroke_width=1.5)
for k in range(6):
    fill = f"url(#{p}onyx)" if k % 2 == 0 else f"url(#{p}red)"
    b += poly([(cx, cy), V[k], V[(k + 1) % 6]], fill)
    if k % 2 == 1:
        m = lerp((cx, cy), lerp(V[k], V[(k + 1) % 6], 0.5), 0.6)
        b += seed(m[0], m[1], 60 * k + 30 + 180, 1.1)
for k in range(6):
    b += f'<line x1="{cx}" y1="{cy}" x2="{f(V[k][0])}" y2="{f(V[k][1])}" stroke="url(#{p}gold)" stroke-width="1.8"/>'
b += poly(V, "none", stroke=f"url(#{p}gold)", stroke_width=3, stroke_linejoin="round")
b += poly(hexp(cx, cy, 13), f"url(#{p}gold)") + poly(hexp(cx, cy, 7), "#0A0709")
logos["r5-gyronny"] = svg(p, b)

# R6. Triad: three cubes of melon stacked into one larger hexagon
p = "r6"
r = 50
d = ""
b = ""
for i, (x, y) in enumerate([(128, 128 - r), (128 - r * math.sqrt(3) / 2, 128 + r / 2), (128 + r * math.sqrt(3) / 2, 128 + r / 2)]):
    dd, bb = cube(p, x, y, r, 1.6, stripes=True, seeds=False, uid=str(i))
    d += dd
    b += bb
logos["r6-triad"] = svg(p, b, d)

# R7. Signet: an onyx hexagon stone with a wedge engraved in gold line
p = "r7"
b = poly(hexp(cx, cy, 112), f"url(#{p}gold)")
b += poly(hexp(cx, cy, 104), f"url(#{p}onyx)")
b += poly(hexp(cx, cy, 96), "none", stroke=f"url(#{p}gold)", stroke_width=1, stroke_opacity="0.55")
L, top = 120, 84
h = L * math.sqrt(3) / 2
T = [(cx - L / 2, top), (cx + L / 2, top), (cx, top + h)]
g = f"url(#{p}gold)"
b += poly(T, "#B3132C", stroke=g, stroke_width=3.5, stroke_linejoin="round", fill_opacity="0.22")
b += f'<line x1="{f(cx - L/2 + 16)}" y1="{top+15}" x2="{f(cx + L/2 - 16)}" y2="{top+15}" stroke="{g}" stroke-width="2.5" stroke-linecap="round"/>'
for (x, y) in [(112, 118), (144, 118), (128, 140), (128, 166)]:
    b += seed(x, y, 180, 0.9, fill="none").replace('fill="none"', f'fill="none" stroke="{g}" stroke-width="1.8"')
logos["r7-signet"] = svg(p, b)

# R8. Cameo: a half-hexagon slice set in an onyx field, under a gold arc of stars
p = "r8"
F = hexp(cx, cy, 116, flat=True)
b = poly(F, f"url(#{p}gold)")
b += poly(hexp(cx, cy, 109, flat=True), f"url(#{p}onyx)")
b += poly(hexp(cx, cy, 101, flat=True), "none", stroke=f"url(#{p}gold)", stroke_width=1, stroke_opacity="0.55")
sy, sr = 124, 82
S = hexp(cx, sy, sr, flat=True)
half = lambda rr: [hexp(cx, sy, rr, flat=True)[i] for i in (0, 1, 2, 3)]
b += poly(half(sr), "#020102", stroke=f"url(#{p}gold)", stroke_width=2, stroke_linejoin="round")
b += poly(half(sr - 13), f"url(#{p}red)")
b += f'<line x1="{cx-sr-6}" y1="{sy}" x2="{cx+sr+6}" y2="{sy}" stroke="url(#{p}gold)" stroke-width="2.5"/>'
for (x, y) in [(104, 142), (128, 150), (152, 142), (128, 174)]:
    b += seed(x, y, 180, 1.0)
for k in range(5):
    a = math.radians(-150 + 30 * k)
    x, y = cx + 52 * math.cos(a), sy + 8 + 52 * math.sin(a)
    rr = 4.2 if k == 2 else 2.8
    b += poly(hexp(x, y, rr), f"url(#{p}gold)")
logos["r8-cameo"] = svg(p, b)

# R9. Block in a Frame: the cube set inside a flat gold hexagon frame
p = "r9"
b = poly(hexp(cx, cy, 118, flat=True), "none", stroke=f"url(#{p}gold)", stroke_width=3)
b += poly(hexp(cx, cy, 110, flat=True), "none", stroke=f"url(#{p}gold)", stroke_width=1, stroke_opacity="0.55")
d, bb = cube(p, cx, cy, 82, 2.2)
b += bb
logos["r9-block-in-frame"] = svg(p, b, d)

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
