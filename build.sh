#!/bin/bash
# build.sh — top-level build dispatcher for TaccParaviewBuildSystem
# Detects current TACC system from hostname, runs setup_deps.sh to ensure
# all sources and deps are present, then runs build steps.
#
# Usage:
#   bash build.sh [paraview|paraview-osmesa|all]
#   SYSTEM=ls6 bash build.sh paraview     # override system detection
#
# Qt6 is no longer built here — it's provided by the promoted ../Qt6 project
# (see pv.bld/pvo.bld's QT6DIR).

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

# ── Ensure sources and deps are present ─────────────────────────────────────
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

run_step() {
    local script="$HERE/$SYSTEM/$1"
    local logfile="$LOGDIR/$(basename "$1" .bld).log"
    echo ""
    echo "[build.sh] ── $1 ──────────────────────────────────────────────"
    bash "$script" 2>&1 | tee "$logfile"
    local rc=${PIPESTATUS[0]}
    if [[ $rc -ne 0 ]]; then
        echo "[build.sh] FAILED (exit $rc): $script  →  $logfile"
        exit $rc
    fi
}

case "$STEP" in
    paraview)        run_step paraview/pv.bld ;;
    paraview-osmesa) run_step paraview-osmesa/pvo.bld ;;
    all)
        run_step paraview/pv.bld
        run_step paraview-osmesa/pvo.bld
        ;;
    *)
        echo "Usage: $0 [paraview|paraview-osmesa|all]"
        exit 1
        ;;
esac

echo ""
echo "[build.sh] Done: $SYSTEM/$STEP"
