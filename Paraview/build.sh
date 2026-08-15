#!/bin/bash
# build.sh — top-level build dispatcher for TaccParaviewBuildSystem
# Detects current TACC system from hostname, runs setup_deps.sh to ensure
# all sources and deps are present, then runs build steps.
#
# Usage:
#   bash build.sh [paraview|paraview-osmesa|all] [-c|-C]
#   SYSTEM=ls6 bash build.sh paraview     # override system detection
#
# Qt6 is no longer built here — it's provided by the promoted ../Qt6 project
# (see pv.bld/pvo.bld's QT6DIR).
#
# State tracking: build/$SYSTEM/<variant>.state holds not-started|in-progress
# |done, describing the build *products*, not whether a process is currently
# running — a killed/crashed build just leaves it at whatever it truthfully
# was (in-progress), never lies. Default behavior obeys it per variant:
# "done" means that variant is skipped entirely. Pass -c to force a clean
# restart instead: wipes the whole build/$SYSTEM/ and sources/$SYSTEM/ (both
# variants, not just the one requested — sources/deps are shared between
# them) and rebuilds from scratch. Doesn't touch sources/paraview-superbuild
# (shared across systems).
#
# -C (2026-08-15) is -c plus also wipes sources/paraview-superbuild. Added
# after repeatedly chasing an already-cloned superbuild checkout through
# various broken states one at a time (wrong pinned tag, then uncommitted
# patch-script changes blocking `git checkout`, then the same one level
# deeper in the "superbuild" submodule) with reactive `git reset --hard`
# fixes in setup_deps.sh's self-heal logic. Wiping and letting
# setup_deps.sh's normal (now v6.1.1-pinned) clone path run fresh
# sidesteps that whole class of problem at once instead of patching each
# new way the shared checkout can go wrong.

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
if [[ "$CLOBBER" -eq 1 ]]; then
    echo "[build.sh] -C: also wiping shared sources/paraview-superbuild"
    rm -rf "$HERE/sources/paraview-superbuild"
fi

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
    paraview)        run_step paraview paraview/pv.bld ;;
    paraview-osmesa) run_step paraview-osmesa paraview-osmesa/pvo.bld ;;
    all)
        run_step paraview paraview/pv.bld
        run_step paraview-osmesa paraview-osmesa/pvo.bld
        ;;
    *)
        echo "Usage: $0 [paraview|paraview-osmesa|all]"
        exit 1
        ;;
esac

echo ""
echo "[build.sh] Done: $SYSTEM/$STEP"
