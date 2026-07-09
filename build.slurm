#!/bin/bash
#SBATCH -J tvbs-build
#SBATCH -o build-%x-%j.out
#SBATCH -e build-%x-%j.err
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -t 24:00:00
# Queue, account (if your allocation needs one), and a system-tagged job
# name for the output/error filenames are all passed at submit time so this
# one script is identical across all four systems:
#   sbatch -p <queue> [-A <account>] -J <system> build.slurm [app]
# -J matters beyond cosmetics here: %x in -o/-e below expands to whatever
# job name was set, and #SBATCH directives are parsed by sbatch before the
# script runs, so they can't read $SYSTEM or any other shell variable --
# -J is the only way to get the system name into the log filenames.
# Without -J, logs default to build-tvbs-build-<jobid>.{out,err}.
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

# build.sh auto-detects SYSTEM from hostname, which is reliable on the login
# nodes this was tested from but hasn't been confirmed identical on every
# cluster's actual compute-node hostnames. Override here if a run picks the
# wrong system, or export SYSTEM=... before sbatch instead:
# export SYSTEM=stampede3

echo "[build.slurm] host: $(hostname -f 2>/dev/null || hostname)"
echo "[build.slurm] SYSTEM: ${SYSTEM:-<auto-detect>}"
echo "[build.slurm] app: ${1:-all}"

bash build.sh "${1:-all}"
