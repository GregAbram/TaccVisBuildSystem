#!/bin/bash
# setup_deps.sh — Build patchelf (and, on ls6, chrpath + a segfault-fallback
# wrapper) into build/$SYSTEM/bin/, for use by:
#   - every project's prep_for_rpm.sh (Paraview, VTK, Visit, Qt6) — the
#     clean_rpaths() RPATH-cleanup step run before tarring up an install tree
#   - Paraview's own pv.bld/pvo.bld on systems where the ParaView superbuild's
#     internal fixup_bundle.unix.py needs patchelf/chrpath during the build
#     itself (currently only wired up on ls6; see Paraview/RPM-PACKAGING-NOTES.md)
#
# Promoted here (rather than living under Paraview/, where it originated)
# because it's a cross-project requirement, not a Paraview-specific one —
# same reasoning as Qt6's own promotion out of Paraview/ into its own
# top-level project.
#
# Only ls6 and vista need this: Frontera and Stampede3 both have a working
# system patchelf already, so this script is a no-op there.
#
# Usage: bash setup_deps.sh
#   SYSTEM=ls6 bash setup_deps.sh     # override hostname-based detection
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
    else
        echo "ERROR: cannot detect TACC system from hostname ($HN)"
        echo "       Export SYSTEM=<frontera|ls6|stampede3|vista> and re-run."
        exit 1
    fi
fi
echo "[tools/setup_deps] System : $SYSTEM"

if command -v patchelf >/dev/null 2>&1; then
    echo "[tools/setup_deps] system patchelf found ($(command -v patchelf)) — nothing to build."
    echo "                   (Frontera/Stampede3 normally land here; ls6's system"
    echo "                    patchelf, if any, segfaults on large ELFs — see below.)"
    exit 0
fi

TOOLS="$HERE/build/$SYSTEM"
mkdir -p "$TOOLS/bin"
cd "$TOOLS"

echo "[tools/setup_deps] No usable system patchelf — building patchelf 0.18.0 from source..."
if [[ ! -f bin/patchelf ]] && [[ ! -f bin/patchelf.real ]]; then
    curl -fsSL https://github.com/NixOS/patchelf/releases/download/0.18.0/patchelf-0.18.0.tar.bz2 | tar xj
    (cd patchelf-0.18.0 && ./configure --prefix="$TOOLS" && make -j4 install)
else
    echo "  patchelf already built"
fi

if [[ "$SYSTEM" == "ls6" ]]; then
    # patchelf (any version, including this freshly-built 0.18.0) segfaults on
    # ls6 doing --set-rpath on large ELFs (pvdataserver/pvpython/pvserver) —
    # see Paraview/RPM-PACKAGING-NOTES.md. Wrap it: on exit 139, fall back to
    # chrpath, which can shrink/replace rpaths without crashing.
    echo "[tools/setup_deps] Fetching chrpath 0.16 (ls6 patchelf-segfault workaround)..."
    if [[ ! -f bin/chrpath ]]; then
        curl -fsSLO https://download.rockylinux.org/pub/rocky/8/BaseOS/x86_64/os/Packages/c/chrpath-0.16-7.el8.x86_64.rpm
        rpm2cpio chrpath-0.16-7.el8.x86_64.rpm | cpio -idmv 2>/dev/null
        cp ./usr/bin/chrpath bin/
    else
        echo "  chrpath already present"
    fi

    if [[ ! -f bin/patchelf.real ]]; then
        echo "[tools/setup_deps] Installing patchelf → chrpath fallback wrapper..."
        mv bin/patchelf bin/patchelf.real
        cat > bin/patchelf << 'WRAPPER'
#!/bin/bash
_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${_DIR}/patchelf.real" "$@"
_EXIT=$?
if [[ $_EXIT -eq 139 ]] && [[ "${1:-}" == "--set-rpath" ]]; then
    "${_DIR}/chrpath" -r "${2}" "${@: -1}" 2>/dev/null && exit 0
    exit 0
fi
exit $_EXIT
WRAPPER
        chmod +x bin/patchelf
    fi
fi

echo ""
echo "[tools/setup_deps] $SYSTEM tools ready: $TOOLS/bin/"
echo "  add to PATH: export PATH=\"$TOOLS/bin:\$PATH\""
echo "  (prep_for_rpm.sh in every project does this automatically; pv.bld does"
echo "   too on ls6 — this is only needed manually for running patchelf by hand)"
