#!/bin/bash
# build.sh — top-level build dispatcher for TaccVisBuildSystem's MesaGL
# package. Detects current TACC system from hostname, runs setup_deps.sh to
# ensure sources are present, then builds mesagl.
#
# Frontera-only (see frontera/mesagl.bld's header for why) -- running this
# on any other system is a no-op error, not silently skipped, so a stray
# invocation from a shared build.slurm-style script fails loudly instead of
# quietly doing nothing.
#
# Usage:
#   bash build.sh [-c]
#   SYSTEM=frontera bash build.sh     # override system detection
#
# State tracking: build/$SYSTEM/mesagl.state holds not-started|in-progress|
# done, same convention as every other package in this repo (build.sh's own
# products, not process liveness). Pass -c to force a clean restart: wipes
# build/$SYSTEM/ and sources/ and rebuilds from scratch.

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
    if echo "$HN" | grep -qi frontera; then SYSTEM=frontera
    else
        echo "ERROR: cannot detect TACC system from hostname ($HN)"
        echo "       Export SYSTEM=frontera and re-run."
        exit 1
    fi
fi

if [[ "$SYSTEM" != "frontera" ]]; then
    echo "[build.sh] MesaGL is Frontera-only (no other system needs a private"
    echo "           GLX+swr Mesa build) -- nothing to do on $SYSTEM."
    exit 1
fi

echo "[build.sh] System : $SYSTEM"

STATE_FILE="$HERE/build/$SYSTEM/mesagl.state"
get_state() { [[ -f "$STATE_FILE" ]] && cat "$STATE_FILE" || echo "not-started"; }
set_state() { mkdir -p "$(dirname "$STATE_FILE")"; echo "$1" > "$STATE_FILE"; }

if [[ "$CLEAN" -eq 1 ]]; then
    echo "[build.sh] -c: wiping build/$SYSTEM and sources (clean restart)"
    rm -rf "$HERE/build/$SYSTEM"
    rm -rf "$HERE/sources"
elif [[ "$(get_state)" == "done" ]]; then
    echo "[build.sh] mesagl: already done (build/$SYSTEM/mesagl.state) — skipping"
    exit 0
fi

set_state "in-progress"

# ── Ensure sources are present ───────────────────────────────────────────────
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
echo "[build.sh] ── mesagl.bld ──────────────────────────────────────────────"
bash "$HERE/$SYSTEM/mesagl.bld" 2>&1 | tee "$LOGDIR/mesagl.log"
rc=${PIPESTATUS[0]}
if [[ $rc -ne 0 ]]; then
    echo "[build.sh] FAILED (exit $rc): mesagl.bld  →  $LOGDIR/mesagl.log"
    exit $rc
fi

set_state "done"

echo ""
echo "[build.sh] Done: $SYSTEM/mesagl"
