#!/bin/bash
# fetch-third-party.sh — Download VisIt 3.5.0 third-party tarballs into
# sources/third-party/.  Called from setup_deps.sh while holding the
# shared-sources flock.  Idempotent: skips files already present.
set -euo pipefail

HERE="$(realpath "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)")"
TPDIR="$HERE/sources/third-party"

VISIT_TAG="v3.5.0"
TP_BASE="https://github.com/visit-dav/third-party/releases/download/${VISIT_TAG}"

FILE_URLS=(
    "cmake-3.26.6.tar.gz|https://github.com/Kitware/CMake/releases/download/v3.26.6/cmake-3.26.6.tar.gz"
    "zlib-1.3.1.tar.xz|${TP_BASE}/zlib-1.3.1.tar.xz"
    "ninja-1.12.1.tar.gz|${TP_BASE}/ninja-1.12.1.tar.gz"
    "Python-3.13.9.tgz|${TP_BASE}/Python-3.13.9.tgz"
    "VTK-9.5.0.tar.gz|${TP_BASE}/VTK-9.5.0.tar.gz"
    "llvm-6.0.1.src.tar.xz|${TP_BASE}/llvm-6.0.1.src.tar.xz"
    "cfe-6.0.1.src.tar.xz|${TP_BASE}/cfe-6.0.1.src.tar.xz"
    "mesa-17.3.9.tar.xz|${TP_BASE}/mesa-17.3.9.tar.xz"
    "glu-9.0.0.tar.gz|${TP_BASE}/glu-9.0.0.tar.gz"
    "qtbase-everywhere-src-6.4.2.tar.xz|${TP_BASE}/qtbase-everywhere-src-6.4.2.tar.xz"
    "qttools-everywhere-src-6.4.2.tar.xz|${TP_BASE}/qttools-everywhere-src-6.4.2.tar.xz"
    "qtsvg-everywhere-src-6.4.2.tar.xz|${TP_BASE}/qtsvg-everywhere-src-6.4.2.tar.xz"
    "libxkbcommon-1.7.0.tar.xz|${TP_BASE}/libxkbcommon-1.7.0.tar.xz"
    "meson-1.9.1.tar.gz|${TP_BASE}/meson-1.9.1.tar.gz"
    "libxcb-image-xcb-util-image-0.4.1.tar.gz|${TP_BASE}/libxcb-image-xcb-util-image-0.4.1.tar.gz"
    "libxcb-keysyms-xcb-util-keysyms-0.4.1.tar.gz|${TP_BASE}/libxcb-keysyms-xcb-util-keysyms-0.4.1.tar.gz"
    "libxcb-m4-xcb-util-m4-0.4.1.tar.gz|${TP_BASE}/libxcb-m4-xcb-util-m4-0.4.1.tar.gz"
    "libxcb-render-util-xcb-util-renderutil-0.3.10.tar.gz|${TP_BASE}/libxcb-render-util-xcb-util-renderutil-0.3.10.tar.gz"
    "libxcb-util-xcb-util-0.4.1.tar.gz|${TP_BASE}/libxcb-util-xcb-util-0.4.1.tar.gz"
    "libxcb-wm-xcb-util-wm-0.4.2.tar.gz|${TP_BASE}/libxcb-wm-xcb-util-wm-0.4.2.tar.gz"
    "macros-util-macros-1.20.2.tar.gz|${TP_BASE}/macros-util-macros-1.20.2.tar.gz"
    "icet-master-77c708f9090236b576669b74c53e9f105eedbd7e.tar.gz|${TP_BASE}/icet-master-77c708f9090236b576669b74c53e9f105eedbd7e.tar.gz"
)

mkdir -p "$TPDIR"
cd "$TPDIR"

echo "[fetch-third-party] Staging tarballs into: $TPDIR"

for entry in "${FILE_URLS[@]}"; do
    f="${entry%%|*}"
    url="${entry#*|}"
    if [[ -s "$f" ]]; then
        echo "  [have] $f"
        continue
    fi
    echo "  [fetch] $f"
    curl -fL --retry 3 -o "$f" "$url"
done

echo ""
echo "[fetch-third-party] Verifying..."
FAILED=0
for entry in "${FILE_URLS[@]}"; do
    f="${entry%%|*}"
    size=$(stat -c%s "$f" 2>/dev/null || echo 0)
    if [[ "$size" -lt 1024 ]]; then
        echo "  [ERROR] $f  ($size bytes — likely a failed download)"
        head -c 200 "$f" 2>/dev/null | sed 's/^/         /'
        FAILED=1
    else
        echo "  [OK]   $f  ($size bytes)"
    fi
done

[[ $FAILED -ne 0 ]] && { echo "[fetch-third-party] One or more downloads failed."; exit 1; }
echo "[fetch-third-party] All tarballs OK."
