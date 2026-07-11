#!/bin/bash
# setup_deps.sh — Populate sources/ls6/ for the Lonestar6 VTK build
# Run ONCE from a login node (internet access required) before any VTK build step.
#
# Per ../NOTES.md's "Planned dependency strategy" (confirmed via ../survey-deps.sh
# on 2026-07-06): every other VTK ThirdParty candidate on ls6 is already covered by
# a TACC module (hdf5, phdf5, netcdf, pnetcdf, eigen, proj) or a system RPM -devel
# package (zlib, libpng, libjpeg-turbo, libtiff, expat, sqlite, freetype, xz,
# libxml2). The ONE gap on ls6 (Rocky 8 x86_64): `lz4`/`lz4-devel` don't exist in
# Rocky 8's own repos at all (BaseOS/AppStream/PowerTools/CRB all checked). This
# script extracts them the same way TPBS/TVBS already extract XCB libs — rpm2cpio
# into sources/ls6/deps/, never installed into the system.
#
# lz4-libs also needed (added 2026-07-11, real build failure): "make: *** No
# rule to make target '.../liblz4.so', needed by libvtkIOCore-9.5.so" — same
# dangling-symlink shape NOTES.md documents for vista/stampede3 (Rocky 9
# splits lz4 into lz4/lz4-devel/lz4-libs, and lz4-devel's liblz4.so symlink
# points at a payload only lz4-libs provides), except this ls6 point release
# (el8_10) turns out to split it the same way despite being Rocky 8 —
# confirmed directly against the real Rocky 8 BaseOS repo listing (not
# guessed): lz4-libs-1.8.3-5.el8_10.x86_64.rpm exists there, same version as
# the lz4/lz4-devel already fetched, and genuinely provides
# usr/lib64/liblz4.so.1.8.3 (the base `lz4` package only has CLI tools, no
# .so at all; lz4-devel only has the dangling symlink).
#
# Usage: bash setup_deps.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccVisBuildSystem/VTK/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/ls6"
DEPSDIR="$SRC_SYS/deps"

echo "[setup_deps] Fetching lz4/lz4-libs/lz4-devel for ls6 (Rocky 8 x86_64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR" || { echo "ERROR: could not cd to $DEPSDIR"; exit 1; }

ARCH=x86_64
# Confirmed via directory-listing probe (2026-07-06): both lz4 and lz4-devel
# live in Rocky 8's BaseOS, unlike Rocky 9 where lz4-devel moved to AppStream.
BASEOS="https://dl.rockylinux.org/pub/rocky/8/BaseOS/${ARCH}/os/Packages"

fetch_pkg() {
    local repo="$1" letterdir="$2" pkgname="$3"
    local listing_url="${repo}/${letterdir}/"
    local fname
    fname=$(curl -fsL "$listing_url" \
        | grep -oE "${pkgname}-[0-9][^\"]*\.${ARCH}\.rpm" \
        | sort -V | tail -n1 || true)
    [[ -z "$fname" ]] && { echo "  !! not found: $pkgname"; return 0; }
    [[ -f "$fname" ]]  && { echo "  have $fname"; return 0; }
    echo "  fetching $fname"
    curl -fsSLO "${listing_url}${fname}"
}

if [[ ! -f usr/lib64/liblz4.so.1.8.3 ]]; then
    fetch_pkg "$BASEOS" l lz4
    fetch_pkg "$BASEOS" l lz4-libs
    fetch_pkg "$BASEOS" l lz4-devel

    echo "[setup_deps] Extracting RPMs..."
    for rpm in *.rpm; do
        [[ -e "$rpm" ]] || continue
        rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
    done

    # Patch absolute /usr paths in any shipped .pc file to point at DEPSDIR
    # (same rewrite ls6/vista's Paraview setup_deps.sh already do for XCB).
    PCDIR="$DEPSDIR/usr/lib64/pkgconfig"
    if compgen -G "${PCDIR}/*.pc" >/dev/null; then
        for pc in "${PCDIR}"/*.pc; do
            if grep -qE '^(prefix|exec_prefix)=/usr$|^(libdir|includedir)=/usr/' "$pc"; then
                sed -i \
                    -e "s|^prefix=/usr\$|prefix=${DEPSDIR}/usr|" \
                    -e "s|^exec_prefix=/usr\$|exec_prefix=${DEPSDIR}/usr|" \
                    -e "s|^libdir=/usr/lib64\$|libdir=${DEPSDIR}/usr/lib64|" \
                    -e "s|^includedir=/usr/include\$|includedir=${DEPSDIR}/usr/include|" \
                    "$pc"
            fi
        done
    fi
    echo "[setup_deps] lz4 deps extracted."
else
    echo "[setup_deps] lz4 deps already present — skipping"
fi

# netCDF's own CMake package lists HDF5's un-namespaced target names
# (hdf5-shared/hdf5_hl-shared — HDF5's own CMake package convention) in its
# INTERFACE_LINK_LIBRARIES, but that exact target is never created in VTK's
# build (VTK finds HDF5 through a different path, giving real absolute .so
# paths directly). Result: a real link failure — "cannot find
# -lhdf5_hl-shared"/"-lhdf5-shared" — even though the real hdf5 libraries
# link fine by full path right next to it. Same issue and fix already
# confirmed on vista/stampede3 (see their own setup_deps.sh); ls6 uses yet
# another module path (gcc11_2 here, vs gcc14 on vista / gcc13 on
# stampede3 — confirmed via `module load hdf5/1.14.6; echo
# $TACC_HDF5_LIB` on ls6, 2026-07-10) but happens to have the exact same
# hdf5/1.14.6 SONAME versions. These symlinks (+ the matching
# -L$VTK_DEPSDIR/lib64 in ls6/vtk/vtk.bld and vtk-osmesa/vtko.bld) satisfy
# the bogus reference without touching netCDF's or VTK's CMake internals.
# Pinned to hdf5/1.14.6's actual installed filenames — update if that
# module version ever changes.
HDF5_LIB="/scratch/tacc/apps/gcc11_2/hdf5/1.14.6/lib"
if [[ ! -L "$DEPSDIR/usr/lib64/libhdf5-shared.so" ]]; then
    ln -sf "$HDF5_LIB/libhdf5.so.310.5.1" "$DEPSDIR/usr/lib64/libhdf5-shared.so"
    ln -sf "$HDF5_LIB/libhdf5_hl.so.310.0.6" "$DEPSDIR/usr/lib64/libhdf5_hl-shared.so"
    echo "[setup_deps] hdf5-shared compat symlinks created."
else
    echo "[setup_deps] hdf5-shared compat symlinks already present — skipping"
fi

cd "$TREE"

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
echo "[setup_deps] ls6 sources ready:"
echo "  deps : $DEPSDIR/usr/  (lz4/lz4-devel only — everything else is module- or system-provided, see NOTES.md)"
echo "  vtk  : $VTK_SRC/"
