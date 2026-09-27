#!/bin/bash
# build.sh — top-level build dispatcher for the standalone VTK build
# Detects current TACC system from hostname, runs setup_deps.sh to ensure the
# shared VTK source (and any system-specific rpm2cpio deps) is present, then
# runs the requested build step(s).
#
# Usage:
#   bash build.sh [vtk|vtk-osmesa|all] [-c]
#   SYSTEM=ls6 bash build.sh vtk     # override system detection
#
# vtk         — the single serial VTK package (X11/GLX + Qt6, with EGL and
#               OSMesa render windows selected at runtime; no MPI)
# vtk-osmesa  — LEGACY headless/MPI variant, only on systems not yet ported
#               to the 2026-09-25 redesign (no $SYSTEM/vtk-osmesa/ dir on
#               ls6 any more -- see NOTES.md)
# all         — vtk, plus vtk-osmesa where that legacy dir still exists
#
# State tracking: build/$SYSTEM/<variant>.state holds not-started|in-progress
# |done, describing the build *products*, not whether a process is currently
# running — a killed/crashed build just leaves it at whatever it truthfully
# was (in-progress), never lies. Default behavior obeys it per variant:
# "done" means that variant is skipped entirely. Pass -c to force a clean
# restart instead: wipes the whole build/$SYSTEM/ and sources/$SYSTEM/ (both
# variants, not just the one requested — sources/deps are shared between
# them) and rebuilds from scratch. Doesn't touch sources/ shared across
# systems (the VTK git clone itself).

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLEAN=0
ARGS=()
for a in "$@"; do
    if [[ "$a" == "-c" ]]; then
        CLEAN=1
    else
        ARGS+=("$a")
    fi
done
set -- "${ARGS[@]}"

# ── System detection ────────────────────────────────────────────────────────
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

echo "[build.sh] System : $SYSTEM"

if [[ "$CLEAN" -eq 1 ]]; then
    echo "[build.sh] -c: wiping build/$SYSTEM and sources/$SYSTEM (clean restart)"
    rm -rf "$HERE/build/$SYSTEM"
    rm -rf "$HERE/sources/$SYSTEM"
fi

# ── Ensure sources are present ──────────────────────────────────────────────
echo ""
echo "[build.sh] ── setup_deps ──────────────────────────────────────────────"
bash "$HERE/$SYSTEM/setup_deps.sh"
rc=${PIPESTATUS[0]}
if [[ $rc -ne 0 ]]; then
    echo "[build.sh] FAILED: setup_deps.sh exited $rc — aborting"
    exit $rc
fi

STEP="${1:-all}"
LOGDIR="$HERE/build/$SYSTEM/logs"
mkdir -p "$LOGDIR"

# run_step VARIANT SCRIPT
get_state() { local f="$HERE/build/$SYSTEM/$1.state"; [[ -f "$f" ]] && cat "$f" || echo "not-started"; }
set_state() { local f="$HERE/build/$SYSTEM/$1.state"; mkdir -p "$(dirname "$f")"; echo "$2" > "$f"; }

run_step() {
    local variant="$1" script="$HERE/$SYSTEM/$2"
    local logfile="$LOGDIR/$(basename "$2" .bld).log"

    if [[ "$(get_state "$variant")" == "done" ]]; then
        echo "[build.sh] $variant: already done (build/$SYSTEM/$variant.state) — skipping"
        return 0
    fi
    set_state "$variant" "in-progress"

    echo ""
    echo "[build.sh] ── $2 ──────────────────────────────────────────────"
    bash "$script" 2>&1 | tee "$logfile"
    local rc=${PIPESTATUS[0]}
    if [[ $rc -ne 0 ]]; then
        echo "[build.sh] FAILED (exit $rc): $script  →  $logfile"
        exit $rc
    fi
    set_state "$variant" "done"
}

case "$STEP" in
    vtk)        run_step vtk vtk/vtk.bld ;;
    vtk-osmesa)
        [[ -d "$HERE/$SYSTEM/vtk-osmesa" ]] || {
            echo "[build.sh] $SYSTEM has no vtk-osmesa variant (retired -- see NOTES.md)"; exit 1; }
        run_step vtk-osmesa vtk-osmesa/vtko.bld ;;
    all)
        run_step vtk vtk/vtk.bld
        [[ -d "$HERE/$SYSTEM/vtk-osmesa" ]] && run_step vtk-osmesa vtk-osmesa/vtko.bld
        ;;
    *)
        echo "Usage: $0 [vtk|vtk-osmesa|all]"
        exit 1
        ;;
esac

echo ""
echo "[build.sh] Done: $SYSTEM/$STEP"
