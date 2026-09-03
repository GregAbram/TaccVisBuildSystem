#!/bin/bash
# build.sh — top-level dispatcher for TaccVisBuildSystem
#
# Detects the current TACC system from hostname, then builds the requested app
# (or all of them) by delegating to that submodule's own build.sh.
#
# Usage:
#   bash build.sh [qt6|paraview|visit|vtk|all] [-c|-C]
#   SYSTEM=ls6 bash build.sh paraview     # override system detection
#
# Each project tracks its own build state in build/$SYSTEM/<variant>.state
# (not-started|in-progress|done). Default behavior obeys that state — a
# variant already marked "done" is skipped entirely (no setup_deps.sh/cmake/
# make re-invoked). Pass -c to force a clean restart instead: wipes that
# variant's build/$SYSTEM/ and sources/$SYSTEM/ (not the shared cross-system
# source clones — VTK's git checkout, ParaView's superbuild clone, etc. —
# since those are used by every system, not just this one) and rebuilds from
# scratch. -c can appear anywhere in the argument list.
#
# -C (2026-08-15) is -c plus also wiping the shared cross-system source
# clones -c deliberately leaves alone -- currently only wired up for
# Paraview's own sources/paraview-superbuild. Added after repeatedly
# chasing an already-cloned superbuild checkout into various broken/dirty
# states (wrong pinned tag, uncommitted patches at multiple submodule
# levels blocking `git checkout`) with reactive `git reset --hard` fixes --
# wiping and re-cloning fresh sidesteps that whole class of problem at
# once instead of patching each new way it can go wrong. Passed through to
# Paraview's own build.sh as -C; Qt6/Visit/VTK don't understand -C yet, so
# they get plain -c (normal clean, shared sources untouched) instead of an
# unrecognized flag.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLEAN=0
CLOBBER=0
ARGS=()
for a in "$@"; do
    if [[ "$a" == "-c" ]]; then
        CLEAN=1
    elif [[ "$a" == "-C" ]]; then
        CLEAN=1
        CLOBBER=1
    else
        ARGS+=("$a")
    fi
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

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

CLEAN_FLAG=()
[[ "$CLEAN" -eq 1 ]] && CLEAN_FLAG=(-c)

# Paraview is the only sub-project that understands -C right now (see the
# usage comment above) -- give it -C when requested, everyone else gets
# the plain -c already set above.
PARAVIEW_CLEAN_FLAG=("${CLEAN_FLAG[@]+"${CLEAN_FLAG[@]}"}")
[[ "$CLOBBER" -eq 1 ]] && PARAVIEW_CLEAN_FLAG=(-C)

build_qt6() {
    if [[ ! -f "$HERE/Qt6/build.sh" ]]; then
        echo "[build.sh] ERROR: Qt6/build.sh not found"
        return 1
    fi
    echo "[build.sh] === Qt6 ($SYSTEM) ==="
    (cd "$HERE/Qt6" && bash build.sh "${CLEAN_FLAG[@]+"${CLEAN_FLAG[@]}"}")
}

build_paraview() {
    if [[ ! -f "$HERE/Paraview/build.sh" ]]; then
        echo "[build.sh] ERROR: Paraview/build.sh not found"
        return 1
    fi
    # Paraview/build.sh's own "all" now just does pv.bld + pvo.bld -- its
    # qt6.bld step and Qt-fetching setup_deps.sh logic were removed once Qt6
    # was promoted (see Paraview's git log), so delegating normally is safe
    # again (no more redundant Qt6 rebuild to route around).
    echo "[build.sh] === Paraview ($SYSTEM) ==="
    (cd "$HERE/Paraview" && bash build.sh all "${PARAVIEW_CLEAN_FLAG[@]+"${PARAVIEW_CLEAN_FLAG[@]}"}")
}

build_visit() {
    if [[ ! -f "$HERE/Visit/build.sh" ]]; then
        echo "[build.sh] ERROR: Visit/build.sh not found"
        return 1
    fi
    echo "[build.sh] === Visit ($SYSTEM) ==="
    (cd "$HERE/Visit" && bash build.sh all "${CLEAN_FLAG[@]+"${CLEAN_FLAG[@]}"}")
}

build_vtk() {
    if [[ ! -f "$HERE/VTK/build.sh" ]]; then
        echo "[build.sh] ERROR: VTK/build.sh not found"
        return 1
    fi
    # VTK/build.sh's "all" runs the GUI (vtk) then headless/OSMesa (vtk-osmesa)
    # variants — same shape as Paraview/Visit's "all". Points at the promoted
    # Qt6/ install like Paraview does, not an admin-managed qt6 module (that
    # plan was superseded — see VTK/NOTES.md).
    echo "[build.sh] === VTK ($SYSTEM) ==="
    (cd "$HERE/VTK" && bash build.sh all "${CLEAN_FLAG[@]+"${CLEAN_FLAG[@]}"}")
}

build_mesagl() {
    if [[ ! -f "$HERE/MesaGL/build.sh" ]]; then
        echo "[build.sh] ERROR: MesaGL/build.sh not found"
        return 1
    fi
    echo "[build.sh] === MesaGL ($SYSTEM) ==="
    (cd "$HERE/MesaGL" && bash build.sh "${CLEAN_FLAG[@]+"${CLEAN_FLAG[@]}"}")
}

RC=0
case "$APP" in
    qt6)      build_qt6      || RC=1 ;;
    paraview) build_paraview || RC=1 ;;
    visit)    build_visit    || RC=1 ;;
    vtk)      build_vtk      || RC=1 ;;
    mesagl)   build_mesagl   || RC=1 ;;
    all)
        build_qt6;      [[ $? -ne 0 ]] && RC=1
        build_paraview; [[ $? -ne 0 ]] && RC=1
        build_visit;    [[ $? -ne 0 ]] && RC=1
        build_vtk;      [[ $? -ne 0 ]] && RC=1
        # MesaGL is Frontera-only (see MesaGL/build.sh's own header) --
        # only run it here on Frontera, so `build.sh all` on any other
        # system doesn't fail on a package that deliberately doesn't apply
        # there.
        if [[ "$SYSTEM" == "frontera" ]]; then
            build_mesagl; [[ $? -ne 0 ]] && RC=1
        fi
        ;;
    *)
        echo "Usage: $0 [qt6|paraview|visit|vtk|mesagl|all]"
        exit 1
        ;;
esac

echo ""
echo "[build.sh] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
