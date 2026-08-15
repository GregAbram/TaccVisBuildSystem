#!/bin/bash
# setup_deps.sh — Populate sources/vista/ for the Vista (aarch64 / GH200) build
# Run ONCE from a login node (internet access required) before qt6.bld / pv.bld.
#
# Sets up:
#   sources/vista/deps/usr/                         XCB/xkb devel RPMs (Rocky 9 aarch64)
#   sources/vista/deps/ispc-v1.21.0-linux.aarch64/  ISPC compiler binary
#   sources/vista/NVIDIA-OptiX-SDK-9.1.0-*/         OptiX SDK (must be obtained separately)
#   sources/paraview-superbuild/                     ParaView superbuild git clone (shared)
#   sources/qt-everywhere-src-6.8.3/                Qt source (shared)
#
# patchelf (needed by every project's prep_for_rpm.sh — vista has no system
# patchelf at all) is no longer built here — that's a cross-project need, not
# Paraview-specific, so it's promoted to ../../tools/setup_deps.sh. Run that
# too, once.
#
# Usage: bash setup_deps.sh [--skip-pvsrc]
#
# Qt6 is no longer built or fetched here — it's provided by the promoted
# ../../Qt6 project (see pv.bld/pvo.bld's QT6DIR). This script only sets up
# what ParaView itself still needs directly.
#
# NOTE: The OptiX SDK requires an NVIDIA developer account and cannot be
# downloaded automatically. After running this script, download:
#   NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64.sh
# from https://developer.nvidia.com/designworks/optix/downloads/legacy
# and run:
#   bash NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64.sh --skip-license \
#        --prefix=<TVBS>/sources/vista/NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccParaviewBuildSystem/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/vista"
DEPSDIR="$SRC_SYS/deps"

SKIP_PVSRC=0
for arg in "$@"; do
    case "$arg" in
        --skip-pvsrc) SKIP_PVSRC=1 ;;
    esac
done

# ── XCB/xkb deps (Rocky 9 aarch64) ───────────────────────────────────────
echo "[setup_deps] Fetching XCB/xkb RPMs for vista (Rocky 9 aarch64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR" || { echo "ERROR: could not cd to $DEPSDIR"; exit 1; }

ARCH=aarch64
APPSTREAM="https://dl.rockylinux.org/pub/rocky/9/AppStream/${ARCH}/os/Packages"
CRB="https://dl.rockylinux.org/pub/rocky/9/CRB/${ARCH}/os/Packages"

# Scrape the mirror directory listing for each package name and grab the
# latest matching RPM — same approach as ls6/stampede3 to avoid hardcoded
# version strings going stale when Rocky updates packages.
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

if [[ ! -f usr/lib64/libxcb.so ]]; then
    fetch_pkg "$APPSTREAM" l libxcb
    fetch_pkg "$APPSTREAM" l libxcb-devel
    fetch_pkg "$APPSTREAM" l libX11-xcb
    fetch_pkg "$APPSTREAM" l libxkbcommon
    fetch_pkg "$APPSTREAM" l libxkbcommon-devel
    fetch_pkg "$APPSTREAM" l libxkbcommon-x11
    fetch_pkg "$APPSTREAM" x xcb-util
    fetch_pkg "$APPSTREAM" x xcb-util-cursor
    fetch_pkg "$APPSTREAM" x xcb-util-cursor-devel
    fetch_pkg "$APPSTREAM" x xcb-util-image
    fetch_pkg "$APPSTREAM" x xcb-util-image-devel
    fetch_pkg "$APPSTREAM" x xcb-util-keysyms
    fetch_pkg "$APPSTREAM" x xcb-util-renderutil
    fetch_pkg "$APPSTREAM" x xcb-util-renderutil-devel
    fetch_pkg "$APPSTREAM" x xcb-util-wm
    fetch_pkg "$CRB"       x xcb-util-devel
    fetch_pkg "$CRB"       x xcb-util-keysyms-devel
    fetch_pkg "$CRB"       x xcb-util-wm-devel
    fetch_pkg "$CRB"       l libxkbcommon-x11-devel

    echo "[setup_deps] Extracting RPMs..."
    for rpm in *.rpm; do
        rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
    done

    PCDIR="$DEPSDIR/usr/lib64/pkgconfig"
    mkdir -p "$PCDIR"
    cat > "$PCDIR/xkbcommon-x11.pc" <<EOF
prefix=${DEPSDIR}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib64
includedir=\${prefix}/include
Name: xkbcommon-x11
Description: XKB library for X11, using xcb
Version: 1.0.3
Requires.private: xcb xcb-xkb xkbcommon
Libs: -L\${libdir} -lxkbcommon-x11
Cflags: -I\${includedir}
EOF
    echo "[setup_deps] XCB deps extracted."
else
    echo "[setup_deps] XCB deps already present — skipping"
