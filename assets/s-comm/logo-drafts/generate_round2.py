# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round two: iterations on draft 05 (Mosaic Slice), plus a black-rind slice
# in a glass hexagon. Usage: python3 generate_round2.py <output folder>
import math
import sys

from generate import (BG, PURPLE, GOLD, GOLD_HI, GOLD_DK, RED, RED_DK, PITH,
                      RIND, SEED, f, hex_pts, poly, hexagon, frame, radial_bg,
                      star, write_all)

ONYX = "#060507"      # black rind
ONYX_HI = "#2B2530"   # rind sheen
RED_HI = "#EE4A5C"


def mosaic(clip_id, x0, y0, x1, y1, tr, base=RED, seed_fill=SEED,
           seed_rule=lambda row, col: (row * 7 + col * 3) % 5 == 0, shade=None):
    """Hex tiles covering a box, to be clipped by clip_id."""
    out = ""
    w = math.sqrt(3) * tr
    rows = int((y1 - y0) / (1.5 * tr)) + 3
    cols = int((x1 - x0) / w) + 3
    for row in range(-1, rows):
        for col in range(-1, cols):
            x = x0 + col * w + (row % 2) * w / 2
            y = y0 + row * 1.5 * tr
            if seed_rule(row, col):
                fill = seed_fill
            elif shade:
                fill = shade(x, y)
            else:
                fill = base
            out += hexagon(x, y, tr - 1.6, fill=fill)
    return f'<g clip-path="url(#{clip_id})">{out}</g>'


def semi(cx, cy, r, fill, **kw):
    a = " ".join(f'{k.replace("_", "-")}="{v}"' for k, v in kw.items())
    return f'<path d="M{f(cx-r)},{f(cy)} A{f(r)},{f(r)} 0 0 0 {f(cx+r)},{f(cy)} Z" fill="{fill}" {a}/>'


def semi_clip(id_, cx, cy, r):
    return f'<clipPath id="{id_}"><path d="M{f(cx-r)},{f(cy)} A{f(r)},{f(r)} 0 0 0 {f(cx+r)},{f(cy)} Z"/></clipPath>'


def dial(cx, cy, R, ticks=13, inner=10, ring=True):
    out = f'<circle cx="{cx}" cy="{cy}" r="{R}" fill="none" stroke="{GOLD}" stroke-width="3"/>' if ring else ""
    for k in range(ticks):
        a = math.radians(180 + 180 / (ticks - 1) * k)
        out += (f'<line x1="{f(cx+R*math.cos(a))}" y1="{f(cy+R*math.sin(a))}" '
                f'x2="{f(cx+(R-inner)*math.cos(a))}" y2="{f(cy+(R-inner)*math.sin(a))}" '
                f'stroke="{GOLD}" stroke-width="2.5"/>')
    return out


def radial_shade(cx, cy, R):
    """Brighter at the heart of the slice, deeper at the rim."""
    def shade(x, y):
        t = min(1, math.hypot(x - cx, y - cy) / R)
        return RED_HI if t < 0.35 else (RED if t < 0.72 else RED_DK)
    return shade


logos = {}

# 5a. Hex mosaic: the mark becomes a flat hexagon, dial above, mosaic below
cx, cy, r = 128, 128, 108
P = hex_pts(cx, cy, r, flat=True)
low = lambda rr: [hex_pts(cx, cy, rr, flat=True)[i] for i in (0, 1, 2, 3)]
d = radial_bg("g5a") + f'<clipPath id="c5a">{poly(low(84))}</clipPath>'
b = poly(P, fill="url(#g5a)", stroke=GOLD, stroke_width=5)
b += poly(low(100), fill=RIND) + poly(low(91), fill=PITH) + poly(low(84), fill=RED_DK)
b += mosaic("c5a", 30, cy, 230, 230, 11)
b += f'<line x1="{cx-100}" y1="{cy}" x2="{cx+100}" y2="{cy}" stroke="{GOLD}" stroke-width="4"/>'
for k in range(7):
    a = math.radians(180 + 30 * k)
    b += (f'<line x1="{f(cx+56*math.cos(a))}" y1="{f(cy+56*math.sin(a))}" '
          f'x2="{f(cx+70*math.cos(a))}" y2="{f(cy+70*math.sin(a))}" stroke="{GOLD}" stroke-width="3"/>')
