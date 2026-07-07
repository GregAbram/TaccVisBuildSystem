#!/bin/bash
# build.sh — top-level build dispatcher for TaccQt6BuildSystem
# Detects current TACC system from hostname, runs setup_deps.sh to ensure
# sources are present, then builds qt6.
#
# Usage:
#   bash build.sh
#   SYSTEM=ls6 bash build.sh     # override system detection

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

echo ""
echo "[build.sh] Done: $SYSTEM/qt6"
