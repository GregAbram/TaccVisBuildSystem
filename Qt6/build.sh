#!/bin/bash
# build.sh — top-level build dispatcher for TaccQt6BuildSystem
# Detects current TACC system from hostname, runs setup_deps.sh to ensure
# sources are present, then builds qt6.
#
# Usage:
#   bash build.sh [-c]
#   SYSTEM=ls6 bash build.sh     # override system detection
#
# State tracking: build/$SYSTEM/qt6.state holds not-started|in-progress|done,
# describing the build *products*, not whether a process is currently
# running — a killed/crashed build just leaves it at whatever it truthfully
# was (in-progress), never lies. Default behavior obeys it: "done" means
# skip entirely (not even setup_deps.sh runs). Pass -c to force a clean
# restart: wipes build/$SYSTEM/ and sources/$SYSTEM/ (not sources/ shared
# across systems, like the qt-everywhere-src tarball extraction — that's
# shared, not per-system) and rebuilds from scratch.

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

STATE_FILE="$HERE/build/$SYSTEM/qt6.state"
get_state() { [[ -f "$STATE_FILE" ]] && cat "$STATE_FILE" || echo "not-started"; }
set_state() { mkdir -p "$(dirname "$STATE_FILE")"; echo "$1" > "$STATE_FILE"; }

if [[ "$CLEAN" -eq 1 ]]; then
    echo "[build.sh] -c: wiping build/$SYSTEM and sources/$SYSTEM (clean restart)"
    rm -rf "$HERE/build/$SYSTEM"
    rm -rf "$HERE/sources/$SYSTEM"
elif [[ "$(get_state)" == "done" ]]; then
    echo "[build.sh] qt6: already done (build/$SYSTEM/qt6.state) — skipping"
    exit 0
fi

set_state "in-progress"

# ── Ensure sources and deps are present ─────────────────────────────────────
echo ""
echo "[build.sh] ── setup_deps ──────────────────────────────────────────────"
bash "$HERE/$SYSTEM/setup_deps.sh"
rc=${PIPESTATUS[0]}
if [[ $rc -ne 0 ]]; then
    echo "[build.sh] FAILED: setup_deps.sh exited $rc — aborting"
    exit $rc
fi

LOGDIR="$HERE/build/$SYSTEM/logs"
mkdir -p "$LOGDIR"

echo ""
echo "[build.sh] ── qt6.bld ─────────────────────────────────────────────────"
bash "$HERE/$SYSTEM/qt6.bld" 2>&1 | tee "$LOGDIR/qt6.log"
rc=${PIPESTATUS[0]}
if [[ $rc -ne 0 ]]; then
    echo "[build.sh] FAILED (exit $rc): qt6.bld  →  $LOGDIR/qt6.log"
    exit $rc
fi

set_state "done"

echo ""
echo "[build.sh] Done: $SYSTEM/qt6"
