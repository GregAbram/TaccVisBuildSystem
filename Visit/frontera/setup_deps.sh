#!/bin/bash
# setup_deps.sh — Frontera (RHEL 7 / x86_64)
#
# libxcb/libxcb-devel/libxkbcommon* are present on the base image (and
# EL7's libxcb already bundles libxcb-glx/xcb-glx.pc/xcb/glx.h, unlike
# Rocky 8+ which splits those into a separate package). But Qt 6.4.2's
# qxcb platform plugin also needs xcb-util-image/keysyms/renderutil/wm,
# xcb-util-cursor, and libxkbcommon-x11-devel — none of which are
# installed, and none of which are on EPEL 7 except xcb-util-cursor(-devel).
# The rest ship in the base CentOS 7 "os" repo. Versions pinned to
# CentOS 7.9.2009 (vault.centos.org).
#
# Sets up:
#   sources/frontera/deps/usr/   XCB/xkb devel RPMs extracted
#   sources/visit/                VisIt 3.5.0 git clone (shared)
#   sources/third-party/          all third-party tarballs (shared)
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
SRC_SYS="$SOURCES/frontera"
DEPSDIR="$SRC_SYS/deps"
BUILD="$TREE/build/frontera"

git config --global url."https://github.com/".insteadOf git@github.com:     2>/dev/null || true
git config --global url."https://github.com/".insteadOf ssh://git@github.com/ 2>/dev/null || true

# ── XCB/xkb deps (RHEL 7 / CentOS 7 x86_64) ──────────────────────────────
echo "[setup_deps] Fetching XCB/xkb RPMs for Frontera (RHEL 7 x86_64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR"

EPEL7="https://ftp.vcu.edu/pub/gnu_linux/epel/7Server/x86_64/Packages/x"
CENTOS7="https://vault.centos.org/7.9.2009/os/x86_64/Packages"

declare -A RPMS=(
    [xcb-util-cursor-0.1.2-2.el7.x86_64.rpm]="$EPEL7"
    [xcb-util-cursor-devel-0.1.2-2.el7.x86_64.rpm]="$EPEL7"
    [xcb-util-devel-0.4.0-2.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-image-0.4.0-2.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-image-devel-0.4.0-2.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-keysyms-0.4.0-1.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-keysyms-devel-0.4.0-1.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-renderutil-0.3.9-3.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-renderutil-devel-0.3.9-3.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-wm-0.4.1-5.el7.x86_64.rpm]="$CENTOS7"
    [xcb-util-wm-devel-0.4.1-5.el7.x86_64.rpm]="$CENTOS7"
    [libxkbcommon-x11-devel-0.7.1-3.el7.x86_64.rpm]="$CENTOS7"
)

if [[ ! -f usr/lib64/pkgconfig/xcb-cursor.pc ]]; then
    for rpm in "${!RPMS[@]}"; do
        [[ -f "$rpm" ]] && { echo "  have $rpm"; continue; }
        echo "  fetching $rpm"
        if [[ "${RPMS[$rpm]}" == "$EPEL7" ]]; then
            curl -fsSLko "$rpm" "${RPMS[$rpm]}/$rpm"  # -k: VCU mirror has cert CN mismatch
        else
            curl -fsSLo "$rpm" "${RPMS[$rpm]}/$rpm"
        fi
    done

    echo "[setup_deps] Extracting RPMs..."
    for rpm in "${!RPMS[@]}"; do
        rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
        rm -f "$rpm"
    done

    # Patch absolute /usr paths in .pc files to point at DEPSDIR.
    # Every .pc shipped by these el7 packages already uses the names Qt's
    # FindXCB module expects (xcb-image.pc, xcb-renderutil.pc, xcb-keysyms.pc,
    # xkbcommon-x11.pc, xcb-cursor.pc) — no synthesis needed.
    PCDIR="$DEPSDIR/usr/lib64/pkgconfig"
    if compgen -G "${PCDIR}/*.pc" >/dev/null; then
        for pc in "${PCDIR}"/*.pc; do
            sed -i \
                -e "s|^prefix=/usr\$|prefix=${DEPSDIR}/usr|" \
                -e "s|^exec_prefix=/usr\$|exec_prefix=${DEPSDIR}/usr|" \
                -e "s|^libdir=/usr/lib64\$|libdir=${DEPSDIR}/usr/lib64|" \
                -e "s|^includedir=/usr/include\$|includedir=${DEPSDIR}/usr/include|" \
                "$pc"
        done
    fi
    echo "[setup_deps] XCB/xkb deps extracted to $DEPSDIR/usr/"
else
    echo "[setup_deps] XCB/xkb deps already present — skipping"
fi

cd "$TREE"

# ── Shared sources ────────────────────────────────────────────────────────────
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }

    # VisIt git clone
    if [[ ! -d "$SOURCES/visit/.git" ]]; then
        echo "[setup_deps] Cloning VisIt 3.5.0..."
        # GIT_LFS_SKIP_SMUDGE=1: see Visit/stampede3/setup_deps.sh's own
        # comment -- upstream's LFS budget for its regression-test data
        # (unused by this build) can be exhausted, which otherwise aborts
        # a plain clone mid-checkout.
        export GIT_LFS_SKIP_SMUDGE=1
        git clone https://github.com/visit-dav/visit.git "$SOURCES/visit"
        cd "$SOURCES/visit"
        git fetch --tags
        git checkout v3.5.0
        git submodule sync --recursive
        git submodule update --init --recursive
        unset GIT_LFS_SKIP_SMUDGE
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
CMAKE_TB="cmake-3.26.6.tar.gz"
[[ ! -f "$BUILD/$CMAKE_TB" ]] && ln -sf "$SOURCES/third-party/$CMAKE_TB" "$BUILD/$CMAKE_TB"

echo ""
echo "[setup_deps] frontera workspace ready:"
echo "  src/         : $BUILD/src/"
echo "  visit/       : $BUILD/visit/"
echo "  third_party/ : $BUILD/third_party/"
echo "  deps/usr/    : $DEPSDIR/usr/"
echo ""
echo "[setup_deps] Spot-checking system headers:"
for h in xcb/xcb.h X11/Xlib-xcb.h xkbcommon/xkbcommon.h; do
    if [[ -f "/usr/include/$h" ]]; then
        echo "  [OK]   $h"
    else
        echo "  [MISS] $h  ← ask TACC support to install the missing -devel RPM"
    fi
done
