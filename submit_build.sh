#!/bin/bash
# submit_build.sh — wrapper around `sbatch build.slurm` that fills in
# system-tagged output/error log filenames automatically.
#
# build.slurm's own #SBATCH -o/-e directives are parsed by sbatch before
# any job runs, so they can't reference $SYSTEM or anything else computed
# at runtime. This wrapper runs locally, right now, on whichever login node
# it's invoked from -- so it can detect the system and pass -o/-e directly
# on the sbatch command line, which overrides build.slurm's own #SBATCH
# -o/-e.
#
# Usage: bash submit_build.sh -p <queue> [-A <account>] [sbatch flags...]
#        (always submits `build.sh all`; call sbatch directly on
#        build.slurm if you need a single app instead)

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

HN=$(hostname -f 2>/dev/null || hostname)
if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
else
    echo "submit_build.sh: ERROR: cannot detect system from hostname ($HN)" >&2
    echo "  pass -o/-e yourself directly instead:" >&2
    echo "    sbatch -o build-<system>-%j.out -e build-<system>-%j.err -p <queue> $HERE/build.slurm" >&2
    exit 1
fi

echo "submit_build.sh: detected SYSTEM=$SYSTEM, submitting..."
exec sbatch -o "build-${SYSTEM}-%j.out" -e "build-${SYSTEM}-%j.err" "$@" "$HERE/build.slurm"
