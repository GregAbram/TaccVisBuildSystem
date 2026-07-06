#!/bin/bash
# setup_deps.sh — Frontera (RHEL 7 / x86_64) Qt6 build
#
# libxcb/libxcb-devel/libxkbcommon* are present on the base image (and
# EL7's libxcb already bundles libxcb-glx/xcb-glx.pc/xcb/glx.h, unlike
# Rocky 8+ which splits those into a separate package). But Qt 6.8.3's
# qxcb platform plugin also needs xcb-util-image/keysyms/renderutil/wm,
# xcb-util-cursor, and libxkbcommon-x11-devel — none of which are
# installed, and none of which are on EPEL 7 except xcb-util-cursor(-devel).
# The rest ship in the base CentOS 7 "os" repo. Versions pinned to
# CentOS 7.9.2009 (vault.centos.org).
#
# Sets up:
#   sources/frontera/deps/usr/         XCB/xkb devel RPMs extracted
#   sources/qt-everywhere-src-6.8.3/  Qt 6.8.3 source (shared across systems)
#
# Run from a LOGIN NODE (internet access required).
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/frontera"
DEPSDIR="$SRC_SYS/deps"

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
    # -devel package above only ships the unversioned libxkbcommon-x11.so
    # symlink (-> libxkbcommon-x11.so.0.0.0); the real .so.0.0.0 file ships
    # in this separate base runtime package. Without it the symlink is
    # dangling and `ld -lxkbcommon-x11` fails even with the right -L flag.
    [libxkbcommon-x11-0.7.1-3.el7.x86_64.rpm]="$CENTOS7"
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

# ── Shared Qt source (locked against concurrent setup_deps on other systems) ──
QT_SRC="$SOURCES/qt-everywhere-src-6.8.3"
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }
    echo "[setup_deps] acquired shared-sources lock"

    if [[ ! -d "$QT_SRC" ]]; then
        echo "[setup_deps] Downloading Qt 6.8.3 source..."
        cd "$SOURCES"
        curl -fsSLO https://download.qt.io/archive/qt/6.8/6.8.3/single/qt-everywhere-src-6.8.3.tar.xz
        tar xf qt-everywhere-src-6.8.3.tar.xz
        rm  -f qt-everywhere-src-6.8.3.tar.xz
        cd "$TREE"
    else
        echo "[setup_deps] Qt source already present — skipping"
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] frontera sources ready:"
echo "  deps   : $DEPSDIR/usr/"
echo "  qt src : $QT_SRC"
