#!/bin/bash
# setup_deps.sh — Stampede3 (Rocky 8 x86_64, intel/24.0 + OpenMPI)
#
# Rocky 8 x86_64 — identical RPM set to ls6.
#
# Sets up:
#   sources/visit/              VisIt 3.5.0 git clone (shared)
#   sources/third-party/        all third-party tarballs (shared)
#   sources/stampede3/deps/usr/ XCB/xkb devel RPMs (Rocky 8 x86_64)
#   build/stampede3/{src,visit,third_party}/
#
# Run from a LOGIN NODE (internet access required).
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/stampede3"
DEPSDIR="$SRC_SYS/deps"
BUILD="$TREE/build/stampede3"

git config --global url."https://github.com/".insteadOf git@github.com:     2>/dev/null || true
git config --global url."https://github.com/".insteadOf ssh://git@github.com/ 2>/dev/null || true

# ── XCB/xkb deps (Rocky 8 x86_64 — same as ls6) ─────────────────────────────
echo "[setup_deps] Fetching XCB/xkb RPMs for stampede3 (Rocky 8 x86_64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR"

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

if [[ ! -f usr/lib64/libxcb.so ]]; then
    fetch_pkg "$BASEOS"    l libxcb
    fetch_pkg "$APPSTREAM" l libxcb-devel
    fetch_pkg "$BASEOS"    l libxcb-glx
    fetch_pkg "$APPSTREAM" l libxcb-glx-devel
    fetch_pkg "$BASEOS"    l libX11-xcb
    fetch_pkg "$APPSTREAM" l libxkbcommon
    fetch_pkg "$APPSTREAM" l libxkbcommon-devel
    fetch_pkg "$APPSTREAM" l libxkbcommon-x11
    fetch_pkg "$APPSTREAM" x xcb-util
    fetch_pkg "$APPSTREAM" x xcb-util-image
    fetch_pkg "$APPSTREAM" x xcb-util-keysyms
    fetch_pkg "$APPSTREAM" x xcb-util-renderutil
    fetch_pkg "$APPSTREAM" x xcb-util-wm
    fetch_pkg "$EPEL"      x xcb-util-cursor
    fetch_pkg "$EPEL"      x xcb-util-cursor-devel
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
            sed -i \
                -e "s|^prefix=/usr\$|prefix=${DEPSDIR}/usr|" \
                -e "s|^exec_prefix=/usr\$|exec_prefix=${DEPSDIR}/usr|" \
                -e "s|^libdir=/usr/lib64\$|libdir=${DEPSDIR}/usr/lib64|" \
                -e "s|^includedir=/usr/include\$|includedir=${DEPSDIR}/usr/include|" \
                "$pc" 2>/dev/null || true
        done
    fi

    _synth_pc() {
        local name="$1" desc="$2" ver="$3" requires="$4" lib="$5"
        local f="$PCDIR/${name}.pc"
        [[ -f "$f" ]] && return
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

    _synth_pc xkbcommon-x11 "XKB X11 support for xkbcommon" "$XKBVER" "xkbcommon" "-lxkbcommon-x11"
    _synth_pc xcb-cursor     "XCB cursor library"             "$CURSORVER" "xcb xcb-renderutil xcb-image" "-lxcb-cursor"
    _synth_pc xcb-renderutil "XCB render utility"             "$RENDERUTILVER" "xcb xcb-render" "-lxcb-render-util"
    _synth_pc xcb-image      "XCB image library"              "$IMAGEVER" "xcb xcb-shm" "-lxcb-image"

    echo "[setup_deps] XCB deps ready."
else
    echo "[setup_deps] XCB deps already extracted — skipping"
fi

cd "$TREE"

# ── Shared sources ────────────────────────────────────────────────────────────
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }

    if [[ ! -d "$SOURCES/visit/.git" ]]; then
        echo "[setup_deps] Cloning VisIt 3.5.0..."
        # GIT_LFS_SKIP_SMUDGE=1: visit-dav/visit tracks its regression-test
        # data (data/*.pdb, *.silo, etc.) via LFS, which this build never
        # touches -- only the source tree under CMakeLists.txt matters here.
        # Hit live (2026-08-16): upstream's own LFS budget was exhausted
        # ("This repository exceeded its LFS budget"), which aborts a plain
        # `git clone` mid-checkout even though every file we actually need
        # already transferred fine. Skipping the smudge filter leaves LFS
        # pointer files (small text stubs) in place for the untouched data/
        # dir instead of fetching the real blobs, so the clone/checkout
        # completes regardless of upstream's LFS quota.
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

    bash "$TREE/fetch-third-party.sh"

) 9>"$SOURCES/.shared-sources.lock"

# ── Per-system workspace ──────────────────────────────────────────────────────
mkdir -p "$BUILD"

if [[ ! -f "$BUILD/src/CMakeLists.txt" ]]; then
    echo "[setup_deps] Rsyncing sources/visit/ → build/stampede3/src/ ..."
    rsync -a "$SOURCES/visit/" "$BUILD/src/"
fi

if [[ ! -f "$BUILD/visit/CMakeLists.txt" ]]; then
    echo "[setup_deps] Populating build/stampede3/visit/ ..."
    rsync -a --exclude='/visit/' --exclude='/third_party/' \
        "$BUILD/src/" "$BUILD/visit/"
fi

mkdir -p "$BUILD/third_party"
for f in "$SOURCES/third-party/"*; do
    ln -sf "$f" "$BUILD/third_party/$(basename "$f")" 2>/dev/null || true
done

CMAKE_TB="cmake-3.24.4.tar.gz"
[[ ! -f "$BUILD/$CMAKE_TB" ]] && ln -sf "$SOURCES/third-party/$CMAKE_TB" "$BUILD/$CMAKE_TB"

echo ""
echo "[setup_deps] stampede3 workspace ready:"
echo "  deps/usr/ : $DEPSDIR/usr/"
echo "  src/      : $BUILD/src/"
echo "  visit/    : $BUILD/visit/"