b += star(cx, cy - 32, 14) + star(cx - 34, cy - 18, 5) + star(cx + 34, cy - 18, 5)
logos["05a-hex-mosaic"] = frame(b, d)

# 5b. Onyx mosaic: draft 05 with a black rind edged in gold
d = semi_clip("c5b", 128, 118, 80)
b = dial(128, 118, 98)
b += semi(128, 118, 98, ONYX, stroke=GOLD, stroke_width=3)
b += semi(128, 118, 88, PITH) + semi(128, 118, 80, RED_DK)
b += mosaic("c5b", 36, 118, 220, 220, 12)
b += f'<line x1="28" y1="118" x2="228" y2="118" stroke="{GOLD}" stroke-width="4"/>'
b += star(128, 70, 14) + star(94, 84, 6) + star(162, 84, 6)
logos["05b-onyx-mosaic"] = frame(b, d)

# 5c. Mosaic orb: the whole round cross-section, all mosaic, gold ring
d = f'<clipPath id="c5c"><circle cx="128" cy="128" r="72"/></clipPath>'
b = f'<circle cx="128" cy="128" r="100" fill="none" stroke="{GOLD}" stroke-width="3"/>'
for k in range(24):
    a = math.radians(15 * k)
    b += (f'<line x1="{f(128+100*math.cos(a))}" y1="{f(128+100*math.sin(a))}" '
          f'x2="{f(128+(92 if k%2 else 88)*math.cos(a))}" y2="{f(128+(92 if k%2 else 88)*math.sin(a))}" '
          f'stroke="{GOLD}" stroke-width="2.5"/>')
b += f'<circle cx="128" cy="128" r="84" fill="{ONYX}" stroke="{GOLD}" stroke-width="2"/>'
b += f'<circle cx="128" cy="128" r="78" fill="{PITH}"/><circle cx="128" cy="128" r="72" fill="{RED_DK}"/>'
ring = lambda row, col: (row, col) in {(1, 4), (2, 2), (2, 6), (5, 2), (5, 6), (6, 4)}
b += mosaic("c5c", 56, 72, 200, 200, 13, seed_rule=ring)
b += hexagon(128, 128, 12, fill=GOLD)
logos["05c-mosaic-orb"] = frame(b, d)

# 5d. Bold mosaic: fewer, larger tiles and no dial ticks, for small sizes
d = semi_clip("c5d", 128, 112, 84)
b = semi(128, 112, 102, RIND) + semi(128, 112, 92, PITH) + semi(128, 112, 84, RED_DK)
bold_seeds = lambda row, col: (row, col) in {(1, 2), (1, 5), (2, 3), (3, 1), (3, 5)}
b += mosaic("c5d", 26, 112, 230, 230, 17, seed_rule=bold_seeds)
b += f'<line x1="22" y1="112" x2="234" y2="112" stroke="{GOLD}" stroke-width="6"/>'
b += star(128, 62, 20)
logos["05d-bold-mosaic"] = frame(b, d)

# 5e. Golden seeds: tiles shade from a bright heart to a deep rim, seeds in gold
d = radial_bg("g5e") + semi_clip("c5e", 128, 118, 80)
b = f'<rect width="256" height="256" rx="44" fill="url(#g5e)"/>'
b += dial(128, 118, 98)
b += semi(128, 118, 98, ONYX, stroke=GOLD, stroke_width=3)
b += semi(128, 118, 88, GOLD_DK) + semi(128, 118, 84, ONYX) + semi(128, 118, 80, RED_DK)
b += mosaic("c5e", 36, 118, 220, 220, 12, seed_fill=GOLD, shade=radial_shade(128, 118, 80))
b += f'<line x1="28" y1="118" x2="228" y2="118" stroke="{GOLD}" stroke-width="4"/>'
b += star(128, 70, 14) + star(94, 84, 6) + star(162, 84, 6)
logos["05e-golden-seeds"] = frame(b, d)

# 5f. Framed mosaic: draft 05 set inside a pointed gold hexagon
d = radial_bg("g5f") + semi_clip("c5f", 128, 132, 66)
b = hexagon(128, 128, 112, fill="url(#g5f)", stroke=GOLD, stroke_width=5)
b += hexagon(128, 128, 102, fill="none", stroke=GOLD_DK, stroke_width=1.5)
b += dial(128, 132, 82, ticks=11, inner=8)
b += semi(128, 132, 82, RIND) + semi(128, 132, 73, PITH) + semi(128, 132, 66, RED_DK)
b += mosaic("c5f", 56, 132, 200, 200, 10)
b += f'<line x1="40" y1="132" x2="216" y2="132" stroke="{GOLD}" stroke-width="4"/>'
b += star(128, 92, 12)
logos["05f-framed-mosaic"] = frame(b, d)


