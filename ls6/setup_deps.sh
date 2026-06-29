#!/bin/bash
# setup_deps.sh — Populate sources/ls6/ for the Lonestar6 build
# Run ONCE from a login node (internet access required) before qt6.bld / pv.bld.
#
# Sets up:
#   sources/ls6/deps/             XCB/xkb devel RPMs extracted (for Qt xcb plugin)
#   sources/ls6/tools/            patchelf 0.18 + chrpath (patchelf 0.12 segfaults on ls6)
#   sources/paraview-superbuild/  ParaView superbuild git clone (shared)
#   sources/qt-everywhere-src-6.8.3/  Qt source (shared)
#
# Usage: bash setup_deps.sh [--skip-qt] [--skip-pvsrc]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccParaviewBuildSystem/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/ls6"
DEPSDIR="$SRC_SYS/deps"
TOOLS="$SRC_SYS/tools"

SKIP_QT=0; SKIP_PVSRC=0
for arg in "$@"; do
    case "$arg" in
        --skip-qt)    SKIP_QT=1 ;;
        --skip-pvsrc) SKIP_PVSRC=1 ;;
    esac
done

# ── XCB/xkb deps (Rocky 8 x86_64) ────────────────────────────────────────
# Qt6 xcb platform plugin needs these; they're not installed on ls6 login/compute nodes.
echo "[setup_deps] Fetching XCB/xkb RPMs for ls6 (Rocky 8 x86_64)..."
mkdir -p "$DEPSDIR" "$TOOLS/bin"
cd "$DEPSDIR" || { echo "ERROR: could not cd to $DEPSDIR (mkdir exit $?)"; exit 1; }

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

# Patch absolute /usr paths in .pc files to point at DEPSDIR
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

# Synthesize .pc files not shipped by any RPM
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

_synth_pc xkbcommon-x11   "XKB X11 support for xkbcommon" "$XKBVER"      "xkbcommon"              "-lxkbcommon-x11"
_synth_pc xcb-cursor       "XCB cursor library"             "$CURSORVER"   "xcb xcb-renderutil xcb-image" "-lxcb-cursor"
_synth_pc xcb-renderutil   "XCB render utility"             "$RENDERUTILVER" "xcb xcb-render"      "-lxcb-render-util"
_synth_pc xcb-image        "XCB image library"              "$IMAGEVER"    "xcb xcb-shm"            "-lxcb-image"

cd "$TREE"

# ── patchelf 0.18.0 + chrpath ─────────────────────────────────────────────
# patchelf ≤ 0.17 (including EPEL8's 0.12) segfaults on large ELFs on ls6.
# The pv.bld script wraps the installed patchelf binary with a chrpath
# fallback — these binaries just need to be present in sources/ls6/tools/.
echo "[setup_deps] Building patchelf 0.18.0..."
cd "$TOOLS"
if [[ ! -f bin/patchelf ]]; then
    curl -fsSL https://github.com/NixOS/patchelf/releases/download/0.18.0/patchelf-0.18.0.tar.bz2 | tar xj
    (cd patchelf-0.18.0 && ./configure --prefix="$TOOLS" && make -j4 install)
else
    echo "  patchelf already built"
fi

echo "[setup_deps] Fetching chrpath 0.16..."
if [[ ! -f bin/chrpath ]]; then
    curl -fsSLO https://download.rockylinux.org/pub/rocky/8/BaseOS/x86_64/os/Packages/c/chrpath-0.16-7.el8.x86_64.rpm
    rpm2cpio chrpath-0.16-7.el8.x86_64.rpm | cpio -idmv 2>/dev/null
    cp ./usr/bin/chrpath bin/
else
    echo "  chrpath already present"
fi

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
            tar xf qt-everywhere-src-6.8.3.tar.xz
            rm  -f qt-everywhere-src-6.8.3.tar.xz
            cd "$TREE"
        else
            echo "[setup_deps] Qt source already present"
        fi
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] ls6 sources ready:"
echo "  deps  : $DEPSDIR/usr/"
echo "  tools : $TOOLS/bin/  (patchelf $(${TOOLS}/bin/patchelf --version 2>&1), chrpath)"
