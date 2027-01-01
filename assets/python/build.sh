#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Builds python.wasm.gz and python314.zip.gz, the Python that the code editor
# runs: the official source, compiled to WebAssembly (wasm32-wasip1).
#
#   assets/python/build.sh [work folder]
#
# Needs git, gcc, make, python3 and clang, lld and llvm of version 18 (Ubuntu
# 24.04 has them). Takes about 5 minutes.
#
# For a newer Python 3.14 change PYTHON, run this and the tests. For 3.15 or
# later also look up the wasi-sdk it wants (Tools/wasm/wasi in its source).

set -euo pipefail

PYTHON=v3.14.11
# What wasi-sdk 24 has, which Python 3.14 is made for.
WASI_LIBC=wasi-sdk-24
LLVM=llvmorg-18.1.8

here=$(cd "$(dirname "$0")" && pwd)
work=${1:-$(mktemp -d)}
mkdir -p "$work"
work=$(cd "$work" && pwd)
cd "$work"

fetch() {
  [ -d "$1" ] || git -c advice.detachedHead=false clone -q --depth 1 \
    --filter=blob:none "${@:4}" -b "$3" "https://github.com/$2" "$1"
}
fetch cpython python/cpython "$PYTHON"
fetch wasi-libc WebAssembly/wasi-libc "$WASI_LIBC"
fetch llvm llvm/llvm-project "$LLVM" --sparse
git -C llvm sparse-checkout set compiler-rt/lib/builtins

echo "The C library"
sysroot=$work/sysroot
make -C wasi-libc -j"$(nproc)" CC=clang AR=llvm-ar NM=llvm-nm \
  TARGET_TRIPLE=wasm32-wasip1 SYSROOT="$sysroot" >libc.log 2>&1

echo "The parts of the compiler's library that exist for WebAssembly"
resource=$work/resource
mkdir -p builtins "$resource/lib/wasip1"
ln -sfn "$(clang --print-resource-dir)/include" "$resource/include"
for file in llvm/compiler-rt/lib/builtins/*.c; do
  # Some are for other processors only.
  clang --target=wasm32-wasip1 --sysroot="$sysroot" -O2 -fno-builtin \
    -fvisibility=hidden -DVISIBILITY_HIDDEN -c "$file" \
    -o "builtins/$(basename "$file" .c).o" 2>/dev/null || true
done
rm -f "$resource/lib/wasip1/"*.a
llvm-ar crs "$resource/lib/wasip1/libclang_rt.builtins-wasm32.a" builtins/*.o

echo "Python for this computer, which the other build needs"
mkdir -p native wasm
(cd native && ../cpython/configure && make -j"$(nproc)" python sharedmods) \
  >native.log 2>&1

echo "Python for WebAssembly"
cc="clang --target=wasm32-wasip1 --sysroot=$sysroot -resource-dir $resource"
$cc -O2 -Wall -c "$here/s_comm.c" -o s_comm.o
link="$work/s_comm.o -Wl,--max-memory=$((512 * 1024 * 1024))"
for call in fd_write fd_pwrite fd_filestat_set_size fd_allocate fd_read \
  poll_oneoff; do
  link+=" -Wl,--wrap=__wasi_$call"
done
(
  cd wasm
  CC=$cc CPP="$cc -E" CXX=$cc AR=llvm-ar RANLIB=llvm-ranlib \
    PKG_CONFIG_LIBDIR=/nonexistent HOSTRUNNER=true \
    CONFIG_SITE=../cpython/Tools/wasm/wasi/config.site-wasm32-wasi \
    ../cpython/configure --host=wasm32-wasip1 --build=x86_64-linux-gnu \
    --with-build-python="$work/native/python" --prefix=/python \
    --disable-test-modules
  make -j"$(nproc)" python.wasm LINKFORSHARED="$link"
) >wasm.log 2>&1

native/python -I "$here/pack.py" wasm/python.wasm cpython/Lib .
gzip -9nf python.wasm python314.zip
cp python.wasm.gz python314.zip.gz "$here/"
cp cpython/LICENSE "$here/../../LICENSES/Python-2.0.1.txt"
# The app unpacks Python again when this changes.
echo "${PYTHON#v} $(cat python.wasm.gz python314.zip.gz | sha256sum | cut -c1-16)" \
  >"$here/VERSION"
cat "$here/VERSION"
