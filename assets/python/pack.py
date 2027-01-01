# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

"""Used by build.sh: takes the debug information out of python.wasm, and puts
the compiled standard library into one file.

    pack.py <python.wasm> <Lib folder> <output folder>
"""

import importlib.util
import marshal
import os
import sys
import zipfile

wasm, lib, out = sys.argv[1:]

data = open(wasm, "rb").read()


def number(i):
    result = shift = 0
    while True:
        byte = data[i]
        i += 1
        result |= (byte & 127) << shift
        shift += 7
        if byte < 128:
            return result, i


with open(os.path.join(out, "python.wasm"), "wb") as file:
    file.write(data[:8])
    i = 8
    while i < len(data):
        size, start = number(i + 1)
        if data[i] != 0:  # 0 is a section that isn't needed to run it.
            file.write(data[i : start + size])
        i = start + size

# What can't work here, or only makes the app bigger.
skipped = {
    "__phello__",
    "__pycache__",
    "_pyrepl",
    "ctypes",
    "curses",
    "dbm",
    "ensurepip",
    "idlelib",
    "pydoc_data",
    "site-packages",
    "sqlite3",
    "test",
    "tests",
    "tkinter",
    "turtle.py",
    "turtledemo",
    "venv",
}

# asyncio wakes itself up over a socket for threads and signals. There are
# neither here, nor sockets.
additions = {
    "asyncio/selector_events.py": b"""
def _nothing(self):
    pass
BaseSelectorEventLoop._make_self_pipe = _nothing
BaseSelectorEventLoop._close_self_pipe = _nothing
BaseSelectorEventLoop._write_to_self = _nothing
""",
}

# Not compressed, as this Python has no zlib. The whole file is, by gzip.
with zipfile.ZipFile(os.path.join(out, "python314.zip"), "w") as archive:
    for folder, folders, files in os.walk(lib):
        folders[:] = sorted(name for name in folders if name not in skipped)
        for name in sorted(files):
            if not name.endswith(".py") or name in skipped:
                continue
            path = os.path.join(folder, name)
            name = os.path.relpath(path, lib)
            code = compile(
                open(path, "rb").read() + additions.get(name, b""),
                "/python/lib/python3.14/" + name,
                "exec",
                dont_inherit=True,
                optimize=0,
            )
            header = importlib.util.MAGIC_NUMBER + bytes(12)
            info = zipfile.ZipInfo(name + "c", (1980, 1, 1, 0, 0, 0))
            archive.writestr(info, header + marshal.dumps(code))