# Glass hexagon: a black-rind slice inside a transparent hexagon
def glass_hex(id_, cx, cy, r, flat=False):
    defs = (f'<linearGradient id="{id_}" x1="0" y1="0" x2="1" y2="1">'
            f'<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.16"/>'
            f'<stop offset="0.45" stop-color="#FFFFFF" stop-opacity="0.04"/>'
            f'<stop offset="1" stop-color="#FFFFFF" stop-opacity="0.09"/></linearGradient>')
    P = hex_pts(cx, cy, r, flat)
    body = poly(P, fill=f"url(#{id_})", stroke=GOLD, stroke_width=3)
    body += poly(hex_pts(cx, cy, r - 6, flat), fill="none", stroke="#FFFFFF", stroke_opacity="0.18", stroke_width=1.5)
    # sheen streak across the upper-left facet (pointed hexagons only)
    if not flat:
        body += (f'<path d="M{f(P[5][0]+10)},{f(P[5][1]+14)} L{f(P[0][0]-6)},{f(P[0][1]+14)} '
                 f'L{f(P[0][0]-28)},{f(P[0][1]+30)} L{f(P[5][0]+10)},{f(P[5][1]+40)} Z" fill="#FFFFFF" fill-opacity="0.07"/>')
    return defs, body


def onyx_slice(cx, cy, R, mosaic_id=None):
    out = semi(cx, cy, R, ONYX, stroke=GOLD, stroke_width=2.5)
    out += semi(cx, cy, R * 0.88, PITH) + semi(cx, cy, R * 0.80, RED)
    if mosaic_id:
        out += mosaic(mosaic_id, cx - R, cy, cx + R, cy + R, R / 7)
    else:
        for (a, rr) in [(30, .45), (60, .56), (90, .42), (120, .56), (150, .45), (75, .24), (105, .24)]:
            x = cx + math.cos(math.radians(a)) * R * rr
            y = cy + math.sin(math.radians(a)) * R * rr
            s = R / 52
            out += (f'<ellipse cx="{f(x)}" cy="{f(y)}" rx="{f(2.6*s)}" ry="{f(4.6*s)}" '
                    f'transform="rotate({f(a-90)} {f(x)} {f(y)})" fill="{SEED}"/>')
    # thin sheen on the black rind
    out += (f'<path d="M{f(cx-R*0.94)},{f(cy+R*0.2)} A{f(R*0.95)},{f(R*0.95)} 0 0 0 {f(cx-R*0.35)},{f(cy+R*0.88)}" '
            f'fill="none" stroke="{ONYX_HI}" stroke-width="{f(R*0.05)}" stroke-linecap="round"/>')
    return out


# G1. Glass hexagon with a black-rind half slice
gd, gb = glass_hex("gl1", 128, 128, 108)
d = radial_bg("g1g") + gd
b = f'<rect width="256" height="256" rx="44" fill="url(#g1g)"/>' + gb
b += onyx_slice(128, 118, 76)
b += star(128, 76, 12)
logos["g1-glass-slice"] = frame(b, d)

# G2. Glass hexagon, black-rind slice with the mosaic flesh (both ideas)
gd, gb = glass_hex("gl2", 128, 128, 108)
d = radial_bg("g2g") + gd + semi_clip("c_g2", 128, 118, 76 * 0.80)
b = f'<rect width="256" height="256" rx="44" fill="url(#g2g)"/>' + gb
b += onyx_slice(128, 118, 76, mosaic_id="c_g2")
b += star(128, 76, 12)
logos["g2-glass-mosaic"] = frame(b, d)

# G3. Glass flat hexagon, the slice breaks out past the bottom edge
gd, gb = glass_hex("gl3", 128, 112, 100, flat=True)
d = radial_bg("g3g") + gd
b = f'<rect width="256" height="256" rx="44" fill="url(#g3g)"/>' + gb
b += onyx_slice(128, 136, 82)
b += star(128, 84, 11) + star(98, 96, 5) + star(158, 96, 5)
logos["g3-glass-breakout"] = frame(b, d)

if __name__ == "__main__":
    write_all(sys.argv[1], logos)
    print("\n".join(logos))
