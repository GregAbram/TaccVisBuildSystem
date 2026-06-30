#!/bin/bash
# setup_deps.sh — Frontera (RHEL 7 / x86_64)
#
# Frontera has all required -devel packages installed on the base image
# (libxcb-devel, libX11-devel, libxkbcommon-devel, etc.) so no RPM
# extraction is needed.  This script only handles the shared sources:
#   sources/visit/         VisIt 3.5.0 git clone
#   sources/third-party/   all third-party tarballs
# and the per-system build workspace:
#   build/frontera/src/    rsync of sources/visit/
#   build/frontera/visit/  rsync copy for build_visit to build from
#   build/frontera/third_party/  per-system dir with symlinks to tarballs
#
# Run from a LOGIN NODE (internet access required).
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"
SOURCES="$TREE/sources"
BUILD="$TREE/build/frontera"

git config --global url."https://github.com/".insteadOf git@github.com:     2>/dev/null || true
git config --global url."https://github.com/".insteadOf ssh://git@github.com/ 2>/dev/null || true

# ── Shared sources ────────────────────────────────────────────────────────────
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }

    # VisIt git clone
    if [[ ! -d "$SOURCES/visit/.git" ]]; then
        echo "[setup_deps] Cloning VisIt 3.5.0..."
        git clone https://github.com/visit-dav/visit.git "$SOURCES/visit"
        cd "$SOURCES/visit"
        git fetch --tags
        git checkout v3.5.0
        git submodule sync --recursive
        git submodule update --init --recursive
    else
        echo "[setup_deps] sources/visit/ already cloned"
    fi

    # Third-party tarballs
    bash "$TREE/fetch-third-party.sh"

) 9>"$SOURCES/.shared-sources.lock"

# ── Per-system workspace ──────────────────────────────────────────────────────
mkdir -p "$BUILD"

# src/ — the git clone's content (needed to locate build_visit, bv_cmake.sh etc.)
if [[ ! -f "$BUILD/src/CMakeLists.txt" ]]; then
    echo "[setup_deps] Rsyncing sources/visit/ → build/frontera/src/ ..."
    rsync -a "$SOURCES/visit/" "$BUILD/src/"
fi

# visit/ — the copy build_visit actually configures and builds from
if [[ ! -f "$BUILD/visit/CMakeLists.txt" ]]; then
    echo "[setup_deps] Populating build/frontera/visit/ ..."
    rsync -a --exclude='/visit/' --exclude='/third_party/' \
        "$BUILD/src/" "$BUILD/visit/"
fi

# third_party/ — per-system directory with symlinks to shared tarballs
mkdir -p "$BUILD/third_party"
for f in "$SOURCES/third-party/"*; do
    ln -sf "$f" "$BUILD/third_party/$(basename "$f")" 2>/dev/null || true
done

# cmake double-staging: build_visit's parallel step looks for cmake-*.tar.gz
# in START_DIR (= $BUILD), not just third_party/
CMAKE_TB="cmake-3.24.4.tar.gz"
[[ ! -f "$BUILD/$CMAKE_TB" ]] && ln -sf "$SOURCES/third-party/$CMAKE_TB" "$BUILD/$CMAKE_TB"

echo ""
echo "[setup_deps] frontera workspace ready:"
echo "  src/         : $BUILD/src/"
echo "  visit/       : $BUILD/visit/"
echo "  third_party/ : $BUILD/third_party/"
echo "  deps         : system packages (no extraction needed)"
echo ""
echo "[setup_deps] Spot-checking system headers:"
for h in xcb/xcb.h X11/Xlib-xcb.h xkbcommon/xkbcommon.h; do
    if [[ -f "/usr/include/$h" ]]; then
        echo "  [OK]   $h"
    else
        echo "  [MISS] $h  ← ask TACC support to install the missing -devel RPM"
    fi
done