fi

# ── ispc 1.21.0 (aarch64) ────────────────────────────────────────────────
ISPC_DIR="$DEPSDIR/ispc-v1.21.0-linux.aarch64"
if [[ ! -f "$ISPC_DIR/bin/ispc" ]]; then
    echo "[setup_deps] Fetching ispc 1.21.0 aarch64..."
    cd "$DEPSDIR"
    curl -fsSLO https://github.com/ispc/ispc/releases/download/v1.21.0/ispc-v1.21.0-linux.aarch64.tar.gz
    tar xf ispc-v1.21.0-linux.aarch64.tar.gz
    rm  -f ispc-v1.21.0-linux.aarch64.tar.gz
    echo "[setup_deps] ispc installed at $ISPC_DIR/bin/ispc"
else
    echo "[setup_deps] ispc already present"
fi

# ── OptiX SDK (manual step) ───────────────────────────────────────────────
OPTIX_DIR="$SRC_SYS/NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64"
if [[ ! -d "$OPTIX_DIR" ]]; then
    echo ""
    echo "[setup_deps] WARNING: OptiX SDK not found at:"
    echo "    $OPTIX_DIR"
    echo "  Download NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64.sh from:"
    echo "    https://developer.nvidia.com/designworks/optix/downloads/legacy"
    echo "  Then run:"
    echo "    bash NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64.sh --skip-license --prefix=$OPTIX_DIR"
    echo ""
fi

cd "$TREE"

# ── Shared sources (locked against concurrent setup_deps on other systems) ──
PV_SRC="$SOURCES/paraview-superbuild"
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }
    echo "[setup_deps] acquired shared-sources lock"

    if [[ $SKIP_PVSRC -eq 0 ]]; then
        if [[ ! -d "$PV_SRC/.git" ]]; then
            echo "[setup_deps] Cloning paraview-superbuild..."
            # Pinned to the v6.1.1 release tag (2026-08-15) -- was an
            # unpinned --depth 1 clone of the default branch, which
            # silently drifts as upstream progresses. Hit live: a fresh
            # clone landed on a commit whose versions.cmake no longer
            # offers "6.1.1"/"v6.1.1" as a paraview_SOURCE_SELECTION,
            # only "6.2.0-RC1"/"git"/"source" -- checking out the v6.1.1
            # tag directly restores the versions.cmake state from that
            # actual release, where the plain "6.1.1" selection genuinely
            # exists (see Paraview/*/paraview{,-osmesa}/p*.bld's own
            # -Dparaview_SOURCE_SELECTION=6.1.1, which depends on this).
            git clone --depth 1 --branch v6.1.1 \
                https://gitlab.kitware.com/paraview/paraview-superbuild.git "$PV_SRC"
            cd "$PV_SRC" && git submodule update --init --recursive && cd "$TREE"
        else
            # Self-heal: an already-cloned checkout might predate the
            # v6.1.1 pin above (e.g. cloned on some other system, or
            # before this fix landed here), left floating on whatever
            # commit its own original unpinned clone happened to grab.
            # Don't just trust "already cloned" -- verify it's actually
            # at v6.1.1 and fix in place if not, so this self-corrects on
            # every system without a manual `git checkout` (hit live:
            # vista's own checkout needed exactly this).
            cd "$PV_SRC"
            CURRENT_SHA="$(git rev-parse HEAD 2>/dev/null || true)"
            TARGET_SHA="$(git rev-parse v6.1.1^{commit} 2>/dev/null || true)"
            if [[ -n "$TARGET_SHA" && "$CURRENT_SHA" == "$TARGET_SHA" ]]; then
                echo "[setup_deps] paraview-superbuild already at v6.1.1"
            else
                echo "[setup_deps] paraview-superbuild exists but isn't at v6.1.1 -- fixing in place"
                # pv.bld's own patch-wslink-project.sh/patch-cmake-policy-
                # minimum.sh modify CMakeLists.txt/paraview.bundle.unix.cmake
                # in place, in this same shared checkout, on every run --
                # a previous (failed) build can leave those uncommitted,
                # which blocks `git checkout` entirely (hit live on vista).
                # Safe to discard: pv.bld re-applies them fresh immediately
                # after setup_deps.sh finishes, every time it runs.
                git reset --hard
                git fetch --depth 1 origin tag v6.1.1
                git checkout v6.1.1
                git submodule update --init --recursive
            fi
            cd "$TREE"
        fi
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] vista sources ready:"
echo "  xcb deps : $DEPSDIR/usr/"
echo "  ispc     : $ISPC_DIR/bin/ispc"
echo "  optix    : $OPTIX_DIR  $( [[ -d $OPTIX_DIR ]] && echo '✓' || echo '← MISSING (see above)' )"
echo "  (patchelf: run ../../tools/setup_deps.sh separately, once)"
