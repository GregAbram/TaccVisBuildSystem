#!/bin/bash
# setup_deps.sh — Populate sources/stampede3/ for the Stampede3 VTK build
# Run ONCE from a login node (internet access required) before any VTK build step.
#
# Per ../NOTES.md's "Planned dependency strategy" (confirmed via ../survey-deps.sh
# on 2026-07-06): every other VTK ThirdParty candidate on stampede3 is either
# VTK-vendored (hdf5, netcdf, eigen -- switched from TACC modules 2026-09-25,
# see ../NOTES.md) or a system RPM -devel package (zlib, libpng, libjpeg-turbo,
# libtiff, expat, sqlite, freetype, xz, libxml2). The ONE gap on stampede3: `lz4`/`lz4-devel` aren't installed.
#
# NOTE — OS version discrepancy: Paraview/README.md and DEBUG-BOOTSTRAP.md both
# document Stampede3 as Rocky 8, and Paraview/stampede3/setup_deps.sh fetches its
# XCB RPMs from Rocky 8 repos accordingly. But the actual installed RPM versions
# this survey found on stampede3 are el9 (e.g. libxml2-2.9.13-14.el9_7, glibc-era
# sqlite-3.34.1-9.el9_7) — i.e. stampede3 is actually running Rocky 9 now. This
# script fetches lz4 from Rocky 9 repos to match the real system, which is why the
# repo layout below differs from ls6's (Rocky 8) even though both are x86_64.
# Worth reconciling with Paraview's own setup_deps.sh separately — not done here.
#
# Usage: bash setup_deps.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$HERE/.."  && pwd)"           # TaccVisBuildSystem/VTK/
SOURCES="$TREE/sources"
SRC_SYS="$SOURCES/stampede3"
DEPSDIR="$SRC_SYS/deps"

echo "[setup_deps] Fetching lz4/lz4-devel for stampede3 (Rocky 9 x86_64)..."
mkdir -p "$DEPSDIR"
cd "$DEPSDIR" || { echo "ERROR: could not cd to $DEPSDIR"; exit 1; }

ARCH=x86_64
# Confirmed via directory-listing probe (2026-07-06): on Rocky 9, lz4 (base) is
# in BaseOS but lz4-devel moved to AppStream — unlike Rocky 8 where both are in
# BaseOS (see ls6/setup_deps.sh).
BASEOS="https://dl.rockylinux.org/pub/rocky/9/BaseOS/${ARCH}/os/Packages"
APPSTREAM="https://dl.rockylinux.org/pub/rocky/9/AppStream/${ARCH}/os/Packages"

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

if [[ ! -f usr/lib64/liblz4.so ]]; then
    fetch_pkg "$BASEOS"    l lz4
    # lz4-libs provides the actual liblz4.so.1 payload; lz4-devel only ships
    # the liblz4.so dev symlink pointing at it. On Rocky 9 these are split
    # into three separate packages (lz4/lz4-libs/lz4-devel) — missing this
    # one left liblz4.so a dangling symlink on both stampede3 and vista.
    # Confirmed via a real vista VTK build (2026-07-07): "make: *** No rule
    # to make target '.../liblz4.so', needed by libvtkIOCore-9.5.so" —
    # traced to this exact gap by directly checking the Rocky 9 BaseOS repo
    # listing (lz4-libs-1.9.3-5.el9.<arch>.rpm confirmed present there).
    fetch_pkg "$BASEOS"    l lz4-libs
    fetch_pkg "$APPSTREAM" l lz4-devel

    echo "[setup_deps] Extracting RPMs..."
    for rpm in *.rpm; do
        [[ -e "$rpm" ]] || continue
        rpm2cpio "$rpm" | cpio -idmv 2>/dev/null
    done

    # Patch absolute /usr paths in any shipped .pc file to point at DEPSDIR.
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

# (Removed 2026-09-25: the libhdf5-shared.so/libhdf5_hl-shared.so compat
# symlinks that used to be created here. They only existed to satisfy
# external netCDF's bogus un-namespaced HDF5 link reference; hdf5/netcdf are
# now VTK-vendored -- see vtk/vtk.bld and ../NOTES.md.)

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
echo "[setup_deps] stampede3 sources ready:"
echo "  deps : $DEPSDIR/usr/  (lz4/lz4-devel only — everything else is VTK-vendored or system-provided, see NOTES.md)"
echo "  vtk  : $VTK_SRC/"
