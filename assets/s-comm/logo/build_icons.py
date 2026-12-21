# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The s-comm logo (draft U3 of the logo rounds on the branding branch): a black-rind
# watermelon slice in a gold hexagon, thirteen tapered gold beams rising from
# the cut, and three hexagonal gold stars, each set on a beam.
#
# Writes the master SVGs next to this script, then renders every platform icon
# from them (Android, web, Windows, Linux, the in-app logos).
#   python3 assets/s-comm/logo/build_icons.py          # from the repo root
# Needs node with Playwright (Chromium) and Pillow.
import json
import math
import os
import subprocess
import sys
import tempfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))

CX = CY = 128
GROUND, GROUND_HI = "#120A16", "#22142A"
SEED = "#0A0709"
RAYS = 13
SY, R = 124, 86          # the cut line and the slice radius
FRAME_R, FRAME_EDGE = 120, 11


def f(x):
    return f"{x:.2f}".rstrip("0").rstrip(".")


def hexp(cx, cy, r):
    return [(cx + r * math.cos(math.radians(-90 + 60 * k)),
             cy + r * math.sin(math.radians(-90 + 60 * k))) for k in range(6)]


def poly(P, fill, extra=""):
    return f'<polygon points="{" ".join(f"{f(x)},{f(y)}" for x, y in P)}" fill="{fill}"{extra}/>'


def seed_path(x, y, ang, s, fill):
    w, h = 3.0 * s, 6.0 * s
    d = (f"M0,{f(-h)} C{f(w*0.9)},{f(-h*0.4)} {f(w)},{f(h*0.35)} 0,{f(h*0.75)} "
         f"C{f(-w)},{f(h*0.35)} {f(-w*0.9)},{f(-h*0.4)} 0,{f(-h)} Z")
    return f'<path d="{d}" fill="{fill}" transform="translate({f(x)} {f(y)}) rotate({f(ang)})"/>'


STEP = 180 / (RAYS + 1)  # the middle beam stands straight up


def ray_angles():
    return [-180 + STEP * k for k in range(1, RAYS + 1)]


def beams(fill, half_w, opacity=1):
    b = ""
    for a in ray_angles():
        l, r = math.radians(a - half_w), math.radians(a + half_w)
        b += poly([(CX, SY), (CX + 110 * math.cos(l), SY + 110 * math.sin(l)),
                   (CX + 110 * math.cos(r), SY + 110 * math.sin(r))], fill,
                  f' fill-opacity="{opacity}"' if opacity != 1 else "")
    return b


# the stars ride the middle beam and the third beam either side of it
STARS = [(CX + 54 * math.cos(math.radians(-90 + d * 3 * STEP)),
          SY + 54 * math.sin(math.radians(-90 + d * 3 * STEP))) for d in (-1, 0, 1)]
STAR, HALO = 8.5, 4.5
FLESH = R - 16
SEEDS = [(60, .5), (90, .62), (120, .5)]


def semicircle(r):
    return f"M{f(CX-r)},{SY} A{f(r)},{f(r)} 0 0 0 {f(CX+r)},{SY} Z"


def defs():
    return (
        f'<radialGradient id="bg" cx="0.5" cy="0.45" r="0.6"><stop offset="0" stop-color="{GROUND_HI}"/>'
        f'<stop offset="1" stop-color="{GROUND}"/></radialGradient>'
        '<linearGradient id="gold" gradientUnits="userSpaceOnUse" x1="0" y1="12" x2="0" y2="244">'
        '<stop offset="0" stop-color="#F7E4A6"/><stop offset="0.45" stop-color="#D6AE57"/>'
        '<stop offset="1" stop-color="#9E7426"/></linearGradient>'
        '<linearGradient id="onyx" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2C2530"/>'
        '<stop offset="0.55" stop-color="#0B090C"/><stop offset="1" stop-color="#040304"/></linearGradient>'
        f'<radialGradient id="flesh" gradientUnits="userSpaceOnUse" cx="{CX}" cy="{SY}" r="{R}">'
        '<stop offset="0" stop-color="#F0485D"/><stop offset="0.7" stop-color="#D01D38"/>'
        '<stop offset="1" stop-color="#A3122A"/></radialGradient>'
        f'<clipPath id="inside">{poly(hexp(CX, CY, 108), "#000")}</clipPath>'
    )


