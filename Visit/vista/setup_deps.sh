#!/bin/bash
# setup_deps.sh — Vista (Rocky 9.7 / aarch64 / GH200)
#
# Sets up:
#   sources/visit/            VisIt 3.5.0 git clone (shared)
#   sources/third-party/      all third-party tarballs (shared)
#   sources/vista/deps/usr/   XCB/xkb devel RPMs (Rocky 9 aarch64)
#   build/vista/{src,visit,third_party}/
#
# Run from a LOGIN NODE (internet access required).
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/vista"
DEPSDIR="$SRC_SYS/deps"
BUILD="$TREE/build/vista"

git config --global url."https://github.com/".insteadOf git@github.com:     2>/dev/null || true
git config --global url."https://github.com/".insteadOf ssh://git@github.com/ 2>/dev/null || true

# ── XCB/xkb deps (Rocky 9 aarch64) ──────────────────────────────────────────
echo "[setup_deps] Fetching XCB/xkb RPMs for vista (Rocky 9 aarch64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR"

ARCH=aarch64
APPSTREAM="https://dl.rockylinux.org/pub/rocky/9/AppStream/${ARCH}/os/Packages"
CRB="https://dl.rockylinux.org/pub/rocky/9/CRB/${ARCH}/os/Packages"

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
    fetch_pkg "$APPSTREAM" l libxcb-glx
    fetch_pkg "$APPSTREAM" l libxcb-glx-devel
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
        [[ -e "$rpm" ]] || continue
        rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
    done

    PCDIR="$DEPSDIR/usr/lib64/pkgconfig"
    mkdir -p "$PCDIR"

    if [[ ! -f "$PCDIR/xkbcommon-x11.pc" ]]; then
        XKBVER=$(rpm -q --queryformat '%{VERSION}' -p libxkbcommon-x11-[0-9]*.rpm 2>/dev/null | head -1 || echo 1.0.3)
        cat > "$PCDIR/xkbcommon-x11.pc" <<EOF
prefix=${DEPSDIR}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib64
includedir=\${prefix}/include
Name: xkbcommon-x11
Description: XKB library for X11, using xcb
Version: ${XKBVER}
Requires.private: xcb xcb-xkb xkbcommon
Libs: -L\${libdir} -lxkbcommon-x11
Cflags: -I\${includedir}
EOF
        echo "  synthesized xkbcommon-x11.pc"
    fi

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

    bash "$TREE/fetch-third-party.sh"

) 9>"$SOURCES/.shared-sources.lock"

# ── Per-system workspace ──────────────────────────────────────────────────────
mkdir -p "$BUILD"

if [[ ! -f "$BUILD/src/CMakeLists.txt" ]]; then
    echo "[setup_deps] Rsyncing sources/visit/ → build/vista/src/ ..."
    rsync -a "$SOURCES/visit/" "$BUILD/src/"
fi

if [[ ! -f "$BUILD/visit/CMakeLists.txt" ]]; then
    echo "[setup_deps] Populating build/vista/visit/ ..."
    rsync -a --exclude='/visit/' --exclude='/third_party/' \
        "$BUILD/src/" "$BUILD/visit/"
fi

mkdir -p "$BUILD/third_party"
for f in "$SOURCES/third-party/"*; do
    ln -sf "$f" "$BUILD/third_party/$(basename "$f")" 2>/dev/null || true
done

CMAKE_TB="cmake-3.26.6.tar.gz"
[[ ! -f "$BUILD/$CMAKE_TB" ]] && ln -sf "$SOURCES/third-party/$CMAKE_TB" "$BUILD/$CMAKE_TB"

echo ""
echo "[setup_deps] vista workspace ready:"
echo "  deps/usr/ : $DEPSDIR/usr/"
echo "  src/      : $BUILD/src/"
echo "  visit/    : $BUILD/visit/"
