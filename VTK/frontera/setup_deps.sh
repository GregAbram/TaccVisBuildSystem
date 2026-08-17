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
DEPSDIR="$SOURCES/frontera/deps"

# netCDF's own CMake package lists HDF5's un-namespaced target names
# (hdf5-shared/hdf5_hl-shared — HDF5's own CMake package convention) in its
# INTERFACE_LINK_LIBRARIES, but that exact target is never created in VTK's
# build (VTK finds HDF5 through a different path, giving real absolute .so
# paths directly). Result: a real link failure — "cannot find
# -lhdf5_hl-shared"/"-lhdf5-shared" — even though the real hdf5 libraries
# link fine by full path right next to it. Same issue already fixed on
# vista/stampede3/ls6 (see their own setup_deps.sh); Frontera uses yet
# another module path (intel19 here, vs gcc14/gcc13/gcc11_2 elsewhere —
# confirmed via `module load hdf5/1.14.6; echo $TACC_HDF5_LIB` on Frontera
# directly, 2026-07-11) but happens to have the exact same hdf5/1.14.6
# SONAME versions. These symlinks (+ the matching -L$VTK_DEPSDIR/lib64 in
# frontera/vtk/vtk.bld and vtk-osmesa/vtko.bld) satisfy the bogus reference
# without touching netCDF's or VTK's CMake internals. Pinned to
# hdf5/1.14.6's actual installed filenames — update if that module version
# ever changes. Unlike the other three systems, Frontera had no deps/ dir
# at all before this (setup_deps.sh only cloned VTK source) — created one
# just for this.
HDF5_LIB="/home1/apps/intel19/hdf5/1.14.6/lib"
mkdir -p "$DEPSDIR/usr/lib64"
if [[ ! -L "$DEPSDIR/usr/lib64/libhdf5-shared.so" ]]; then
    ln -sf "$HDF5_LIB/libhdf5.so.310.5.1" "$DEPSDIR/usr/lib64/libhdf5-shared.so"
    ln -sf "$HDF5_LIB/libhdf5_hl.so.310.0.6" "$DEPSDIR/usr/lib64/libhdf5_hl-shared.so"
    echo "[setup_deps] hdf5-shared compat symlinks created."
else
    echo "[setup_deps] hdf5-shared compat symlinks already present — skipping"
fi

# Frontera's system sqlite3 (/usr/bin/sqlite3, 3.7.17 from 2013) predates
# WITHOUT ROWID (added in SQLite 3.8.2, 2014) -- breaks VTK's vendored
# libproj proj.db generation (real build failure, 2026-07-11: "Error: near
# line 18: near "WITHOUT": syntax error" on the very first CREATE TABLE
# statement, cascading into hundreds of "no such table" errors downstream).
# No newer sqlite3 available as a TACC module on Frontera (checked). Two
# earlier attempts to point CMake at a fixed-up binary failed -- see
# ../NOTES.md item 8 and ../frontera/vtk/vtk.bld's comment for the full
# story (wrong -NOTFOUND placeholder, then the wrong CMake variable name
# entirely: EXE_SQLITE3 instead of VTK_SQLITE_EXECUTABLE). This step itself
# (compiling the binary) was never the broken part -- it's just consumed
# correctly now via -DVTK_SQLITE_EXECUTABLE in the .bld files. Compile a
# fresh sqlite3 CLI from the official amalgamation source (a single
# self-contained .c file, no external deps beyond libpthread/libdl/libm)
# against Frontera's own toolchain, guaranteeing correct glibc/ABI
# compatibility automatically (a precompiled binary was tried first and
# rejected: sqlite.org's current releases need GLIBC_2.38, far too new for
# Frontera; older releases only shipped 32-bit Linux binaries, compatibility
# unverified).
SQLITE_BIN="$DEPSDIR/usr/bin/sqlite3"
if [[ ! -x "$SQLITE_BIN" ]]; then
    echo "[setup_deps] Building sqlite3 CLI from source (system's is too old for WITHOUT ROWID)..."
    mkdir -p "$DEPSDIR/usr/bin" "$DEPSDIR/build"
    cd "$DEPSDIR/build"
    if [[ ! -f sqlite-amalgamation.zip ]]; then
        # -4: Frontera has no working outbound IPv6 route, but www.sqlite.org
        # (Fastly-hosted) resolves an AAAA record that curl tries first --
        # hit live (2026-08-16): "Network is unreachable" against
        # 2600:3c02::.../64, immediate hard failure instead of falling back
        # to IPv4. Forcing IPv4 sidesteps it.
        curl -4 -fsSL "https://www.sqlite.org/2025/sqlite-amalgamation-3500100.zip" -o sqlite-amalgamation.zip
    fi
    rm -rf sqlite-amalgamation-3500100
    unzip -oq sqlite-amalgamation.zip
    cd sqlite-amalgamation-3500100
    cc -O2 -o "$SQLITE_BIN" shell.c sqlite3.c -lpthread -ldl -lm
    echo "[setup_deps] sqlite3 CLI built: $("$SQLITE_BIN" --version)"
    cd "$TREE"
else
    echo "[setup_deps] sqlite3 CLI already built — skipping"
fi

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
echo "  deps : $DEPSDIR/usr/  (hdf5-shared compat symlinks + a freshly-built sqlite3 CLI — everything else module- or system-provided, see NOTES.md)"
echo "  vtk  : $VTK_SRC/"
