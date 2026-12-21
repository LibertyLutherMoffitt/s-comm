# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Usage: python3 generate.py <output folder>
"""Generate 9 s-comm logo drafts: hexagon(s) + watermelon + dark imperial theme."""
import math, os, sys


# Palette
BG = "#0D0A12"
BG2 = "#1A1222"
PURPLE = "#2A1838"
GOLD = "#D4AF37"
GOLD_HI = "#F0D27A"
GOLD_DK = "#8C6D1F"
RED = "#D7263D"
RED_DK = "#9E1A2C"
PITH = "#EDE6C8"
RIND = "#1F6B3A"
RIND_DK = "#0E3B20"
RIND_HI = "#3F9A57"
SEED = "#120D0D"


def f(x):
    return f"{x:.2f}".rstrip("0").rstrip(".")


def hex_pts(cx, cy, r, flat=False):
    off = 0 if flat else -90
    return [(cx + r * math.cos(math.radians(off + 60 * k)),
             cy + r * math.sin(math.radians(off + 60 * k))) for k in range(6)]


def poly(pts, **attrs):
    a = " ".join(f'{k.replace("_", "-")}="{v}"' for k, v in attrs.items())
    return f'<polygon points="{" ".join(f"{f(x)},{f(y)}" for x, y in pts)}" {a}/>'


def hexagon(cx, cy, r, flat=False, **attrs):
    return poly(hex_pts(cx, cy, r, flat), **attrs)


def seed(x, y, ang=0, s=1.0):
    return (f'<ellipse cx="{f(x)}" cy="{f(y)}" rx="{f(2.6*s)}" ry="{f(4.6*s)}" '
            f'transform="rotate({f(ang)} {f(x)} {f(y)})" fill="{SEED}"/>')


def frame(body, defs=""):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            f'<defs>{defs}</defs>'
            f'<rect width="256" height="256" rx="44" fill="{BG}"/>{body}</svg>')


def radial_bg(id_, c1=PURPLE, c2=BG):
    return (f'<radialGradient id="{id_}" cx="50%" cy="42%" r="65%">'
            f'<stop offset="0" stop-color="{c1}"/><stop offset="1" stop-color="{c2}"/></radialGradient>')


def stripes_pattern(id_, w=14, angle=0):
    return (f'<pattern id="{id_}" width="{w}" height="{w}" patternUnits="userSpaceOnUse" '
            f'patternTransform="rotate({angle})">'
            f'<rect width="{w}" height="{w}" fill="{RIND}"/>'
            f'<path d="M0,{w*0.25} L{w*0.25},0 L{w*0.5},{w*0.25} L{w*0.75},0 L{w},{w*0.25} '
            f'L{w},{w*0.6} L{w*0.75},{w*0.35} L{w*0.5},{w*0.6} L{w*0.25},{w*0.35} L0,{w*0.6} Z" fill="{RIND_DK}"/>'
            f'</pattern>')


def half_slice(cx, cy, R, seeds=True, rind_fill=RIND):
    """Semicircle slice, flat side up."""
    def semi(r, fill):
        return (f'<path d="M{f(cx-r)},{f(cy)} A{f(r)},{f(r)} 0 0 0 {f(cx+r)},{f(cy)} Z" fill="{fill}"/>')
    out = semi(R, rind_fill) + semi(R * 0.88, PITH) + semi(R * 0.80, RED)
    if seeds:
        for (a, rr) in [(30, .45), (60, .55), (90, .42), (120, .55), (150, .45), (75, .25), (105, .25)]:
            x = cx + math.cos(math.radians(a)) * R * rr
            y = cy + math.sin(math.radians(a)) * R * rr
            out += seed(x, y, a - 90, R / 52)
    return out


def crown(cx, y, w=56, h=30, fill=GOLD):
    l, r = cx - w / 2, cx + w / 2
    p = (f'M{f(l)},{f(y+h)} L{f(l)},{f(y+h*0.3)} L{f(cx-w*0.25)},{f(y+h*0.62)} L{f(cx)},{f(y)} '
         f'L{f(cx+w*0.25)},{f(y+h*0.62)} L{f(r)},{f(y+h*0.3)} L{f(r)},{f(y+h)} Z')
    gems = "".join(f'<circle cx="{f(x)}" cy="{f(yy)}" r="{f(w/22)}" fill="{RED}"/>'
                   for x, yy in [(l, y + h * 0.3 - 3), (cx, y - 3), (r, y + h * 0.3 - 3)])
    return f'<path d="{p}" fill="{fill}"/>' + gems + \
        f'<rect x="{f(l)}" y="{f(y+h-5)}" width="{f(w)}" height="5" fill="{GOLD_DK}"/>'


