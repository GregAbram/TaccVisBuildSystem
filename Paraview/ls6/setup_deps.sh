#!/bin/bash
# setup_deps.sh — Populate sources/ls6/ for the Lonestar6 build
# Run ONCE from a login node (internet access required) before pv.bld.
#
# Qt6 is no longer built or fetched here — it's provided by the promoted
# ../../Qt6 project (see pv.bld/pvo.bld's QT6DIR). This script only sets up
# what ParaView itself still needs directly.
#
# Sets up:
#   sources/ls6/deps/             XCB/xkb devel RPMs extracted (for Qt xcb plugin)
#   sources/paraview-superbuild/  ParaView superbuild git clone (shared)
#
# patchelf/chrpath (needed by pv.bld and every project's prep_for_rpm.sh) are
# no longer built here — that's a cross-project need, not Paraview-specific,
# so it's promoted to ../../tools/setup_deps.sh. Run that too, once.
#
# Usage: bash setup_deps.sh [--skip-pvsrc]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccParaviewBuildSystem/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/ls6"
DEPSDIR="$SRC_SYS/deps"

SKIP_PVSRC=0
for arg in "$@"; do
    case "$arg" in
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
echo "[setup_deps] ls6 sources ready:"
echo "  deps  : $DEPSDIR/usr/"
echo "  (patchelf/chrpath: run ../../tools/setup_deps.sh separately, once)"
