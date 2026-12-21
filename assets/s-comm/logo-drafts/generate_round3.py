# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Round three, from scratch: a watermelon slice with a black rind instead of
# green, on a transparent background. Palette: black, red, cream. No green.
# Usage: python3 generate_round3.py <output folder>
import math
import os
import sys

BLACK = "#0B0A0C"
RED = "#E0283F"
CREAM = "#F4EEDC"

logos = {}


def f(x):
    return f"{x:.2f}".rstrip("0").rstrip(".")


def pts(P):
    return " ".join(f"{f(x)},{f(y)}" for x, y in P)


def hex_pts(cx, cy, r, flat=True):
    off = 0 if flat else -90
    return [(cx + r * math.cos(math.radians(off + 60 * k)),
             cy + r * math.sin(math.radians(off + 60 * k))) for k in range(6)]


def svg(body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" '
            f'width="256" height="256">{body}</svg>')


def seed(x, y, ang=0, s=1.0):
    return (f'<ellipse cx="{f(x)}" cy="{f(y)}" rx="{f(3*s)}" ry="{f(5.4*s)}" '
            f'transform="rotate({f(ang)} {f(x)} {f(y)})" fill="{BLACK}"/>')


def hex_seed(x, y, r=5.5):
    return f'<polygon points="{pts(hex_pts(x, y, r, flat=False))}" fill="{BLACK}"/>'


def lower_half(cx, cy, r):
    """Lower half of a flat-top hexagon: the cut runs along its middle."""
    P = hex_pts(cx, cy, r)
    return [P[0], P[1], P[2], P[3]]


# 1. Hex Rind: a flat hexagon whose lower edge is the rind; the top half is empty
cx, cy = 128, 80
b = f'<polygon points="{pts(lower_half(cx, cy, 112))}" fill="{BLACK}"/>'
b += f'<polygon points="{pts(lower_half(cx, cy, 98))}" fill="{CREAM}"/>'
b += f'<polygon points="{pts(lower_half(cx, cy, 90))}" fill="{RED}"/>'
for (x, y, a) in [(92, 102, -25), (128, 110, 0), (164, 102, 25), (110, 130, -12), (146, 130, 12), (128, 144, 0)]:
    b += seed(x, y, a)
logos["t1-hex-rind"] = svg(b)

# 2. Open Hexagon: the same slice, with the upper half of the hexagon drawn as
#    a thin black line, so the whole hexagon is there but its top is see-through
cx, cy, r = 128, 128, 112
P = hex_pts(cx, cy, r)
b = (f'<polyline points="{pts([P[3], P[4], P[5], P[0]])}" fill="none" stroke="{BLACK}" '
     f'stroke-width="5" stroke-linejoin="round"/>')
b += f'<polygon points="{pts(lower_half(cx, cy, r))}" fill="{BLACK}"/>'
b += f'<polygon points="{pts(lower_half(cx, cy, r-14))}" fill="{CREAM}"/>'
b += f'<polygon points="{pts(lower_half(cx, cy, r-22))}" fill="{RED}"/>'
for (x, y, a) in [(92, 152, -25), (128, 160, 0), (164, 152, 25), (110, 184, -12), (146, 184, 12), (128, 198, 0)]:
    b += seed(x, y, a)
logos["t2-open-hexagon"] = svg(b)

# 3. Whole Hex Melon: the full cross-section is a hexagon, seeds in a ring
cx, cy = 128, 128
b = f'<polygon points="{pts(hex_pts(cx, cy, 116, flat=False))}" fill="{BLACK}"/>'
b += f'<polygon points="{pts(hex_pts(cx, cy, 102, flat=False))}" fill="{CREAM}"/>'
b += f'<polygon points="{pts(hex_pts(cx, cy, 93, flat=False))}" fill="{RED}"/>'
for k in range(6):
    a = -90 + 60 * k + 30
    x, y = cx + 50 * math.cos(math.radians(a)), cy + 50 * math.sin(math.radians(a))
    b += seed(x, y, a + 90, 1.15)
b += hex_seed(cx, cy, 7)
logos["t3-whole-hex-melon"] = svg(b)

# 4. Six Wedges: the hexagon cut into six slices, with gaps between them
b = ""
R, gap = 116, 7
for k in range(6):
    a0, a1 = -90 + 60 * k, -90 + 60 * (k + 1)
    mid = math.radians((a0 + a1) / 2)
    ox, oy = gap * math.cos(mid), gap * math.sin(mid)
    def corner(a, r):
        return (cx + ox + r * math.cos(math.radians(a)), cy + oy + r * math.sin(math.radians(a)))
    c = (cx + ox, cy + oy)
    b += f'<polygon points="{pts([c, corner(a0, R), corner(a1, R)])}" fill="{BLACK}"/>'
    # pith and flesh: same wedge, scaled toward its tip
    for scale, col in ((0.86, CREAM), (0.79, RED)):
        b += f'<polygon points="{pts([c, corner(a0, R*scale), corner(a1, R*scale)])}" fill="{col}"/>'
    sx, sy = cx + ox + 52 * math.cos(mid), cy + oy + 52 * math.sin(mid)
    b += seed(sx, sy, math.degrees(mid) + 90, 1.0)
