#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Builds s-comm's spell checking word list from a Hunspell dictionary.

Every word form the en_US Hunspell dictionary allows (expanded with
Hunspell's `unmunch`), lower-cased, sorted and front-coded: each line starts
with one character, chr(48 + n), saying how many leading characters it
shares with the line before, followed by the rest of the word. Then gzipped
into en.fc.gz. The dictionary is SCOWL's (LICENSES/LicenseRef-SCOWL.txt).

  nix shell nixpkgs#hunspell -c python3 build_dicts.py \\
    $(nix build --no-link --print-out-paths nixpkgs#hunspellDicts.en_US)
"""

import gzip
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main(en_root):
    base = os.path.join(en_root, "share/hunspell/en_US")
    out = subprocess.run(
        ["unmunch", base + ".dic", base + ".aff"], capture_output=True, check=True
    ).stdout.decode("utf-8")
    words = {w.strip().lower() for w in out.splitlines() if w.strip() and "/" not in w}
    lines, prev = [], ""
    for w in sorted(words):
        n = 0
        while n < min(len(w), len(prev), 35) and w[n] == prev[n]:
            n += 1
        lines.append(chr(48 + n) + w[n:])
        prev = w
    data = ("\n".join(lines) + "\n").encode("utf-8")
    with gzip.GzipFile(os.path.join(HERE, "en.fc.gz"), "wb", 9, mtime=0) as f:
        f.write(data)
    print("en.fc.gz", len(words))


if __name__ == "__main__":
    main(sys.argv[1])