def mark():
    """The hexagon and everything in it, in colour, on a transparent ground."""
    b = poly(hexp(CX, CY, FRAME_R), "url(#gold)")
    b += poly(hexp(CX, CY, FRAME_R - FRAME_EDGE), "url(#onyx)")
    b += f'<g clip-path="url(#inside)">{beams("url(#gold)", 3.2, 0.72)}</g>'
    for (x, y) in STARS:
        b += poly(hexp(x, y, STAR + HALO), "#070508") + poly(hexp(x, y, STAR), "url(#gold)")
    b += f'<path d="{semicircle(R)}" fill="#020102" stroke="url(#gold)" stroke-width="3"/>'
    b += f'<path d="{semicircle(FLESH)}" fill="url(#flesh)"/>'
    b += (f'<line x1="{CX-R-4}" y1="{SY}" x2="{CX+R+4}" y2="{SY}" stroke="url(#gold)" '
          f'stroke-width="4.5" stroke-linecap="round"/>')
    for (a, rr) in SEEDS:
        x = CX + FLESH * rr * math.cos(math.radians(a))
        y = SY + FLESH * rr * math.sin(math.radians(a))
        b += seed_path(x, y, a + 90, FLESH / 48, SEED)
    return b


def mono_mask():
    """The mark as one colour: white is ink, black is a gap."""
    b = poly(hexp(CX, CY, FRAME_R), "#fff") + poly(hexp(CX, CY, FRAME_R - FRAME_EDGE), "#000")
    # narrower than in colour, so the gaps survive at notification sizes
    b += f'<g clip-path="url(#inside)">{beams("#fff", 2.6)}</g>'
    for (x, y) in STARS:
        b += poly(hexp(x, y, STAR + HALO), "#000") + poly(hexp(x, y, STAR + 1), "#fff")
    # the rind is the gap between a solid rim and the flesh
    b += f'<path d="{semicircle(R + 2)}" fill="#fff"/>'
    b += f'<path d="{semicircle(R - 5)}" fill="#000"/>'
    b += f'<path d="{semicircle(FLESH - 2)}" fill="#fff"/>'
    b += f'<rect x="{CX-R-6}" y="{SY-3}" width="{2*R+12}" height="6" rx="3" fill="#fff"/>'
    for (a, rr) in SEEDS:
        x = CX + FLESH * rr * math.cos(math.radians(a))
        y = SY + FLESH * rr * math.sin(math.radians(a))
        b += seed_path(x, y, a + 90, FLESH / 40, "#000")
    return b


def doc(body, extra_defs="", size=256):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="{size}" height="{size}">'
            f'<defs>{defs()}{extra_defs}</defs>{body}</svg>\n')


def scaled(body, k):
    return f'<g transform="translate({CX} {CY}) scale({k}) translate({-CX} {-CY})">{body}</g>'


# The mark is drawn at r=120; scaled to 127/120 its hexagon fills the canvas.
FILL = 127 / FRAME_R
GROUND_RECT = '<rect width="256" height="256" fill="url(#bg)"/>'
MONO = (f'<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="256" height="256">'
        f'<rect width="256" height="256" fill="#000"/>{{}}</mask>')


def mono_doc(k, colour="#fff"):
    return doc(f'<rect width="256" height="256" fill="{colour}" mask="url(#m)"/>',
               MONO.format(scaled(mono_mask(), k)))


# Android adaptive icons: the launcher insets the foreground by 16% on each
# side (mipmap-anydpi-v26/ic_launcher.xml), then masks to a 66/108 circle.
# Scaled by 0.87 the hexagon's points stay inside that circle.
ADAPTIVE = 0.87 * FILL

SVGS = {
    "s-comm-icon.svg": doc(GROUND_RECT + mark()),                 # square, with its ground
    "s-comm-mark.svg": doc(scaled(mark(), FILL)),                 # the hexagon alone
    "s-comm-mono.svg": mono_doc(FILL),                            # one colour, for badges
    "s-comm-adaptive-background.svg": doc(GROUND_RECT),
    "s-comm-adaptive-foreground.svg": doc(scaled(mark(), ADAPTIVE)),
    "s-comm-adaptive-monochrome.svg": mono_doc(ADAPTIVE),
    # a full-bleed square with the mark inside the 80% maskable safe circle
    "s-comm-maskable.svg": doc(GROUND_RECT + scaled(mark(), 0.78 * FILL)),
    # the splash mark, with room around it
    "s-comm-splash.svg": doc(scaled(mark(), 0.7 * FILL)),
}