def laurel(cx, cy, R, a0, a1, n, side):
    out = ""
    for i in range(n):
        a = a0 + (a1 - a0) * i / (n - 1)
        x = cx + R * math.cos(math.radians(a))
        y = cy + R * math.sin(math.radians(a))
        tang = a + 90
        for s in (-1, 1):
            ox = x + s * 6 * math.cos(math.radians(a))
            oy = y + s * 6 * math.sin(math.radians(a))
            rot = tang + side * s * 35
            out += (f'<ellipse cx="{f(ox)}" cy="{f(oy)}" rx="7.5" ry="3.2" '
                    f'transform="rotate({f(rot)} {f(ox)} {f(oy)})" fill="{GOLD}"/>')
    # stem
    pts = [(cx + R * math.cos(math.radians(a0 + (a1 - a0) * t / 20)),
            cy + R * math.sin(math.radians(a0 + (a1 - a0) * t / 20))) for t in range(21)]
    out = (f'<polyline points="{" ".join(f"{f(x)},{f(y)}" for x, y in pts)}" fill="none" '
           f'stroke="{GOLD_DK}" stroke-width="2"/>') + out
    return out


def star(cx, cy, r, fill=GOLD_HI):
    pts = []
    for k in range(8):
        rr = r if k % 2 == 0 else r * 0.32
        a = math.radians(-90 + 45 * k)
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return poly(pts, fill=fill)


logos = {}

# 1. Imperial seal: hexagon seal, laurel, half slice, three stars
d = radial_bg("g1")
b = hexagon(128, 128, 108, fill="url(#g1)", stroke=GOLD, stroke_width=6)
b += hexagon(128, 128, 96, fill="none", stroke=GOLD_DK, stroke_width=1.5)
b += laurel(128, 116, 68, 168, 108, 6, 1) + laurel(128, 116, 68, 12, 72, 6, -1)
b += half_slice(128, 112, 50)
b += star(98, 74, 7) + star(128, 66, 9) + star(158, 74, 7)
logos["01-imperial-seal"] = frame(b, d)

# 2. Hex slice: the watermelon cut is itself half a flat hexagon
d = radial_bg("g2")
cx, cy, r = 128, 126, 100
H = hex_pts(cx, cy, r, flat=True)
b = hexagon(cx, cy, r, flat=True, fill="url(#g2)", stroke=GOLD, stroke_width=5)
def half_hex(rr, fill):
    P = hex_pts(cx, cy, rr, flat=True)
    return poly([P[0], P[1], P[2], P[3]], fill=fill)
d += stripes_pattern("s2", 16)
b += half_hex(96, "url(#s2)") + half_hex(84, PITH) + half_hex(77, RED)
for (x, y, a) in [(100, 150, -20), (128, 160, 0), (156, 150, 20), (114, 182, -10), (142, 182, 10), (80, 140, -30), (176, 140, 30)]:
    b += seed(x, y, a, 1.1)
b += f'<line x1="{f(cx-96)}" y1="{cy}" x2="{f(cx+96)}" y2="{cy}" stroke="{GOLD}" stroke-width="3"/>'
b += crown(128, 70, 64, 34)
logos["02-hex-slice"] = frame(b, d)

# 3. Honeycomb legion: seven hexes, red heart, rind and gold ring
d = stripes_pattern("s3", 12, 30)
r = 33
b = ""
dist = math.sqrt(3) * r + 4
cells = [(128, 128)] + [(128 + dist * math.cos(math.radians(-90 + 60 * k + 30)),
                         128 + dist * math.sin(math.radians(-90 + 60 * k + 30))) for k in range(6)]
for i, (x, y) in enumerate(cells):
    if i == 0:
        b += hexagon(x, y, r, fill=RED, stroke=GOLD, stroke_width=4)
        for (dx, dy, a) in [(-10, -6, -20), (10, -6, 20), (0, 10, 0)]:
            b += seed(x + dx, y + dy, a, 1.2)
    elif i % 2 == 1:
        b += hexagon(x, y, r, fill="url(#s3)", stroke=GOLD, stroke_width=3)
    else:
        b += hexagon(x, y, r, fill=PURPLE, stroke=GOLD, stroke_width=3)
        b += star(x, y, 9)
