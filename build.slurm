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

set -uo pipefail

# NOTE: don't use $BASH_SOURCE/dirname "$0" here -- sbatch copies the
# submitted script's content into a per-job spool file and runs that copy,
# not the original file, so self-location tricks resolve to a bogus
# temporary path instead of the repo. $SLURM_SUBMIT_DIR is what SLURM sets
# for exactly this purpose: the directory `sbatch` was actually invoked
# from. Confirmed this was the bug -- vista run failed with "build.sh: No
# such file or directory" because cd landed in the spool location instead.
cd "$SLURM_SUBMIT_DIR" || { echo "[build.slurm] ERROR: cd to SLURM_SUBMIT_DIR ($SLURM_SUBMIT_DIR) failed"; exit 1; }

echo "[build.slurm] host: $(hostname -f 2>/dev/null || hostname)"
echo "[build.slurm] SYSTEM: ${SYSTEM:-<auto-detect>}"
echo "[build.slurm] app: ${1:-all}"

bash build.sh "${1:-all}"
