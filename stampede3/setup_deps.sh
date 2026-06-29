#!/bin/bash
# setup_deps.sh — Populate sources/stampede3/ for the Stampede3 build
# Run ONCE from a login node (internet access required) before qt6.bld / pv.bld.
#
# Sets up:
#   sources/stampede3/deps/           XCB/xkb devel RPMs (Rocky 8 x86_64)
#   sources/paraview-superbuild/      ParaView superbuild git clone (shared)
#   sources/qt-everywhere-src-6.8.3/ Qt source (shared)
#
# Usage: bash setup_deps.sh [--skip-qt] [--skip-pvsrc]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccParaviewBuildSystem/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/stampede3"
DEPSDIR="$SRC_SYS/deps"

SKIP_QT=0; SKIP_PVSRC=0
for arg in "$@"; do
    case "$arg" in
        --skip-qt)    SKIP_QT=1 ;;
        --skip-pvsrc) SKIP_PVSRC=1 ;;
    esac
done

# ── XCB/xkb deps (Rocky 8 x86_64) ────────────────────────────────────────
# Identical package set as ls6 — both run Rocky 8 x86_64.
echo "[setup_deps] Fetching XCB/xkb RPMs for stampede3 (Rocky 8 x86_64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR" || { echo "ERROR: could not cd to $DEPSDIR"; exit 1; }

ARCH=x86_64
APPSTREAM="https://dl.rockylinux.org/pub/rocky/8/AppStream/${ARCH}/os/Packages"
BASEOS="https://dl.rockylinux.org/pub/rocky/8/BaseOS/${ARCH}/os/Packages"
POWERTOOLS="https://dl.rockylinux.org/pub/rocky/8/PowerTools/${ARCH}/os/Packages"
CRB="https://dl.rockylinux.org/pub/rocky/8/CRB/${ARCH}/os/Packages"
EPEL="https://dl.fedoraproject.org/pub/epel/8/Everything/${ARCH}/Packages"

fetch_pkg() {
    local repo="$1" letterdir="$2" pkgname="$3"
    local listing_url="${repo}/${letterdir}/"
    local fname
    fname=$(curl -fsL "$listing_url" \
        | grep -oE "${pkgname}-[0-9][^\"]*\.${ARCH}\.rpm" \
        | sort -V | tail -n1 || true)
    [[ -z "$fname" ]] && { echo "  !! not found: $pkgname"; return 0; }
    [[ -f "$fname" ]]  && { echo "  have $fname"; return 0; }
    echo "  fetching $fname"
    curl -fsSLO "${listing_url}${fname}"
}

fetch_pkg "$BASEOS"     l libxcb
fetch_pkg "$APPSTREAM"  l libxcb-devel
fetch_pkg "$BASEOS"     l libX11-xcb
fetch_pkg "$APPSTREAM"  l libxkbcommon
fetch_pkg "$APPSTREAM"  l libxkbcommon-devel
fetch_pkg "$APPSTREAM"  l libxkbcommon-x11
fetch_pkg "$APPSTREAM"  x xcb-util
fetch_pkg "$APPSTREAM"  x xcb-util-image
fetch_pkg "$APPSTREAM"  x xcb-util-keysyms
fetch_pkg "$APPSTREAM"  x xcb-util-renderutil
fetch_pkg "$APPSTREAM"  x xcb-util-wm
fetch_pkg "$EPEL"       x xcb-util-cursor
fetch_pkg "$EPEL"       x xcb-util-cursor-devel
for repo in "$POWERTOOLS" "$CRB"; do
    fetch_pkg "$repo" x xcb-util-devel
    fetch_pkg "$repo" x xcb-util-image-devel
    fetch_pkg "$repo" x xcb-util-keysyms-devel
    fetch_pkg "$repo" x xcb-util-renderutil-devel
    fetch_pkg "$repo" x xcb-util-wm-devel
    fetch_pkg "$repo" l libxkbcommon-x11-devel
done

echo "[setup_deps] Extracting RPMs..."
for rpm in *.rpm; do
    [[ -e "$rpm" ]] || continue
    rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
done

PCDIR="$DEPSDIR/usr/lib64/pkgconfig"
mkdir -p "$PCDIR"

if compgen -G "${PCDIR}/*.pc" >/dev/null; then
    for pc in "${PCDIR}"/*.pc; do
        if grep -qE '^(prefix|exec_prefix)=/usr$|^(libdir|includedir)=/usr/' "$pc"; then
            sed -i \
                -e "s|^prefix=/usr\$|prefix=${DEPSDIR}/usr|" \
                -e "s|^exec_prefix=/usr\$|exec_prefix=${DEPSDIR}/usr|" \
                -e "s|^libdir=/usr/lib64\$|libdir=${DEPSDIR}/usr/lib64|" \
                -e "s|^includedir=/usr/include\$|includedir=${DEPSDIR}/usr/include|" \
                "$pc"
        fi
    done
fi

_synth_pc() {
    local name="$1" desc="$2" ver="$3" requires="$4" lib="$5"
    local f="$PCDIR/${name}.pc"
    [[ -f "$f" ]] && { echo "  $name.pc already present"; return; }
    cat > "$f" <<EOF
prefix=${DEPSDIR}/usr
libdir=\${prefix}/lib64
includedir=\${prefix}/include
Name: $name
Description: $desc
Version: $ver
Requires: $requires
Libs: -L\${libdir} $lib
Cflags: -I\${includedir}
EOF
    echo "  synthesized $name.pc"
}

XKBVER=$(rpm -q --queryformat '%{VERSION}' -p libxkbcommon-x11-devel-*.rpm 2>/dev/null | head -1 || echo 0.0.0)
CURSORVER=$(rpm -q --queryformat '%{VERSION}' -p xcb-util-cursor-devel-*.rpm 2>/dev/null | head -1 || echo 0.0.0)
RENDERUTILVER=$(rpm -q --queryformat '%{VERSION}' -p xcb-util-renderutil-[0-9]*.rpm 2>/dev/null | head -1 || echo 0.0.0)
IMAGEVER=$(rpm -q --queryformat '%{VERSION}' -p xcb-util-image-[0-9]*.rpm 2>/dev/null | head -1 || echo 0.0.0)

_synth_pc xkbcommon-x11   "XKB X11 support"   "$XKBVER"      "xkbcommon"                    "-lxkbcommon-x11"
_synth_pc xcb-cursor       "XCB cursor"         "$CURSORVER"   "xcb xcb-renderutil xcb-image" "-lxcb-cursor"
_synth_pc xcb-renderutil   "XCB render util"    "$RENDERUTILVER" "xcb xcb-render"             "-lxcb-render-util"
_synth_pc xcb-image        "XCB image"          "$IMAGEVER"    "xcb xcb-shm"                  "-lxcb-image"

cd "$TREE"

# ── Shared sources (locked against concurrent setup_deps on other systems) ──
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
            echo "[setup_deps] paraview-superbuild already cloned"
        fi
    fi

    if [[ $SKIP_QT -eq 0 ]]; then
        if [[ ! -d "$QT_SRC" ]]; then
            echo "[setup_deps] Downloading Qt 6.8.3 source..."
            cd "$SOURCES"
            curl -fsSLO https://download.qt.io/archive/qt/6.8/6.8.3/single/qt-everywhere-src-6.8.3.tar.xz
            tar xf qt-everywhere-src-6.8.3.tar.xz && rm -f qt-everywhere-src-6.8.3.tar.xz
            cd "$TREE"
        else
            echo "[setup_deps] Qt source already present"
        fi
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] stampede3 sources ready:"
echo "  deps : $DEPSDIR/usr/"
