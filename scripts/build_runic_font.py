#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Builds assets/fonts/SCommRunic-Regular.ttf, which draws Latin letters as runes.

Only the font changes: messages stay normal text, so copying, searching and
what other people see are unaffected. Each letter gets a rune of its own, and
"th" becomes a single thorn. Runes have no upper and lower case.

Source: https://github.com/google/fonts/blob/main/ofl/notosansrunic/NotoSansRunic-Regular.ttf
Needs fonttools. Usage: build_runic_font.py NotoSansRunic-Regular.ttf OUTPUT.ttf
"""

import sys
import unicodedata

from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.ttLib import TTFont

RUNES = {
    "a": "ᚨ", "b": "ᛒ", "c": "ᚳ", "d": "ᛞ", "e": "ᛖ", "f": "ᚠ", "g": "ᚷ",
    "h": "ᚺ", "i": "ᛁ", "j": "ᛃ", "k": "ᚴ", "l": "ᛚ", "m": "ᛗ", "n": "ᚾ",
    "o": "ᛟ", "p": "ᛈ", "q": "ᛩ", "r": "ᚱ", "s": "ᛊ", "t": "ᛏ", "u": "ᚢ",
    "v": "ᚡ", "w": "ᚹ", "x": "ᛪ", "y": "ᚤ", "z": "ᛉ",
    # Letters that don't decompose to one of the above.
    "þ": "ᚦ", "ð": "ᚧ", "æ": "ᚫ", "œ": "ᛟ", "ø": "ᚯ", "å": "ᚭ", "ŋ": "ᛜ",
    "ß": "ᛊ", "ẞ": "ᛊ", "ł": "ᛚ", "đ": "ᛞ", "ħ": "ᚺ", "ı": "ᛁ", "ȷ": "ᛃ",
    "ĳ": "ᛃ", "ª": "ᚨ", "º": "ᛟ",
}


# V and Y are the F and U runes with a dot, too small to see in running text.
# As (first point of the dot, new centre or None to stay, scale).
DOTS = {"ᚡ": (0, (440, 100), 1.9), "ᚤ": (16, None, 1.7)}
# Room after each rune, in thousandths of the font size.
SPACING = 30


def enlarge_dots(font: TTFont, glyphs: dict[int, str]) -> None:
    for rune, (start, centre, scale) in DOTS.items():
        glyph = font["glyf"][glyphs[ord(rune)]]
        dot = range(start, start + 12)
        assert dot[-1] in glyph.endPtsOfContours
        xs, ys = zip(*(glyph.coordinates[i] for i in dot))
        old = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
        new = centre or old
        for i in dot:
            x, y = glyph.coordinates[i]
            glyph.coordinates[i] = (
                round(new[0] + (x - old[0]) * scale),
                round(new[1] + (y - old[1]) * scale),
            )
        # The hinting program was made for the old outline.
        glyph.removeHinting()
        glyph.recalcBounds(font["glyf"])


def rune_for(char: str) -> str | None:
    lower = "i" if char == "İ" else char.lower()
    return RUNES.get(lower) or RUNES.get(unicodedata.normalize("NFD", lower)[0])


assert len({RUNES[c] for c in "abcdefghijklmnopqrstuvwxyz"}) == 26


def main(source: str, output: str) -> None:
    font = TTFont(source, recalcTimestamp=False)
    glyphs = font.getBestCmap()
    remap = {
        code: glyphs[ord(rune)]
        for code in glyphs
        if (rune := rune_for(chr(code)))
    }
    left = [
        chr(c)
        for c in glyphs
        if c not in remap and "LATIN" in unicodedata.name(chr(c), "")
    ]
    assert not left, f"Latin letters without a rune: {left}"
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update({c: g for c, g in remap.items() if c in table.cmap})
    # "th" is a thorn. In ccmp rather than liga, which text engines switch off
    # when letters are spaced out. This replaces the original's substitutions,
    # which are only for Latin letters the runes stand in for.
    t, h, thorn = remap[ord("t")], remap[ord("h")], glyphs[ord("ᚦ")]
    addOpenTypeFeaturesFromString(
        font,
        "languagesystem DFLT dflt; languagesystem latn dflt;"
        f"feature ccmp {{ sub {t} {h} by {thorn}; }} ccmp;",
        tables=["GSUB"],
    )
    enlarge_dots(font, glyphs)
    for name in {*remap.values(), thorn}:
        width, bearing = font["hmtx"][name]
        font["hmtx"][name] = width + SPACING, bearing
    # Its own name, so it is never mistaken for the original.
    for record in font["name"].names:
        text = record.toUnicode()
        record.string = text.replace("Noto Sans Runic", "SComm Runic").replace(
            "NotoSansRunic", "SCommRunic"
        ) if record.nameID in (1, 3, 4, 6, 16) else text
    font.save(output)


if __name__ == "__main__":
    main(*sys.argv[1:])