DPI = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
RES = "android/app/src/main/res"


def jobs():
    j = []
    for d, s in DPI.items():
        j += [("s-comm-mark.svg", f"{RES}/mipmap-{d}/ic_launcher.png", int(48 * s)),
              ("s-comm-adaptive-foreground.svg", f"{RES}/drawable-{d}/ic_launcher_foreground.png", int(108 * s)),
              ("s-comm-adaptive-background.svg", f"{RES}/drawable-{d}/ic_launcher_background.png", int(108 * s)),
              ("s-comm-adaptive-monochrome.svg", f"{RES}/drawable-{d}/ic_launcher_monochrome.png", int(108 * s)),
              ("s-comm-mono.svg", f"{RES}/drawable-{d}/notifications_icon.png", int(24 * s)),
              ("s-comm-splash.svg", f"{RES}/drawable-{d}/splash.png", round(177 * s))]
    j += [("s-comm-mark.svg", "web/favicon.png", 16)]
    j += [("s-comm-mark.svg", f"web/icons/Icon-{s}.png", s) for s in (16, 32, 48, 192, 512)]
    j += [("s-comm-maskable.svg", f"web/icons/Icon-maskable-{s}.png", s) for s in (192, 512)]
    j += [("s-comm-mono.svg", "web/icons/notification-badge.png", 96)]
    # in-app logos (bundled: assets/s-comm/ is a Flutter asset folder)
    j += [("s-comm-mark.svg", "assets/s-comm/logo.png", 512),
          ("s-comm-mono.svg", "assets/s-comm/logo_mono.png", 512)]
    # sources for Linux packaging and flutter_launcher_icons
    for name in ("icon", "mark", "adaptive-foreground", "adaptive-background", "adaptive-monochrome"):
        j.append((f"s-comm-{name}.svg", f"assets/s-comm/logo/png/s-comm-{name}-1024.png", 1024))
    return j


ICO_SIZES = (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)

RENDER_JS = r"""
const { chromium } = require('playwright');
const fs = require('fs');
const jobs = JSON.parse(fs.readFileSync(process.argv[1], 'utf8'));
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ deviceScaleFactor: 1 });
  for (const [svg, out, size] of jobs) {
    const src = 'data:image/svg+xml;base64,' + Buffer.from(fs.readFileSync(svg)).toString('base64');
    await p.setViewportSize({ width: size, height: size });
    await p.setContent(`<html><body style="margin:0;background:transparent">` +
      `<img src="${src}" width="${size}" height="${size}" style="display:block"></body></html>`);
    await p.waitForFunction(() => document.images[0].complete);
    await p.screenshot({ path: out, omitBackground: true, clip: { x: 0, y: 0, width: size, height: size } });
  }
  await b.close();
})();
"""


def main():
    for name, s in SVGS.items():
        with open(os.path.join(HERE, name), "w") as fh:
            fh.write(s)
    os.makedirs(os.path.join(HERE, "png"), exist_ok=True)
    tmp = tempfile.mkdtemp()
    j = [(os.path.join(HERE, s), os.path.join(ROOT, o), n) for s, o, n in jobs()]
    j += [(os.path.join(HERE, "s-comm-mark.svg"), os.path.join(tmp, f"ico-{n}.png"), n) for n in ICO_SIZES]
    with open(os.path.join(tmp, "jobs.json"), "w") as fh:
        json.dump(j, fh)
    subprocess.run(["node", "-e", RENDER_JS, os.path.join(tmp, "jobs.json")], check=True, cwd=tmp)
    frames = [Image.open(os.path.join(tmp, f"ico-{n}.png")).convert("RGBA") for n in ICO_SIZES]
    frames[-1].save(os.path.join(ROOT, "windows/runner/resources/app_icon.ico"),
                    sizes=[(n, n) for n in ICO_SIZES], append_images=frames[:-1])
    # the launch screen's backdrop, light and dark alike
    for d in ("drawable", "drawable-v21", "drawable-night", "drawable-night-v21"):
        Image.new("RGB", (1, 1), GROUND).save(os.path.join(ROOT, RES, d, "background.png"))
    print(f"{len(SVGS)} SVGs, {len(j)} PNGs, 1 ICO")


if __name__ == "__main__":
    sys.exit(main())
