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
    # Its own name, so it is never mistaken for the original.
    for record in font["name"].names:
        text = record.toUnicode()
        record.string = text.replace("Noto Sans Runic", "SComm Runic").replace(
            "NotoSansRunic", "SCommRunic"
        ) if record.nameID in (1, 3, 4, 6, 16) else text
    font.save(output)


if __name__ == "__main__":
    main(*sys.argv[1:])
