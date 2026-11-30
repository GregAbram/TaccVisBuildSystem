#!/bin/bash
# copyout.sh — copy every staged tarball + spec (produced by stage-rpm.sh's
# <Project>/rpm-tarballs/) into the real system RPM build tree's
# SOURCES/SPECS, and drop build-vis-rpms.sh alongside them in SPECS.
#
# Must be run as the ID that owns the system RPM build dir (RPMDIR below;
# root:root on vista) -- typically not the same ID that ran
# build.sh/stage-rpm.sh. Copied files get that ID's ownership, matching
# what's already there; no chown (there is no "build" user on vista, and
# under set -e a failed chown would abort the copy after the first file).
#
# Usage:
#   bash copyout.sh [topdir]
#   bash copyout.sh /some/other/topdir      # positional overrides RPMDIR/default
#   SYSTEM=ls6 bash copyout.sh              # override system detection
#   RPMDIR=/some/other/topdir bash copyout.sh
#   bash copyout.sh --specs-only            # specs/vis-apps.inc/script, no tarballs
set -euo pipefail

SPECS_ONLY=0
POS=()
for a in "$@"; do
    case "$a" in
        --specs-only) SPECS_ONLY=1 ;;
        *)            POS+=("$a") ;;
    esac
done
set -- "${POS[@]+"${POS[@]}"}"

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
        [[ -e "$j" && "$SPECS_ONLY" -eq 0 ]] || continue
        cp -v "$j" "$SOURCES/"
    done
    for j in "$i"/*.spec; do
        [[ -e "$j" ]] || continue
        cp -v "$j" "$SPECS/"
    done
done

# vis-apps.inc: paraview6-tar.spec/paraview6-osmesa-tar.spec %include it, so
# rpmbuild needs it in SPECS/ too. Copied from the repo root, not from any
# staged rpm-tarballs/ dir (2026-11-09): stampede3 still had a Sept 23 copy
# in Qt6/rpm-tarballs/ (from before qt6 stopped using it), and since find
# visits Qt6/ after Paraview/ it overwrote the current one -- the Oct 27
# intel24 ParaView RPMs got the old gcc/13.2.0 compiler guard and swapped
# intel/24.0 out on load.
cp -v vis-apps.inc "$SPECS/"
cp -v build-vis-rpms.sh "$SPECS/"
