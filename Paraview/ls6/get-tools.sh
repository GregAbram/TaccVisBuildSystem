#!/bin/bash
# get-tools.sh — download patchelf 0.18.0 and chrpath into build/ls6/tools/bin/
# Run ONCE from a LOGIN NODE (which has internet) before the first build.
# The pv.bld script will then install the patchelf→chrpath wrapper automatically.
#
# Usage: bash get-tools.sh

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.." && pwd)"         # TaccParaviewBuildSystem/
BUILD="$TREE/build/ls6"
TOOLS="$BUILD/tools"
mkdir -p "$TOOLS/bin"

cd "$TOOLS"

# patchelf 0.18.0 built from source — 0.12 (EPEL8 RPM) segfaults on large ELFs
# (pvdataserver, pvpython, pvserver) on ls6. pv.bld wraps this with a chrpath
# fallback; this script just ensures the binaries are present.
echo "[get-tools] Building patchelf 0.18.0 from source..."
(curl -fsSL https://github.com/NixOS/patchelf/releases/download/0.18.0/patchelf-0.18.0.tar.bz2 | tar xj \
  && cd patchelf-0.18.0 \
  && ./configure --prefix="$TOOLS" \
  && make -j4 install)

# chrpath 0.16 (Rocky 8 BaseOS) — fallback rpath editor that doesn't crash.
echo "[get-tools] Fetching chrpath 0.16..."
curl -fsSLO https://download.rockylinux.org/pub/rocky/8/BaseOS/x86_64/os/Packages/c/chrpath-0.16-7.el8.x86_64.rpm
rpm2cpio chrpath-0.16-7.el8.x86_64.rpm | cpio -idmv
cp ./usr/bin/chrpath "$TOOLS/bin/"

export PATH="$TOOLS/bin:$PATH"
echo ""
echo "[get-tools] Installed:"
which patchelf chrpath
patchelf --version
chrpath --version
