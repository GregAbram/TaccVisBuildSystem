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
#   Python-3.12.8.tar.xz              (built from source -- Mesa 26.1+
#                                      requires Python >= 3.10 to build
#                                      (mako/meson code generation, not
#                                      linked into the resulting libs at
#                                      all), and nothing on Frontera's own
#                                      site modules offers newer than 3.9
#                                      without the gcc/9.1.0+impi/19.0.9
#                                      hierarchy dance -- see mesagl.bld's
#                                      own comment for why building our
#                                      own instead was worth it: lets the
#                                      whole build stay on gcc/13.2.0, this
#                                      repo's usual compiler, rather than
#                                      fighting Lmod's own hierarchy
#                                      deactivation)
#   openssl-3.4.0.tar.gz               (also built from source -- Frontera's
#                                      system OpenSSL is 1.0.2k, confirmed
#                                      live too old for Python 3.12's _ssl
#                                      module (needs >=1.1.1); configure
#                                      silently skips _ssl rather than
#                                      failing, which then breaks pip's own
#                                      HTTPS access to PyPI entirely. Same
#                                      "build our own modern one rather than
#                                      fight Frontera's old system libs"
#                                      reasoning as Python itself.
#
# URLs confirmed reachable 2026-09-04: Mesa's archive keeps old-ish
# releases at archive.mesa3d.org/mesa-<version>.tar.xz; LLVM's GitHub
# releases page follows a mechanical llvm-project-<version>.src.tar.xz
# naming pattern per point release; python.org's own ftp archive is
# permanent per-version. Mesa/LLVM both release frequently -- if either
# 404s by the time this actually runs, check https://archive.mesa3d.org/
# and https://github.com/llvm/llvm-project/releases for whatever's
# current and bump the version pins below (and in mesagl.bld/
# mesagl-tar.spec/local-modules.sh, which all hardcode these same version
# numbers). Confirm any newer Mesa still allows a reasonable Python
# version too, per mesagl.bld's own comment on how that requirement has
# moved before (24.x: unversioned, 25.0-25.3: >=3.8/3.9, 26.0: >=3.9,
# 26.1+: >=3.10) -- checked directly against each release's own
# meson.build, not assumed.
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

PYTHON_VERSION="3.12.8"
PYTHON_FILE="Python-${PYTHON_VERSION}.tar.xz"

OPENSSL_VERSION="3.4.0"
OPENSSL_FILE="openssl-${OPENSSL_VERSION}.tar.gz"

XSHMFENCE_VERSION="1.3.2"
XSHMFENCE_FILE="libxshmfence-${XSHMFENCE_VERSION}.tar.xz"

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
_fetch "$PYTHON_FILE" "https://www.python.org/ftp/python/${PYTHON_VERSION}/${PYTHON_FILE}"
_fetch "$OPENSSL_FILE" "https://www.openssl.org/source/${OPENSSL_FILE}"
_fetch "$XSHMFENCE_FILE" "https://www.x.org/releases/individual/lib/${XSHMFENCE_FILE}"

echo ""
echo "[setup_deps] sources ready in $SOURCES:"
echo "  $LLVM_FILE"
echo "  $MESA_FILE"
echo "  $PYTHON_FILE"
echo "  $OPENSSL_FILE"
echo "  $XSHMFENCE_FILE"
