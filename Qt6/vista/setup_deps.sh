#!/bin/bash
# setup_deps.sh — Vista (Rocky 9 / aarch64 / GH200) Qt6 build
#
# Sets up:
#   sources/vista/deps/usr/            XCB/xkb devel RPMs (Rocky 9 aarch64)
#   sources/qt-everywhere-src-6.8.3/  Qt source (shared across systems)
#
# Run from a LOGIN NODE (internet access required).
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/vista"
DEPSDIR="$SRC_SYS/deps"

# ── XCB/xkb deps (Rocky 9 aarch64) ───────────────────────────────────────
echo "[setup_deps] Fetching XCB/xkb RPMs for vista (Rocky 9 aarch64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR"

ARCH=aarch64
APPSTREAM="https://dl.rockylinux.org/pub/rocky/9/AppStream/${ARCH}/os/Packages"
CRB="https://dl.rockylinux.org/pub/rocky/9/CRB/${ARCH}/os/Packages"

# Scrape the mirror directory listing for each package name and grab the
# latest matching RPM — avoids hardcoded version strings going stale when
# Rocky updates packages.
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
    echo "[setup_deps] XCB deps extracted."
else
    echo "[setup_deps] XCB deps already present — skipping"
fi

cd "$TREE"

# ── Shared Qt source (locked against concurrent setup_deps on other systems) ──
QT_SRC="$SOURCES/qt-everywhere-src-6.8.3"
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }

    if [[ ! -d "$QT_SRC" ]]; then
        echo "[setup_deps] Downloading Qt 6.8.3 source..."
        cd "$SOURCES"
        curl -fsSLO https://download.qt.io/archive/qt/6.8/6.8.3/single/qt-everywhere-src-6.8.3.tar.xz
        tar xf qt-everywhere-src-6.8.3.tar.xz && rm -f qt-everywhere-src-6.8.3.tar.xz
        cd "$TREE"
    else
        echo "[setup_deps] Qt source already present"
    fi

) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] vista sources ready:"
echo "  xcb deps : $DEPSDIR/usr/"
echo "  qt src   : $QT_SRC"
