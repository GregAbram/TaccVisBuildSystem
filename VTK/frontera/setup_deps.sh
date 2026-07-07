#!/bin/bash
# setup_deps.sh — Populate sources/ for the Frontera VTK build
# Run ONCE from a login node (internet access required) before any VTK build step.
#
# Per ../NOTES.md's "Planned dependency strategy" (confirmed via ../survey-deps.sh
# on 2026-07-06): Frontera needs no rpm2cpio extraction at all — every VTK
# ThirdParty candidate is already covered by a TACC module (hdf5, phdf5, netcdf,
# pnetcdf, eigen, proj) or a system RPM -devel package (zlib, libpng, libjpeg-turbo,
# libtiff, expat, sqlite, freetype, lz4, xz, libxml2). This script only clones the
# shared VTK source.
#
# Usage: bash setup_deps.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccVisBuildSystem/VTK/
SOURCES="$TREE/sources"

# ── Shared VTK source (locked against concurrent setup_deps on other systems) ──
VTK_SRC="$SOURCES/VTK"
mkdir -p "$SOURCES"
(
    flock -x -w 7200 9 || { echo "[setup_deps] ERROR: timed out waiting for shared-sources lock"; exit 1; }
    echo "[setup_deps] acquired shared-sources lock"

    if [[ ! -d "$VTK_SRC/.git" ]]; then
        echo "[setup_deps] Cloning VTK v9.5.0..."
        git clone --recursive --depth 1 --branch v9.5.0 \
            https://gitlab.kitware.com/vtk/vtk.git "$VTK_SRC"
    else
        echo "[setup_deps] VTK already cloned"
    fi
) 9>"$SOURCES/.shared-sources.lock"

echo ""
echo "[setup_deps] frontera sources ready:"
echo "  deps : none needed (see NOTES.md)"
echo "  vtk  : $VTK_SRC/"
