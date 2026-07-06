#!/bin/bash
# build.sh — top-level dispatcher for TaccVisBuildSystem
#
# Detects the current TACC system from hostname, then builds the requested app
# (or all of them) by delegating to that submodule's own build.sh.
#
# Usage:
#   bash build.sh [qt6|paraview|visit|vtk|all]
#   SYSTEM=ls6 bash build.sh paraview     # override system detection
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── System detection ─────────────────────────────────────────────────────────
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
export SYSTEM
echo "[build.sh] System : $SYSTEM"

APP="$(echo "${1:-all}" | tr '[:upper:]' '[:lower:]')"

build_qt6() {
    if [[ ! -f "$HERE/Qt6/build.sh" ]]; then
        echo "[build.sh] ERROR: Qt6/build.sh not found"
        return 1
    fi
    echo "[build.sh] === Qt6 ($SYSTEM) ==="
    (cd "$HERE/Qt6" && bash build.sh)
}

build_paraview() {
    local pdir="$HERE/Paraview/$SYSTEM"
    if [[ ! -f "$pdir/setup_deps.sh" ]]; then
        echo "[build.sh] ERROR: Paraview/$SYSTEM/setup_deps.sh not found"
        return 1
    fi
    # Deliberately NOT going through Paraview/build.sh here -- it always
    # calls setup_deps.sh with no arguments before dispatching to any step,
    # which (unaware Qt6 is promoted) re-fetches the Qt source tarball every
    # time for no reason. --skip-qt avoids that; paraview-superbuild itself
    # is still fetched normally. pv.bld/pvo.bld invoked directly since their
    # own qt6 is skipped too (see Paraview's git log for the promotion commit).
    echo "[build.sh] === Paraview ($SYSTEM) — setup_deps (--skip-qt) ==="
    bash "$pdir/setup_deps.sh" --skip-qt || {
        echo "[build.sh] FAILED: Paraview setup_deps.sh"
        return 1
    }

    echo "[build.sh] === Paraview ($SYSTEM) — GUI ==="
    bash "$pdir/paraview/pv.bld" || return 1

    echo "[build.sh] === Paraview ($SYSTEM) — OSMesa ==="
    bash "$pdir/paraview-osmesa/pvo.bld"
}

build_visit() {
    if [[ ! -f "$HERE/Visit/build.sh" ]]; then
        echo "[build.sh] ERROR: Visit/build.sh not found"
        return 1
    fi
    echo "[build.sh] === Visit ($SYSTEM) ==="
    (cd "$HERE/Visit" && bash build.sh all)
}

build_vtk() {
    echo "[build.sh] VTK: not implemented yet — see VTK/NOTES.md"
    echo "[build.sh]   (tabled pending the qt6 module; placeholder only)"
    return 1
}

RC=0
case "$APP" in
    qt6)      build_qt6      || RC=1 ;;
    paraview) build_paraview || RC=1 ;;
    visit)    build_visit    || RC=1 ;;
    vtk)      build_vtk      || RC=1 ;;
    all)
        build_qt6;      [[ $? -ne 0 ]] && RC=1
        build_paraview; [[ $? -ne 0 ]] && RC=1
        build_visit;    [[ $? -ne 0 ]] && RC=1
        build_vtk;      [[ $? -ne 0 ]] && RC=1
        ;;
    *)
        echo "Usage: $0 [qt6|paraview|visit|vtk|all]"
        exit 1
        ;;
esac

echo ""
echo "[build.sh] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
