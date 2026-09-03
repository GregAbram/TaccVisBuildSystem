#!/bin/bash
# setup_deps.sh — Frontera MesaGL sources: LLVM 22.1.8 + Mesa 26.2.1
#
# Latest-stable target (2026-09-03), not a private-Mesa-era pin like VisIt's
# own build_visit --mesagl (which is stuck on Mesa 17.3.9/LLVM 6.0.1 with 8
# source patches and OpenSWR specifically). Decided against replicating that
# old recipe verbatim: ls6/stampede3/vista don't run any private Mesa/swr
# workaround at all -- their system Mesa (Rocky 8/9-era) already clears
# GLSL 1.50 on its own. Frontera's actual problem is an ancient RHEL7-era
# system Mesa, not a missing OpenSWR -- so the fix is just a reasonably
# modern Mesa (llvmpipe, Mesa's standard LLVM-JIT'd software rasterizer),
# same as what the other three systems get for free from their own OS.
#
# Sources needed:
#   llvm-project-22.1.8.src.tar.xz   (monorepo -- llvm/ and clang/ both
#                                      inside one tarball, unlike the old
#                                      llvm 6.0.1 recipe's separate
#                                      llvm+cfe tarballs)
#   mesa-26.2.1.tar.xz
#
# URLs confirmed reachable 2026-09-03 (web search): Mesa's archive keeps
# old-ish releases at archive.mesa3d.org/mesa-<version>.tar.xz; LLVM's
# GitHub releases page follows a mechanical
# llvm-project-<version>.src.tar.xz naming pattern per point release.
# Mesa/LLVM both release frequently -- if either of these 404s by the time
# this actually runs, check https://archive.mesa3d.org/ and
# https://github.com/llvm/llvm-project/releases for whatever's current and
# bump the version pins below (and in mesagl.bld/mesagl-tar.spec/
# local-modules.sh, which all hardcode these same version numbers).
#
# Usage: bash setup_deps.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.." && pwd)"
SOURCES="$TREE/sources"

LLVM_VERSION="22.1.8"
LLVM_FILE="llvm-project-${LLVM_VERSION}.src.tar.xz"

MESA_VERSION="26.2.1"
MESA_FILE="mesa-${MESA_VERSION}.tar.xz"

mkdir -p "$SOURCES"
cd "$SOURCES"

_fetch() {
    local file="$1" url="$2"
    if [[ -f "$file" ]]; then
        echo "[setup_deps] $file already present — skipping"
        return 0
    fi
    echo "[setup_deps] fetching $file from $url"
    curl -fsSLo "$file" "$url"
}

_fetch "$LLVM_FILE" "https://github.com/llvm/llvm-project/releases/download/llvmorg-${LLVM_VERSION}/${LLVM_FILE}"
_fetch "$MESA_FILE" "https://archive.mesa3d.org/${MESA_FILE}"

echo ""
echo "[setup_deps] sources ready in $SOURCES:"
echo "  $LLVM_FILE"
echo "  $MESA_FILE"
