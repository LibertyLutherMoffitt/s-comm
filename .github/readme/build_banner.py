# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Draws the README banner (banner.png) around the s-comm mark.
#   python3 .github/readme/build_banner.py     # from the repo root
# Needs rsvg-convert and the JetBrains Mono font installed (assets/fonts/).
import math
import os
import random
import re
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
mark = open(os.path.join(ROOT, "assets/s-comm/logo/s-comm-mark.svg")).read()
inner = re.sub(r'^<svg[^>]*>', '', mark.strip()); inner = re.sub(r'</svg>\s*$', '', inner)
W, H = 1280, 400
def hexp(cx, cy, r, rot=-90):
    return " ".join(f"{cx + r*math.cos(math.radians(rot+60*k)):.1f},{cy + r*math.sin(math.radians(rot+60*k)):.1f}" for k in range(6))
# faint beams rising from behind the mark, like the 13 in the logo
bx, by = 250, 330
beams = ""
for k in range(1, 14):
    a = -180 + 180/14*k
    for hw, op in ((1.6, .07),):
        l, r = math.radians(a-hw), math.radians(a+hw)
        L = 1400
        beams += f'<polygon points="{bx},{by} {bx+L*math.cos(l):.0f},{by+L*math.sin(l):.0f} {bx+L*math.cos(r):.0f},{by+L*math.sin(r):.0f}" fill="url(#bgold)" fill-opacity="{op}"/>'
# a scatter of tiny hex stars
random.seed(42)
stars = ""
for _ in range(70):
    x, y = random.uniform(0, W), random.uniform(0, H)
    s = random.choice([1.2, 1.6, 2.2, 3])
    stars += f'<polygon points="{hexp(x, y, s)}" fill="#F7E4A6" fill-opacity="{random.uniform(.15,.5):.2f}"/>'
tx = 470
svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">
<defs>
<radialGradient id="bglow" cx="0.2" cy="0.55" r="0.75"><stop offset="0" stop-color="#2A1833"/><stop offset="0.55" stop-color="#160C1B"/><stop offset="1" stop-color="#0B060E"/></radialGradient>
<linearGradient id="bgold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F7E4A6"/><stop offset="0.5" stop-color="#D6AE57"/><stop offset="1" stop-color="#9E7426"/></linearGradient>
<linearGradient id="tgold" x1="0" y1="0" x2="0" y2="1"><stop offset="0.1" stop-color="#FBEFC6"/><stop offset="0.55" stop-color="#D6AE57"/><stop offset="1" stop-color="#8E661F"/></linearGradient>
<linearGradient id="rule" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#D6AE57" stop-opacity="0"/><stop offset="0.15" stop-color="#D6AE57"/><stop offset="0.85" stop-color="#D6AE57"/><stop offset="1" stop-color="#D6AE57" stop-opacity="0"/></linearGradient>
<radialGradient id="halo" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="#D6AE57" stop-opacity="0.22"/><stop offset="1" stop-color="#D6AE57" stop-opacity="0"/></radialGradient>
</defs>
<rect width="{W}" height="{H}" fill="url(#bglow)"/>
{beams}
{stars}
<circle cx="250" cy="200" r="210" fill="url(#halo)"/>
<svg x="105" y="55" width="290" height="290" viewBox="0 0 256 256">{inner}</svg>
<text x="{tx}" y="205" font-family="JetBrains Mono" font-weight="bold" font-size="132" letter-spacing="22" fill="url(#tgold)">S-COMM</text>
<rect x="{tx}" y="232" width="700" height="2" fill="url(#rule)"/>
<polygon points="{hexp(tx+350, 233, 7)}" fill="#0B060E" stroke="#D6AE57" stroke-width="2"/>
<text x="{tx+4}" y="282" font-family="JetBrains Mono" font-size="25" letter-spacing="7.5" fill="#E9D9A8" fill-opacity="0.9">SECURE [MATRIX] COMMUNICATION</text>
<rect x="0" y="{H-3}" width="{W}" height="3" fill="url(#rule)"/>
<rect x="0" y="0" width="{W}" height="3" fill="url(#rule)"/>
</svg>'''
svg_path = os.path.join(HERE, "banner.svg")
open(svg_path, "w").write(svg)
subprocess.run(["rsvg-convert", "-z", "2", svg_path, "-o", os.path.join(HERE, "banner.png")], check=True)
os.remove(svg_path)
