#!/bin/bash
# relocate.sh — rewrite Qt6's own absolute-path leaks (pkg-config .pc
# files, qmake .prl files, one CMake bootstrap file) so pkg-config/qmake-
# based downstream builds still resolve correctly after the whole
# TaccVisBuildSystem checkout is moved to a new location.
#
# CMake-based consumers (ParaView/VTK's -DQt6_DIR=.../lib/cmake/Qt6) don't
# need this: Qt6's real CMake config machinery (Qt6*Config.cmake) already
# computes its own prefix relative to its own file location
# (CMAKE_CURRENT_LIST_DIR), confirmed by audit. Only pkg-config's
# `prefix=` line and a handful of qmake .prl files with a baked-in -L flag
# for the xkbcommon-x11 dependency (deps/usr/lib64) actually hardcode an
# absolute path.
#
# Usage: Qt6/relocate.sh <system> <new-repo-root> [--dry-run]
#
#   <system>         one of frontera | ls6 | stampede3 | vista
#   <new-repo-root>  the new absolute path of the TaccVisBuildSystem
#                     checkout root (i.e. wherever Qt6/, Paraview/, etc.
#                     live as siblings) -- NOT the Qt6 dir itself.
#   --dry-run        print what would change, write nothing.
#
# Run this against the files at their current path -- doesn't matter
# whether that's before or after the physical mv/rsync to <new-repo-root>,
# since the old prefix is read directly out of an existing .pc file rather
# than assumed from this script's own location.

set -euo pipefail

usage() {
    echo "Usage: $0 <system> <new-repo-root> [--dry-run]" >&2
    echo "       <system>: frontera | ls6 | stampede3 | vista" >&2
    exit 1
}

[[ $# -lt 2 ]] && usage
SYSTEM="$1"
NEW_ROOT="$2"
DRY_RUN=0
[[ "${3:-}" == "--dry-run" ]] && DRY_RUN=1

case "$SYSTEM" in
    frontera|ls6|stampede3|vista) ;;
    *) usage ;;
esac

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # Qt6/
QT6DIR="$HERE/build/$SYSTEM/qt6"

[[ -d "$QT6DIR" ]] || { echo "ERROR: $QT6DIR not found -- build Qt6 for $SYSTEM first" >&2; exit 1; }

# Derive the OLD repo root straight from what's actually baked into an
# existing .pc file, rather than assuming this script runs from the
# pre-move location -- works whether invoked before or after the physical
# mv/rsync, or copied elsewhere entirely.
SAMPLE_PC="$(find "$QT6DIR/lib/pkgconfig" -maxdepth 1 -name '*.pc' -print -quit 2>/dev/null)"
[[ -n "$SAMPLE_PC" ]] || { echo "ERROR: no .pc files found under $QT6DIR/lib/pkgconfig" >&2; exit 1; }
OLD_PREFIX="$(sed -n 's/^prefix=//p' "$SAMPLE_PC")"
[[ -n "$OLD_PREFIX" ]] || { echo "ERROR: could not read prefix= from $SAMPLE_PC" >&2; exit 1; }

SUFFIX="/Qt6/build/$SYSTEM/qt6"
case "$OLD_PREFIX" in
    *"$SUFFIX") OLD_ROOT="${OLD_PREFIX%$SUFFIX}" ;;
    *) echo "ERROR: unexpected prefix format in $SAMPLE_PC: $OLD_PREFIX" >&2; exit 1 ;;
esac

if [[ "$OLD_ROOT" == "$NEW_ROOT" ]]; then
    echo "[relocate.sh] old root == new root ($OLD_ROOT) -- nothing to do."
    exit 0
fi

echo "[relocate.sh] system:   $SYSTEM"
echo "[relocate.sh] old root: $OLD_ROOT"
echo "[relocate.sh] new root: $NEW_ROOT"
[[ "$DRY_RUN" -eq 1 ]] && echo "[relocate.sh] --dry-run: no files will be written"
echo

# Qt's own internal "build another Qt module from source against this
# prefix" bootstrap file -- not consulted by find_package(Qt6) consumers,
# fixed anyway for completeness.
BOOTSTRAP_CMAKE="$QT6DIR/lib/cmake/Qt6BuildInternals/QtBuildInternalsExtra.cmake"

CHANGED=0
while IFS= read -r -d '' f; do
    grep -qF "$OLD_ROOT" "$f" || continue
    CHANGED=$((CHANGED + 1))
    if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "would rewrite: $f"
    else
        sed -i "s|$OLD_ROOT|$NEW_ROOT|g" "$f"
    fi
done < <(find "$QT6DIR" \( -name '*.pc' -o -name '*.prl' \) -print0; [[ -f "$BOOTSTRAP_CMAKE" ]] && printf '%s\0' "$BOOTSTRAP_CMAKE")

echo
if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[relocate.sh] ${CHANGED} file(s) would be rewritten."
else
    echo "[relocate.sh] ${CHANGED} file(s) rewritten."
fi
