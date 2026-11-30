#!/bin/bash
# make-rpms.sh — part 2 of the RPM workflow, run as the ID that owns the
# system RPM build tree (root; see copyout.sh). Part 1 is build.slurm, run
# as yourself through submit_build.sh: it builds, stages each app's
# tarball + current spec into <Project>/rpm-tarballs/, and records the
# compute node's installed tacc-* RPMs in rpm-installed-<system>.txt.
#
# This script:
#   1. copyout.sh: staged tarballs/specs -> SOURCES/ and SPECS/, plus
#      vis-apps.inc and build-vis-rpms.sh (--dry-run: specs and scripts only)
#   2. build-vis-rpms.sh <app> with INSTALLED=rpm-installed-<system>.txt, so
#      each RPM's release is the installed one + 1 when it upgrades the same
#      name and version in place, and 0 otherwise -- no RELEASE_NUM juggling
#      or double runs when trees need different numbers
#   3. prints the install list (full names, and what each replaces)
#
# The remove list stays a human decision: which installed RPMs are retired
# (moved to another tree, dropped) isn't something this can infer.
#
# Usage (from the repo clone):
#   bash make-rpms.sh [vtk|paraview|visit|qt6|mesagl|all] [--dry-run]
#   STALE_OK=1 bash make-rpms.sh ...   # accept an installed list > 3 days old
#   RELEASE_NUM=N bash make-rpms.sh ...# force one release for everything
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP=all
DRY_RUN=0
for a in "$@"; do
    case "$a" in
        --dry-run) DRY_RUN=1 ;;
        -*)        echo "ERROR: unknown option $a"; exit 1 ;;
        *)         APP="$a" ;;
    esac
done

# ── System detection (same as build.sh/copyout.sh) ─────────────────────────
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
RPMDIR="${RPMDIR:-/admin/build/admin/rpms/$SYSTEM}"
export RPMDIR
echo "[make-rpms] System : $SYSTEM   RPM tree: $RPMDIR   app: $APP   dry run: $DRY_RUN"

# ── Installed list from build.slurm (a compute node's view) ────────────────
INSTALLED="$HERE/rpm-installed-${SYSTEM}.txt"
if [[ -z "${RELEASE_NUM:-}" ]]; then
    if [[ ! -f "$INSTALLED" ]]; then
        echo "ERROR: $INSTALLED not found -- run build.slurm (submit_build.sh) first,"
        echo "       or set RELEASE_NUM to pick the release yourself."
        exit 1
    fi
    grep '^# \(host\|date\):' "$INSTALLED" | sed 's/^# /[make-rpms] installed list /'
    EPOCH="$(sed -n 's/^# epoch: //p' "$INSTALLED")"
    AGE_DAYS=$(( ( $(date +%s) - ${EPOCH:-0} ) / 86400 ))
    if (( AGE_DAYS > 3 )) && [[ "${STALE_OK:-0}" != "1" ]]; then
        echo "ERROR: installed list is $AGE_DAYS days old; anything installed since"
        echo "       would get the wrong release. Rerun build.slurm with --stage-only,"
        echo "       or set STALE_OK=1 if nothing has been installed since."
        exit 1
    fi
    export INSTALLED
fi

# ── 1. Copy into the RPM tree ───────────────────────────────────────────────
COPY_ARGS=()
[[ "$DRY_RUN" -eq 1 ]] && COPY_ARGS=(--specs-only)
bash "$HERE/copyout.sh" "${COPY_ARGS[@]+"${COPY_ARGS[@]}"}" || { echo "ERROR: copyout.sh failed"; exit 1; }

# ── 2 + 3. Build (or dry-run) with per-RPM releases ─────────────────────────
cd "$RPMDIR/SPECS" || exit 1
DRY_RUN="$DRY_RUN" bash build-vis-rpms.sh "$APP"
