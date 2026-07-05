#!/bin/bash
# setup_deps.sh — Populate sources/frontera/ for the Frontera build
# Run ONCE from a login node (internet access required) before qt6.bld / pv.bld.
#
# Sets up:
#   sources/frontera/deps/usr/          XCB/xkb devel RPMs extracted (for Qt xcb plugin)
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

# ── XCB/xkb deps (RHEL 7 / CentOS 7 x86_64) ──────────────────────────────
# libxcb/libxcb-devel/xcb-util/libxkbcommon* are present on the base image,
# but Qt6's qxcb platform plugin (and the xcbglintegrations GLX plugin) also
# need xcb-util-image/keysyms/renderutil/wm, xcb-util-cursor, and
# libxkbcommon-x11-devel — none of which are installed, and none of which
# are on EPEL 7 except xcb-util-cursor(-devel). The rest ship in the base
# CentOS 7 "os" repo. Versions pinned to CentOS 7.9.2009 (vault.centos.org).
echo "[setup_deps] Fetching XCB/xkb RPMs for Frontera (RHEL 7 x86_64)..."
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
    # xkbcommon-x11.pc, xcb-cursor.pc) — no synthesis needed, unlike ls6/stampede3.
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