logos["t4-six-wedges"] = svg(b)

# 5. Hex Wedge: one sixth of a hexagon, rind on top, point down
top_l, top_r, tip = (40, 64), (216, 64), (128, 216)
def wedge(inset):
    k = inset / 152
    l = (top_l[0] + (tip[0]-top_l[0])*k*0.55, top_l[1] + inset)
    r_ = (top_r[0] - (top_r[0]-tip[0])*k*0.55, top_r[1] + inset)
    return [l, r_, (tip[0], tip[1] - inset*0.4)]
b = f'<polygon points="{pts([top_l, top_r, tip])}" fill="{BLACK}" stroke="{BLACK}" stroke-width="6" stroke-linejoin="round"/>'
b += f'<polygon points="{pts(wedge(16))}" fill="{CREAM}"/>'
b += f'<polygon points="{pts(wedge(25))}" fill="{RED}"/>'
for (x, y, a) in [(96, 112, -15), (128, 112, 0), (160, 112, 15), (112, 142, -8), (144, 142, 8), (128, 172, 0)]:
    b += seed(x, y, a)
logos["t5-hex-wedge"] = svg(b)

# 6. Slice in a Hexagon: a round half slice inside a thin black hexagon outline
cx, cy = 128, 128
b = (f'<polygon points="{pts(hex_pts(cx, cy, 116, flat=False))}" fill="none" '
     f'stroke="{BLACK}" stroke-width="6" stroke-linejoin="round"/>')
def semi(r, col, y=118):
    return f'<path d="M{f(cx-r)},{y} A{f(r)},{f(r)} 0 0 0 {f(cx+r)},{y} Z" fill="{col}"/>'
b += semi(78, BLACK) + semi(67, CREAM) + semi(60, RED)
for (a, rr) in [(30, 34), (60, 40), (90, 30), (120, 40), (150, 34)]:
    b += seed(cx + rr * math.cos(math.radians(a)), 118 + rr * math.sin(math.radians(a)), a - 90)
logos["t6-slice-in-hexagon"] = svg(b)

# 7. Hexagon Seeds: a round half slice, black rind, seeds cut as hexagons
cx, cy = 128, 96
b = f'<path d="M12,{cy} A116,116 0 0 0 244,{cy} Z" fill="{BLACK}"/>'
b += f'<path d="M26,{cy} A102,102 0 0 0 230,{cy} Z" fill="{CREAM}"/>'
b += f'<path d="M35,{cy} A93,93 0 0 0 221,{cy} Z" fill="{RED}"/>'
for (a, rr) in [(20, 58), (45, 66), (70, 58), (90, 70), (110, 58), (135, 66), (160, 58), (90, 34), (55, 32), (125, 32)]:
    b += hex_seed(cx + rr * math.cos(math.radians(a)), cy + rr * math.sin(math.radians(a)), 6)
logos["t7-hexagon-seeds"] = svg(b)

# 8. Line Icon: monoline black hexagon slice, red flesh, for small sizes
cx, cy, r = 128, 84, 112
LP = lower_half(cx, cy, r)
b = (f'<polygon points="{pts(LP)}" fill="{RED}" stroke="{BLACK}" stroke-width="16" '
     f'stroke-linejoin="round"/>')
for (x, y) in [(96, 118), (128, 130), (160, 118), (128, 160)]:
    b += hex_seed(x, y, 8)
logos["t8-line-icon"] = svg(b)

# 9. Split Hexagon: a full pointed hexagon; the left half is the black rind
#    seen from outside, the right half the cut face
cx, cy = 128, 128
P = hex_pts(cx, cy, 116, flat=False)  # 0 top, 1 upper-right, 2 lower-right, 3 bottom, 4 lower-left, 5 upper-left
b = f'<polygon points="{pts([P[0], P[3], P[4], P[5]])}" fill="{BLACK}"/>'
Q = hex_pts(cx, cy, 116, flat=False)
b += f'<polygon points="{pts([P[0], P[1], P[2], P[3]])}" fill="{CREAM}"/>'
inner = hex_pts(cx + 8, cy, 100, flat=False)
b += f'<polygon points="{pts([(cx+8, inner[0][1]), inner[1], inner[2], (cx+8, inner[3][1])])}" fill="{RED}"/>'
for (x, y, a) in [(160, 92, 10), (186, 124, 20), (156, 140, 0), (182, 164, 15), (154, 188, 0)]:
    b += seed(x, y, a)
logos["t9-split-hexagon"] = svg(b)

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, s in logos.items():
        with open(os.path.join(out, name + ".svg"), "w") as fh:
            fh.write(s)
    print("\n".join(logos))
