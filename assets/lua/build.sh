#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Builds lua.wasm.gz, the Lua that the code editor runs: the official source,
# compiled to WebAssembly (wasm32-wasip1).
#
#   assets/python/build.sh <work folder>
#   assets/lua/build.sh <the same work folder>
#
# Python's build makes the C library for both. This one also needs npm.

set -euo pipefail

LUA=v5.4.9
BINARYEN=134.0.0

here=$(cd "$(dirname "$0")" && pwd)
cd "$1"
work=$PWD

[ -d lua ] || git -c advice.detachedHead=false clone -q --depth 1 -b "$LUA" \
  https://github.com/lua/lua lua
if [ ! -d binaryen ]; then
  npm pack --silent "binaryen@$BINARYEN" >/dev/null
  mkdir binaryen
  tar xzf "binaryen-$BINARYEN.tgz" -C binaryen --strip-components=1
fi

wraps=(-Wl,--wrap=read -Wl,--wrap=readv)
for call in fd_write fd_pwrite fd_filestat_set_size fd_allocate fd_read \
  poll_oneoff; do
  wraps+=("-Wl,--wrap=__wasi_$call")
done
sources=()
for file in lua/*.c; do
  # All in one file, and Lua's own tests.
  case $file in lua/onelua.c | lua/ltests.c) ;; *) sources+=("$file") ;; esac
done

# Most of this is for what WebAssembly does differently: longjmp, signals, the
# processor's time and temporary names. The stack has room for deep recursion,
# and is at the start, where running over its end can't change anything else.
clang --target=wasm32-wasip1 --sysroot="$work/sysroot" \
  -resource-dir "$work/resource" -O2 -Wno-deprecated-declarations \
  -mllvm -wasm-enable-sjlj \
  -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_PROCESS_CLOCKS \
  '-Dlua_tmpnam(name,failed)=(failed = 1)' -DLUA_TMPNAMBUFSIZE=32 \
  "${sources[@]}" "$here/s_comm_lua.c" "$here/../python/s_comm.c" \
  "${wraps[@]}" -lsetjmp -lwasi-emulated-signal \
  -lwasi-emulated-process-clocks -Wl,--max-memory=$((512 * 1024 * 1024)) \
  -Wl,-z,stack-size=$((1024 * 1024)) -Wl,--stack-first -Wl,-s -o lua.raw.wasm

# Wasmtime only knows the final form of WebAssembly's exceptions, and clang 18
# only an older one.
node binaryen/bin/wasm-opt --enable-exception-handling --enable-bulk-memory \
  --enable-reference-types --emit-exnref -O2 lua.raw.wasm -o lua.wasm
gzip -9nf lua.wasm
cp lua.wasm.gz "$here/"
# From the copyright notice at the end of lua.h.
sed -n '/^\* Copyright (C)/,/^\*\*\*/p' lua/lua.h | sed '$d; s/^\* \{0,1\}//' \
  >"$here/LICENSE.txt"
# The app unpacks Lua again when this changes.
echo "${LUA#v} $(sha256sum lua.wasm.gz | cut -c1-16)" >"$here/VERSION"
cat "$here/VERSION"
