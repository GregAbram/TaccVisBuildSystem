#!/bin/bash
# build.sh — top-level build dispatcher for TaccVisitBuildSystem
#
# Usage:
#   bash build.sh [visit|all] [-c]
#   SYSTEM=ls6 bash build.sh visit
#
# Detects the current TACC system from hostname, runs setup_deps.sh (login node,
# internet access required) then runs visit.bld as the build step.
#
# State tracking: build/$SYSTEM/visit.state holds not-started|in-progress|
# done, describing the build *products*, not whether a process is currently
# running — a killed/crashed build just leaves it at whatever it truthfully
# was (in-progress), never lies. Default behavior obeys it: "done" means
# skip entirely (not even setup_deps.sh runs). Pass -c to force a clean
# restart instead: wipes build/$SYSTEM/ and sources/$SYSTEM/ (not sources/
# shared across systems, like the VisIt repo clone itself) and rebuilds from
# scratch.

set -euo pipefail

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

echo "[build.sh] System : $SYSTEM"

STATE_FILE="$HERE/build/$SYSTEM/visit.state"
get_state() { [[ -f "$STATE_FILE" ]] && cat "$STATE_FILE" || echo "not-started"; }
set_state() { mkdir -p "$(dirname "$STATE_FILE")"; echo "$1" > "$STATE_FILE"; }

if [[ "$CLEAN" -eq 1 ]]; then
    echo "[build.sh] -c: wiping build/$SYSTEM and sources/$SYSTEM (clean restart)"
    rm -rf "$HERE/build/$SYSTEM"
    rm -rf "$HERE/sources/$SYSTEM"
elif [[ "$(get_state)" == "done" ]]; then
    echo "[build.sh] visit: already done (build/$SYSTEM/visit.state) — skipping"
    exit 0
fi

set_state "in-progress"

# ── setup_deps (login node: internet access required) ────────────────────────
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
    echo "[build.sh] ── $1 ──────────────────────────────────────────────────"
    bash "$script" 2>&1 | tee "$logfile"
    local rc=${PIPESTATUS[0]}
    if [[ $rc -ne 0 ]]; then
        echo "[build.sh] FAILED (exit $rc): $script  →  $logfile"
        exit $rc
    fi
}

case "$STEP" in
    visit|all) run_step visit.bld ;;
    *)
        echo "Usage: $0 [visit|all]"
        exit 1
        ;;
esac

set_state "done"

echo ""
echo "[build.sh] Done: $SYSTEM/$STEP"
