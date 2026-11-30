#!/bin/bash
#SBATCH -J tvbs-build
#SBATCH -o build-%j.out
#SBATCH -e build-%j.err
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -t 24:00:00
# Queue and account (if your allocation needs one) are passed at submit
# time so this one script is identical across all four systems. Don't
# invoke this directly with sbatch -- use submit_build.sh instead, which
# fills in system-tagged -o/-e filenames (build.slurm's own #SBATCH -o/-e
# above are just a fallback for if it ever is run directly; #SBATCH
# directives are parsed before any job runs, so they can't reference
# $SYSTEM or anything else computed at runtime -- only a wrapper invoked
# beforehand, like submit_build.sh, can).
#
# build.sh's own state tracking (build/$SYSTEM/<variant>.state) makes this
# safely re-submittable if a build doesn't finish inside the 24h limit --
# already-"done" variants are skipped on the next run, no -c needed. A
# variant that was mid-build when the walltime hit gets redone from
# `make`'s own incremental object-file state, not from scratch.
#
# Part 1 of the RPM workflow, run as yourself (part 2 is make-rpms.sh, as
# root). Three steps, all on the compute node:
#   1. build.sh <app>            (skipped with --stage-only)
#   2. stage-rpm.sh <app>        (skipped with --no-stage, or if 1 failed):
#      re-tars each install tree into <Project>/rpm-tarballs/ and copies the
#      current specs + vis-apps.inc next to it, for copyout.sh to pick up
#   3. rpm-installed-<system>.txt: this compute node's installed tacc-* RPMs
#      (always). make-rpms.sh reads it to pick each RPM's release number --
#      compute nodes, not the staff node, are what users actually see.
#
# Arguments (after submit_build.sh's --): [app] [--stage-only|--no-stage]

set -uo pipefail

# NOTE: don't use $BASH_SOURCE/dirname "$0" here -- sbatch copies the
# submitted script's content into a per-job spool file and runs that copy,
# not the original file, so self-location tricks resolve to a bogus
# temporary path instead of the repo. $SLURM_SUBMIT_DIR is what SLURM sets
# for exactly this purpose: the directory `sbatch` was actually invoked
# from. Confirmed this was the bug -- vista run failed with "build.sh: No
# such file or directory" because cd landed in the spool location instead.
cd "$SLURM_SUBMIT_DIR" || { echo "[build.slurm] ERROR: cd to SLURM_SUBMIT_DIR ($SLURM_SUBMIT_DIR) failed"; exit 1; }

APP=all
DO_BUILD=1
DO_STAGE=1
for a in "$@"; do
    case "$a" in
        --stage-only) DO_BUILD=0 ;;
        --no-stage)   DO_STAGE=0 ;;
        -*)           echo "[build.slurm] ERROR: unknown option $a"; exit 1 ;;
        *)            APP="$a" ;;
    esac
done
if [[ "$DO_BUILD" -eq 0 && "$DO_STAGE" -eq 0 ]]; then
    echo "[build.slurm] ERROR: --stage-only and --no-stage together leave nothing to do"
    exit 1
fi

# Same detection as build.sh; needed here for the installed-RPM file name.
# Compute node FQDNs carry the system name too (c307-005.ls6.tacc.utexas.edu).
if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
    else
        echo "[build.slurm] ERROR: cannot detect TACC system from hostname ($HN); export SYSTEM"
        exit 1
    fi
fi
export SYSTEM

echo "[build.slurm] host: $(hostname -f 2>/dev/null || hostname)"
echo "[build.slurm] SYSTEM: $SYSTEM"
echo "[build.slurm] app: $APP  build: $DO_BUILD  stage: $DO_STAGE"

RC=0
if [[ "$DO_BUILD" -eq 1 ]]; then
    bash build.sh "$APP" || RC=1
fi

if [[ "$DO_STAGE" -eq 1 ]]; then
    if [[ "$RC" -ne 0 ]]; then
        echo "[build.slurm] build failed -- not staging"
    else
        bash stage-rpm.sh "$APP" || RC=1
    fi
fi

# NAME VERSION RELEASE per line, tab-separated; header lines start with #.
INSTALLED="rpm-installed-${SYSTEM}.txt"
{
    echo "# host: $(hostname -f 2>/dev/null || hostname)"
    echo "# date: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "# epoch: $(date +%s)"
    rpm -qa --qf '%{NAME}\t%{VERSION}\t%{RELEASE}\n' | grep '^tacc-' | sort
} > "$INSTALLED.tmp" && mv "$INSTALLED.tmp" "$INSTALLED"
echo "[build.slurm] wrote $SLURM_SUBMIT_DIR/$INSTALLED ($(grep -vc '^#' "$INSTALLED") tacc-* RPMs)"

echo "[build.slurm] done (exit $RC)"
exit $RC
