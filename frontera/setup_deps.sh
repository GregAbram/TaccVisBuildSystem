#!/bin/bash
# setup_deps.sh — Populate sources/frontera/ for the Frontera build
# Run ONCE from a login node (internet access required) before qt6.bld / pv.bld.
#
# Sets up:
#   sources/frontera/deps/usr/          XCB cursor library (only dep needed; rest is system)
#   sources/paraview-superbuild/        ParaView superbuild git clone (shared across systems)
#   sources/qt-everywhere-src-6.8.3/   Qt source tarball (shared across systems)
#
# Usage: bash setup_deps.sh [--skip-qt] [--skip-pvsrc]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccParaviewBuildSystem/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/frontera"
DEPSDIR="$SRC_SYS/deps"

mkdir -p "$DEPSDIR"

SKIP_QT=0; SKIP_PVSRC=0
for arg in "$@"; do
    case "$arg" in
        --skip-qt)    SKIP_QT=1 ;;
        --skip-pvsrc) SKIP_PVSRC=1 ;;
    esac
done

# ── XCB cursor library ─────────────────────────────────────────────────────
# Frontera (RHEL 7 / CentOS 7) only needs xcb-util-cursor from an external
# mirror; all other XCB/X11 libs are present on the system.
echo "[setup_deps] Fetching xcb-util-cursor for Frontera..."
cd "$DEPSDIR"

RPM_URL="https://ftp.vcu.edu/pub/gnu_linux/epel/7Server/x86_64/Packages/x/xcb-util-cursor-0.1.2-2.el7.x86_64.rpm"
if [[ ! -f usr/lib64/libxcb-cursor.so.0 ]]; then
    curl -fsSLko xcb-util-cursor.rpm "$RPM_URL"  # -k: VCU mirror has cert CN mismatch
    rpm2cpio xcb-util-cursor.rpm | cpio -idmv 2>/dev/null
    rm -f xcb-util-cursor.rpm
    echo "[setup_deps] xcb-util-cursor extracted to $DEPSDIR/usr/"
else
    echo "[setup_deps] xcb-util-cursor already present — skipping"
fi

cd "$TREE"

# ── Shared sources (locked against concurrent setup_deps on other systems) ──
# If another system's setup_deps.sh is already downloading pvsrc or Qt source,
# this flock will block until it finishes (up to 2 hours).
PV_SRC="$SOURCES/paraview-superbuild"
QT_SRC="$SOURCES/qt-everywhere-src-6.8.3"
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }
    echo "[setup_deps] acquired shared-sources lock"

    if [[ $SKIP_PVSRC -eq 0 ]]; then
        if [[ ! -d "$PV_SRC/.git" ]]; then
            echo "[setup_deps] Cloning paraview-superbuild..."
            git clone --depth 1 \
                https://gitlab.kitware.com/paraview/paraview-superbuild.git "$PV_SRC"
            cd "$PV_SRC" && git submodule update --init --recursive && cd "$TREE"
        else
            echo "[setup_deps] paraview-superbuild already cloned — skipping"
        fi
    fi

    if [[ $SKIP_QT -eq 0 ]]; then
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
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] frontera sources ready:"
echo "  deps   : $DEPSDIR/usr/"
echo "  pvsrc  : $PV_SRC"
echo "  qt src : $QT_SRC"
