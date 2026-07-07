#!/bin/bash
# survey-deps.sh — check what VTK's ThirdParty-relevant dependencies are already
# available on the current TACC system, UNDER THE SAME COMPILER/MPI STACK
# Paraview/Visit actually build with (sourced from Paraview/{system}/{system}.env).
#
# Usage: bash survey-deps.sh
#        SYSTEM=ls6 bash survey-deps.sh   # override hostname-based detection
#
# Read-only — makes no changes. Run from a login node.
#
# Why this sources the env file: `module spider <name>` lists every version ever
# built for ANY compiler/MPI combination on the system, including ones that are
# not loadable alongside the gcc+impi/openmpi stack actually used to build
# ParaView/VisIt/Qt6 here. That overstates what's really usable. `module avail`,
# run AFTER loading the same compiler/MPI the rest of this repo builds with, only
# shows what's actually loadable in that hierarchy — which is what matters for
# picking VTK's system-vs-vendored dependencies. Confirmed on Frontera: `module
# spider hdf5` lists 9 versions; only 5 are loadable under gcc/13.2.0 (the rest
# need a different compiler). `python3` doesn't resolve to a working interpreter
# under Frontera's stack at all (PATH falls through to a broken intel19 leftover)
# even though a module named python3 exists for other toolchains.
#
# Findings from an earlier (pre-env-aware) Frontera pass are in NOTES.md's
# "Planned dependency strategy" section and need re-checking against this
# corrected version — this script exists to do that, and to repeat it on
# ls6, stampede3, and vista.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── System detection (same convention as the rest of this repo) ────────────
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

ENVFILE="$HERE/../Paraview/$SYSTEM/$SYSTEM.env"
[[ -f "$ENVFILE" ]] || {
    echo "ERROR: env file not found: $ENVFILE"
    exit 1
}

echo "=================================================================="
echo " VTK dependency survey — system: $SYSTEM"
echo " Sourcing: $ENVFILE  (same compiler/MPI stack Paraview/Visit build with)"
echo "=================================================================="

source "$ENVFILE"

echo
echo "── Loaded modules (this defines which hierarchy 'module avail' below sees) ──"
module list 2>&1
echo "CC=${CC:-<unset>}  CXX=${CXX:-<unset>}"

# ── Lmod modules — hierarchy-aware (module avail, not module spider) ───────────
MODULES="hdf5 phdf5 netcdf pnetcdf parallelnetcdf eigen proj gdal boost python3 python"

echo
echo "── Lmod modules loadable under the CURRENT hierarchy ───────────────────────"
for m in $MODULES; do
    out="$(module avail "$m" 2>&1)"
    if echo "$out" | grep -qi "no module(s) or extension(s) found"; then
        printf '  %-16s NOT LOADABLE under this compiler/MPI stack\n' "$m"
    else
        # Exact-field match on name/version tokens — a plain substring grep for
        # "netcdf" also matches inside "pnetcdf/1.13.0" (and "hdf5" inside
        # "phdf5/..."), which silently mislabels the other package's versions.
        versions="$(echo "$out" | grep -oE '[A-Za-z0-9_-]+/[A-Za-z0-9._-]+' \
            | awk -F/ -v want="$m" '$1 == want' | sort -u | tr '\n' ' ')"
        printf '  %-16s loadable: %s\n' "$m" "${versions:-<found, but version parse failed — see raw output below>}"
    fi
done

echo
echo "── Raw 'module avail' output (for anything the summary above couldn't parse) ──"
for m in $MODULES; do
    echo "--- $m ---"
    module avail "$m" 2>&1 | sed -n '1,8p'
    echo
done

# ── Python sanity check ──────────────────────────────────────────────────────
# python3 availability as an Lmod module doesn't guarantee a *working* python3
# is on PATH under this stack (Frontera's own gcc+impi hierarchy has no python
# module at all, and PATH falls through to a broken leftover interpreter) — so
# check the actual resolved binary directly, not just the module system.
echo
echo "── Python on PATH under this stack (for VTK_WRAP_PYTHON) ──────────────────"
PY="$(command -v python3 2>/dev/null || true)"
if [[ -z "$PY" ]]; then
    echo "  python3: NOT FOUND on PATH"
else
    echo "  python3: $PY"
    "$PY" --version 2>&1 | sed 's/^/    /'
    "$PY" -c "import numpy; print('numpy', numpy.__version__)" 2>&1 | sed 's/^/    /'
fi

# ── System RPMs (base + -devel) — compiler/MPI-independent, unchanged ──────────
declare -A RPM_CANDIDATES=(
    [zlib]="zlib"
    [libpng]="libpng"
    [libjpeg-turbo]="libjpeg-turbo libjpeg"
    [libtiff]="libtiff"
    [expat]="expat"
    [sqlite]="sqlite sqlite-libs"
    [freetype]="freetype freetype2"
    [lz4]="lz4"
    [xz-lzma]="xz"
    [libxml2]="libxml2"
    [jsoncpp]="jsoncpp"
    [eigen3]="eigen3"
    [proj]="proj"
    [gdal]="gdal"
)

echo
echo "── System RPMs (base + -devel; independent of compiler/MPI stack) ──────────"
for logical in "${!RPM_CANDIDATES[@]}"; do
    found=0
    for cand in ${RPM_CANDIDATES[$logical]}; do
        base="$(rpm -q "$cand" 2>/dev/null)"
        devel="$(rpm -q "${cand}-devel" 2>/dev/null)"
        if [[ "$base" != *"not installed"* && -n "$base" ]] || [[ "$devel" != *"not installed"* && -n "$devel" ]]; then
            printf '  %-16s base: %-45s devel: %s\n' "$logical" "${base:-<missing>}" "${devel:-<missing>}"
            found=1
            break
        fi
    done
    if [[ "$found" -eq 0 ]]; then
        printf '  %-16s NOT FOUND (tried: %s)\n' "$logical" "${RPM_CANDIDATES[$logical]}"
    fi
done

echo
echo "=================================================================="
echo " Done. Paste this output back for comparison against Frontera's"
echo " findings in NOTES.md."
echo "=================================================================="