logos["03-honeycomb-legion"] = frame(b, d)

# 4. Crowned wedge: crown over a wedge inside a pointy hexagon
d = radial_bg("g4")
b = hexagon(128, 132, 110, fill="url(#g4)", stroke=GOLD, stroke_width=5)
def wedge(inset, fill):
    l, r_ = 82 + inset, 174 - inset
    return (f'<path d="M{l},{118+inset*0.4} Q128,{80+inset*1.6} {r_},{118+inset*0.4} '
            f'L128,{214-inset*1.6} Z" fill="{fill}"/>')
b += wedge(0, RIND) + wedge(7, PITH) + wedge(11, RED)
for (x, y, a) in [(112, 128, -15), (144, 128, 15), (128, 142, 0), (118, 160, -8), (138, 160, 8), (128, 180, 0)]:
    b += seed(x, y, a, 1.0)
b += crown(128, 50, 64, 36)
logos["04-crowned-wedge"] = frame(b, d)

# 5. Mosaic slice: flesh tessellated into hex tiles, gold dial ring
d = f'<clipPath id="c5"><path d="M48,118 A80,80 0 0 0 208,118 Z"/></clipPath>'
b = f'<circle cx="128" cy="118" r="98" fill="none" stroke="{GOLD}" stroke-width="3"/>'
for k in range(24):
    a = math.radians(180 + 7.5 * k + 3.75 - 7.5 * 0)
for k in range(13):
    a = math.radians(180 + 15 * k)
    x1, y1 = 128 + 98 * math.cos(a), 118 + 98 * math.sin(a)
    x2, y2 = 128 + 88 * math.cos(a), 118 + 88 * math.sin(a)
    b += f'<line x1="{f(x1)}" y1="{f(y1)}" x2="{f(x2)}" y2="{f(y2)}" stroke="{GOLD}" stroke-width="2.5"/>'
b += f'<path d="M30,118 A98,98 0 0 0 226,118 Z" fill="{RIND}"/>'
b += f'<path d="M40,118 A88,88 0 0 0 216,118 Z" fill="{PITH}"/>'
b += f'<path d="M48,118 A80,80 0 0 0 208,118 Z" fill="{RED_DK}"/>'
tiles = ""
tr = 12
for row in range(-1, 9):
    for col in range(-1, 12):
        x = 36 + col * math.sqrt(3) * tr + (row % 2) * math.sqrt(3) * tr / 2
        y = 118 + row * 1.5 * tr
        dark = (row * 7 + col * 3) % 5 == 0
        tiles += hexagon(x, y, tr - 1.6, fill=SEED if dark else RED)
b += f'<g clip-path="url(#c5)">{tiles}</g>'
b += f'<line x1="30" y1="118" x2="226" y2="118" stroke="{GOLD}" stroke-width="4"/>'
b += star(128, 70, 14) + star(94, 84, 6) + star(162, 84, 6)
logos["05-mosaic-slice"] = frame(b, d)

# 6. Hex shield: party per pale, rind and flesh, crowned
d = stripes_pattern("s6", 18, 90)
P = hex_pts(128, 140, 96)
d += f'<clipPath id="c6">{poly(P)}</clipPath>'
b = f'<g clip-path="url(#c6)"><rect x="0" y="0" width="128" height="256" fill="url(#s6)"/>'
b += f'<rect x="128" y="0" width="128" height="256" fill="{RED}"/>'
b += f'<rect x="124" y="0" width="10" height="256" fill="{PITH}"/></g>'
for (x, y, a) in [(160, 110, 10), (184, 140, 20), (156, 160, 0), (176, 188, 15), (150, 205, 0)]:
    b += seed(x, y, a, 1.2)
b += poly(P, fill="none", stroke=GOLD, stroke_width=7)
b += poly(hex_pts(128, 140, 86), fill="none", stroke=GOLD_DK, stroke_width=1.5)
b += crown(128, 22, 60, 30)
logos["06-hex-shield"] = frame(b, d)

