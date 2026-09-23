#!/bin/bash
# copyout.sh — copy every staged tarball + spec (produced by stage-rpm.sh's
# <Project>/rpm-tarballs/) into the real system RPM build tree's
# SOURCES/SPECS, fix ownership to build:build, and drop build-vis-rpms.sh
# alongside them in SPECS.
#
# Must be run from an ID with write access to the system RPM build dir
# (RPMDIR below) and permission to chown to build:build -- typically not
# the same ID that ran build.sh/stage-rpm.sh.
#
# Usage:
#   bash copyout.sh [topdir]
#   bash copyout.sh /some/other/topdir      # positional overrides RPMDIR/default
#   SYSTEM=ls6 bash copyout.sh              # override system detection
#   RPMDIR=/some/other/topdir bash copyout.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── System detection (same as build.sh/package.sh/stage-rpm.sh) ────────────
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
echo "[copyout] System : $SYSTEM"

RPMDIR="${1:-${RPMDIR:-/admin/build/admin/rpms/$SYSTEM}}"
SOURCES="$RPMDIR/SOURCES"
SPECS="$RPMDIR/SPECS"

for d in "$SOURCES" "$SPECS"; do
    [[ -d "$d" ]] || { echo "ERROR: $d does not exist"; exit 1; }
done

cd "$HERE"

for i in $(find . -maxdepth 4 -iname '*tarball*' -type d); do
    for j in "$i"/*.gz; do
        [[ -e "$j" ]] || continue
        cp -v "$j" "$SOURCES/"
        chown build:build "$SOURCES/$(basename "$j")"
    done
    for j in "$i"/*.spec; do
        [[ -e "$j" ]] || continue
        cp -v "$j" "$SPECS/"
        chown build:build "$SPECS/$(basename "$j")"
    done
    # vis-apps.inc (staged alongside qt6/paraview's spec by stage-rpm.sh) --
    # qt6-tar.spec/paraview6-tar.spec/paraview6-osmesa-tar.spec %include it,
    # so rpmbuild needs it sitting in SPECS/ too, same as the specs
    # themselves.
    for j in "$i"/*.inc; do
        [[ -e "$j" ]] || continue
        cp -v "$j" "$SPECS/"
        chown build:build "$SPECS/$(basename "$j")"
    done
done

cp -v build-vis-rpms.sh "$SPECS/"
chown build:build "$SPECS/build-vis-rpms.sh"
