#!/bin/bash
# build-vis-rpms.sh — run rpmbuild -bb for the TaccVisBuildSystem tarball+spec
# pairs sitting alongside this script.
#
# Drop this into the real RPM build tree's SPECS/ directory, alongside the
# *.spec files (copied over from each system's own <Project>/rpm-tarballs/,
# staged by this repo's stage-rpm.sh). Tarballs are expected in the sibling
# SOURCES/ directory (standard rpmbuild _topdir/{SPECS,SOURCES,...} split),
# not next to the specs. _topdir, _rpmdir, _builddir, %{?dist} etc. all come
# from this host's own real RPM macros/includes -- not this repo's to own,
# see Paraview/RPM-PACKAGING-NOTES.md.
#
# Confirmed 2026-08-05: pinning _sourcedir/_specdir explicitly here (rather
# than a manual ad hoc rpmbuild invocation without them) is what actually
# fixes the "rpm2cpio installs to tmpmod/tmprpm instead of /opt/apps" bug --
# without them, %include name-defines-noreloc.inc can resolve against
# whatever's on the ambient include search path/CWD instead of this site's
# real SPECS dir copy.
#
# Usage:
#   bash build-vis-rpms.sh [vtk|paraview|visit|qt6|mesagl|all]
#   RELEASE_NUM=42 bash build-vis-rpms.sh          # override default Release: 0
#   SYSTEM=ls6 bash build-vis-rpms.sh              # override hostname detection
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # expected to be .../SPECS

SOURCEDIR="$HERE/../SOURCES"
[[ -d "$SOURCEDIR" ]] || {
    echo "ERROR: sibling SOURCES/ not found next to $HERE"
    echo "       expected the standard _topdir/{SPECS,SOURCES} layout."
    exit 1
}
SOURCEDIR="$(cd "$SOURCEDIR" && pwd)"

# ── System detection (same convention as the rest of TaccVisBuildSystem) ───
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
echo "[build-vis-rpms] System : $SYSTEM"

command -v rpmbuild >/dev/null 2>&1 || {
    echo "ERROR: rpmbuild not found in PATH on $SYSTEM."
    exit 1
}

# %install in every spec calls this -- fail fast rather than partway through
# a multi-hour rpmbuild. Site-provided (not this repo's), same check
# package.sh does for the local test build.
[[ -x "$HERE/checkModuleSyntax" ]] || {
    echo "ERROR: $HERE/checkModuleSyntax missing or not executable."
    echo "       Every spec's %install calls it -- it should already be here"
    echo "       as part of this site's real RPM SPECS dir."
    exit 1
}

APP="$(echo "${1:-all}" | tr '[:upper:]' '[:lower:]')"

DEFINE_RELEASE=()
[[ -n "${RELEASE_NUM:-}" ]] && DEFINE_RELEASE=(--define "release_num $RELEASE_NUM")

# ── compiler-defines.inc / mpi-defines.inc require an explicit is_* flag --
# same values this repo's own package.sh uses for local test builds (see
# its header comment for how each was confirmed against the real
# compiler-defines.inc/mpi-defines.inc per system).
#
# gcc/13.2.0 is the uniform toolchain for Qt6/ParaView/VTK across all
# four systems (stampede3 briefly moved to gcc/16.1.0 to match its latest
# intel's own backend, then reverted -- gcc/16.1.0 is too new to compile
# the bundled LLVM ospray needs, confirmed live; see Qt6/qt6-tar.spec's
# own comment for the full story).
COMPILER_DEFINE=(--define 'is_gcc132 1')

# TODO(2026-08-15): ls6/stampede3's VisIt now targets intel/24.1 and
# intel/26.0 respectively (was intel/19.1.1 and intel/24.0 -- see
# Visit/{ls6,stampede3}/visit.bld for why). is_intel19/is_intel240 below
# are STALE -- need whatever each system's own compiler-defines.inc calls
# its new intel version's flag (unconfirmed, by analogy with is_intel240
# likely something like is_intel241/is_intel26, but check directly).
case "$SYSTEM" in
    frontera)  VISIT_COMPILER_DEFINE=(--define 'is_gcc132 1') ;;
    ls6)       VISIT_COMPILER_DEFINE=(--define 'is_intel19 1') ;;   # STALE, see TODO above
    stampede3) VISIT_COMPILER_DEFINE=(--define 'is_intel240 1') ;;  # STALE, see TODO above
    vista)     VISIT_COMPILER_DEFINE=(--define 'is_gcc132 1') ;;
    *)         echo "ERROR: no VISIT_COMPILER_DEFINE mapping for SYSTEM=$SYSTEM"; exit 1 ;;
esac