# 7. Constellation: six stars at hexagon vertices around a melon moon
d = radial_bg("g7", "#1B1836", BG)
b = f'<rect width="256" height="256" rx="44" fill="url(#g7)"/>'
V = hex_pts(128, 128, 92)
b += poly(V, fill="none", stroke=GOLD, stroke_width=1.5, stroke_dasharray="3 5")
for (x, y) in V:
    b += star(x, y, 9)
for (x, y, r_) in [(60, 60, 1.6), (196, 52, 1.2), (210, 190, 1.6), (46, 196, 1.2), (180, 96, 1), (80, 170, 1)]:
    b += f'<circle cx="{x}" cy="{y}" r="{r_}" fill="{GOLD_HI}"/>'
b += f'<g transform="rotate(-28 128 128)">{half_slice(128, 118, 52)}</g>'
logos["07-constellation"] = frame(b, d)

# 8. Imperial sun: whole round cross-section, radial seeds, gold rays, flat hexagon
d = radial_bg("g8")
b = hexagon(128, 128, 112, flat=True, fill="url(#g8)", stroke=GOLD, stroke_width=5)
for k in range(24):
    a = math.radians(15 * k)
    r1, r2 = 66, (92 if k % 2 == 0 else 80)
    b += (f'<line x1="{f(128+r1*math.cos(a))}" y1="{f(128+r1*math.sin(a))}" '
          f'x2="{f(128+r2*math.cos(a))}" y2="{f(128+r2*math.sin(a))}" stroke="{GOLD}" stroke-width="{3 if k%2==0 else 1.5}"/>')
b += f'<circle cx="128" cy="128" r="60" fill="{RIND}" stroke="{GOLD}" stroke-width="3"/>'
b += f'<circle cx="128" cy="128" r="52" fill="{PITH}"/><circle cx="128" cy="128" r="47" fill="{RED}"/>'
for k in range(6):
    a = -90 + 60 * k
    x, y = 128 + 28 * math.cos(math.radians(a)), 128 + 28 * math.sin(math.radians(a))
    b += seed(x, y, a + 90, 1.3)
b += hexagon(128, 128, 9, fill=GOLD)
logos["08-imperial-sun"] = frame(b, d)

# 9. Isometric cube: hexagon as a cube of watermelon
d = stripes_pattern("s9", 14, 30)
cx, cy, r = 128, 130, 100
V = hex_pts(cx, cy, r)  # 0 top, 1 upper-right, 2 lower-right, 3 bottom, 4 lower-left, 5 upper-left
C = (cx, cy)
b = poly([V[0], V[1], C, V[5]], fill="url(#s9)")
b += poly([V[5], C, V[3], V[4]], fill=RED)
b += poly([C, V[1], V[2], V[3]], fill=RED_DK)
# pith bands along the top edges of the side faces
b += f'<polyline points="{f(V[5][0])},{f(V[5][1]+5)} {f(cx)},{f(cy+5)} {f(V[1][0])},{f(V[1][1]+5)}" fill="none" stroke="{PITH}" stroke-width="7"/>'
for (x, y, a) in [(70, 170, 30), (94, 160, 30), (82, 200, 30), (106, 196, 30)]:
    b += seed(x, y, a, 1.1)
for (x, y, a) in [(162, 160, -30), (186, 170, -30), (150, 196, -30), (174, 200, -30)]:
    b += f'<ellipse cx="{x}" cy="{y}" rx="2.9" ry="5" transform="rotate({a} {x} {y})" fill="#0A0606"/>'
for a_, b_ in [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0)]:
    pass
b += poly(V, fill="none", stroke=GOLD, stroke_width=5, stroke_linejoin="round")
b += f'<polyline points="{f(V[5][0])},{f(V[5][1])} {f(cx)},{f(cy)} {f(V[1][0])},{f(V[1][1])}" fill="none" stroke="{GOLD}" stroke-width="3"/>'
b += f'<line x1="{cx}" y1="{cy}" x2="{f(V[3][0])}" y2="{f(V[3][1])}" stroke="{GOLD}" stroke-width="3"/>'
logos["09-melon-cube"] = frame(b, d)

def write_all(out, logos):
  os.makedirs(out, exist_ok=True)
  for name, svg in logos.items():
    with open(os.path.join(out, name + ".svg"), "w") as fh:
        fh.write(svg)


if __name__ == "__main__":
    write_all(sys.argv[1], logos)
    print("\n".join(logos))