# MPI tag -- osmesa/MPI variants (paraview-osmesa, vtk-osmesa) and VisIt
# (2026-08-11: visit-tar.spec now includes mpi-defines.inc too, since VisIt
# links the site's own MPI module for engine_par rather than bundling one --
# same reasoning as the osmesa variants, see visit-tar.spec's comment).
# Path naming only (comp_fam_ver), not the actual runtime module.
case "$SYSTEM" in
    frontera)  MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_9') ;;
    ls6)       MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_12') ;;
    stampede3) MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_9') ;;
    vista)     MPI_DEFINE=(--define 'is_openmpi 1' --define 'mpiV 5_05') ;;
    *)         echo "ERROR: no MPI_DEFINE mapping for SYSTEM=$SYSTEM"; exit 1 ;;
esac

RC=0

# build_one SPEC TARBALL EXTRA_DEFINES...
build_one() {
    local spec="$1" tarball="$2"
    shift 2
    local extra_defines=("$@")

    if [[ ! -f "$HERE/$spec" ]]; then
        echo "[build-vis-rpms]   SKIP: $spec not found in $HERE"
        RC=1
        return
    fi
    if [[ ! -f "$SOURCEDIR/$tarball" ]]; then
        echo "[build-vis-rpms]   ERROR: $tarball not found in $SOURCEDIR (Source0 of $spec)"
        RC=1
        return
    fi
    echo "[build-vis-rpms]   rpmbuild -bb $spec"
    rpmbuild -bb \
        --define "_sourcedir $SOURCEDIR" \
        --define "_specdir $HERE" \
        --define "tacc_system $SYSTEM" \
        "${extra_defines[@]+"${extra_defines[@]}"}" \
        "${DEFINE_RELEASE[@]+"${DEFINE_RELEASE[@]}"}" \
        "$HERE/$spec" || RC=1
}

build_vtk() {
    echo "[build-vis-rpms] === VTK ($SYSTEM) ==="
    build_one vtk-tar.spec        "vtk-install-${SYSTEM}.tar.gz"        "${COMPILER_DEFINE[@]}"
    build_one vtk-osmesa-tar.spec "vtk-osmesa-install-${SYSTEM}.tar.gz" "${COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}"
}
build_paraview() {
    echo "[build-vis-rpms] === ParaView ($SYSTEM) ==="
    build_one paraview6-tar.spec        "paraview-install-${SYSTEM}.tar.gz"        "${COMPILER_DEFINE[@]}"
    build_one paraview6-osmesa-tar.spec "paraview-osmesa-install-${SYSTEM}.tar.gz" "${COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}"
}
build_visit() {
    echo "[build-vis-rpms] === VisIt ($SYSTEM) ==="
    build_one visit-tar.spec "visit-install-${SYSTEM}.tar.gz" "${VISIT_COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}"
}
build_qt6() {
    echo "[build-vis-rpms] === Qt6 ($SYSTEM) ==="
    # NOTE: qt6-tar.spec's Source0 is "qt6-%{tacc_system}.tar.gz" -- no
    # "-install" infix, unlike vtk/paraview's tarball naming convention.
    # No MPI define needed -- Qt6 has no MPI-linked variant.
    # Deliberately no COMPILER_DEFINE here (2026-08-15, was passed
    # before) -- qt6-tar.spec no longer %includes compiler-defines.inc,
    # so comp_fam_ver never gets defined and name-defines-noreloc.inc
    # places this at the top-level, compiler-independent module tier
    # instead of nesting it under a specific compiler. Passing
    # COMPILER_DEFINE here would silently undo that (comp_fam_ver would
    # get defined via the *build*, even though the spec itself doesn't
    # request it via %include -- rpmbuild macros defined via --define
    # exist regardless of whether the spec %includes anything that reads
    # them). See qt6-tar.spec's own comment and package.sh's matching fix.
    build_one qt6-tar.spec "qt6-${SYSTEM}.tar.gz"
}
build_mesagl() {
    echo "[build-vis-rpms] === MesaGL ($SYSTEM) ==="
    # Same reasoning as build_qt6 above: mesagl-tar.spec deliberately
    # doesn't %include compiler-defines.inc either (needs to be reachable
    # regardless of which compiler the *consuming* binary was built with),
    # so no COMPILER_DEFINE here — passing it would silently define
    # comp_fam_ver anyway via --define, undoing that. No MPI-linked variant.
    build_one mesagl-tar.spec "mesagl-${SYSTEM}.tar.gz"
}

case "$APP" in
    vtk)      build_vtk ;;
    paraview) build_paraview ;;
    visit)    build_visit ;;
    qt6)      build_qt6 ;;
    mesagl)   build_mesagl ;;
    all)
        build_vtk
        build_paraview
        build_visit
        build_qt6
        # MesaGL is Frontera-only -- only build it there, same reasoning as
        # top-level build.sh's "all" path.
        [[ "$SYSTEM" == "frontera" ]] && build_mesagl
        ;;
    *)
        echo "Usage: $0 [vtk|paraview|visit|qt6|mesagl|all]"
        exit 1
        ;;
esac

echo ""
echo "[build-vis-rpms] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
