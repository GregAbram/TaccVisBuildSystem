#!/bin/bash
# package.sh — Part 2 of the RPM packaging workflow: local test rpmbuild.
#
# For each requested app: takes the tarball + spec already staged by
# stage-rpm.sh (Part 1, in <Project>/rpm-tarballs/), copies them plus the
# matching incs/*.inc into the RPM topdir's SOURCES/SPECS, then runs
# rpmbuild -bb. Purely a local sanity check before shipping the same
# tarball+spec (produced by stage-rpm.sh, not by this script) to whatever
# host builds the official RPMs. Does NOT install the resulting RPMs --
# that's a separate, more consequential step left to the operator (see
# incs/rpm-dir.inc / RPM-PACKAGING-NOTES.md for the difference between a
# private test rpmdb and a real system one).
#
# Usage:
#   bash stage-rpm.sh [app]               # Part 1 -- run this first
#   bash package.sh [qt6|paraview|vtk|visit|all]
#   SYSTEM=ls6 bash package.sh vtk        # override system detection
#
# Requires:
#   - <Project>/rpm-tarballs/{tarball,spec} already staged by stage-rpm.sh
#     for each app being packaged.
#   - incs/<system-dir>/*.inc -- this repo's local copy of each TACC system's
#     OWN shared RPM macro includes (they genuinely differ system to system:
#     different _topdir, different available compiler/MPI version flags --
#     confirmed 2026-07-20 by diffing all four systems' real files, not
#     assumed). rpm-dir.inc's _topdir tells this script where to stage into
#     and is the single source of truth for that path, not duplicated here.
#   - $TOPDIR/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} already created,
#     and an admin-provided checkModuleSyntax script already copied into
#     $TOPDIR/SPECS/ (every spec's own %install calls it; this script
#     doesn't provision it since it isn't part of this repo).
#
# Verified end-to-end on stampede3 only (the other three systems aren't
# reachable from here). The compiler tag (gcc/13.2.0) is confirmed uniform
# across all four TACC systems for Qt6/ParaView/VTK (see VTK/NOTES.md) and
# confirmed available as is_gcc132 in all four systems' own compiler-
# defines.inc, so that part of this script should be correct everywhere.
# The MPI/compiler tags below (MPI_DEFINE, VISIT_COMPILER_DEFINE) are each
# derived from that specific system's own real incs/<system-dir>/*.inc, not
# guessed from stampede3's.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── System detection (same as build.sh) ────────────────────────────────────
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
export SYSTEM
echo "[package.sh] System : $SYSTEM"

APP="$(echo "${1:-all}" | tr '[:upper:]' '[:lower:]')"

# incs/ subdirectory names don't all match $SYSTEM 1:1 (stampede3 -> s3).
case "$SYSTEM" in
    stampede3) INCS_DIR=s3 ;;
    *)         INCS_DIR="$SYSTEM" ;;
esac
INCS="$HERE/incs/$INCS_DIR"
if [[ ! -d "$INCS" ]]; then
    echo "[package.sh] ERROR: no incs/$INCS_DIR/ directory for system '$SYSTEM'"
    exit 1
fi

# ── Resolve _topdir from incs/<system-dir>/rpm-dir.inc -- don't duplicate ──
TOPDIR="$(cd "$INCS" && rpmbuild --eval '%include rpm-dir.inc
%{_topdir}' 2>/dev/null | tail -1)"
if [[ -z "$TOPDIR" || ! -d "$TOPDIR/SPECS" ]]; then
    echo "[package.sh] ERROR: couldn't resolve a usable _topdir from incs/rpm-dir.inc"
    echo "             (got: '$TOPDIR') -- expected \$TOPDIR/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} to already exist."
    exit 1
fi
echo "[package.sh] _topdir: $TOPDIR"

if [[ ! -x "$TOPDIR/SPECS/checkModuleSyntax" ]]; then
    echo "[package.sh] ERROR: $TOPDIR/SPECS/checkModuleSyntax missing or not executable."
    echo "             Every spec's %install calls it -- copy it in once from wherever"
    echo "             your site's real RPM SPECS dir keeps it."
    exit 1
fi

# Compiler tag: gcc/13.2.0 is this repo's uniform build toolchain for
# Qt6/ParaView/VTK across all four TACC systems -- same flag everywhere.
COMPILER_DEFINE=(--define 'is_gcc132 1')

# Compiler trees VTK and Qt6 are each RPM-built into -- keep in sync with
# build-vis-rpms.sh's VIS_TREES (see its comment and VTK/NOTES.md
# "2026-09-25 redesign").
case "$SYSTEM" in
    ls6)   VIS_TREES=(is_gcc132 is_intel241 is_intel261) ;;
    vista) VIS_TREES=(is_gcc132 is_gcc142 is_gcc151) ;;
    stampede3) VIS_TREES=(is_gcc132 is_gcc142 is_gcc151 is_gcc161
                          is_intel231 is_intel240 is_intel251 is_intel260) ;;
    *)     VIS_TREES=(is_gcc132) ;;
esac

# VisIt's own compiler tag, per-system -- unlike Qt6/ParaView/VTK, VisIt's
# real build toolchain genuinely varies by system (confirmed against each
# Visit/<system>/<system.env>'s own `module load` line). frontera and vista
# really do use gcc/13.2.0 (is_gcc132, confirmed present in both systems'
# own compiler-defines.inc); stampede3 uses intel/26.0 (is_intel260 since 2026-10-07;
# exact match in incs/s3/compiler-defines.inc); ls6 uses intel/19.1.1 --
# incs/ls6/compiler-defines.inc (ls6's own copy, not stampede3's, which has
# no intel19 option at all) has an is_intel19 flag (-> comp_fam_ver
# "intel19") that's a much closer match than anything stampede3's file
# offers.
case "$SYSTEM" in
    frontera)  VISIT_COMPILER_DEFINE=(--define 'is_gcc132 1') ;;
    # ls6/visit.bld switched from intel/19.1.1 to intel/24.1 (2026-08-15;
    # gcc/9.4.0 backend was too old for the promoted Qt6's GCC-13.2 ABI
    # need). is_intel241 confirmed in ls6's own compiler-defines.inc
    # (2026-09-25) -> comp_fam_ver intel24.
    ls6)       VISIT_COMPILER_DEFINE=(--define 'is_intel241 1') ;;
    # stampede3/visit.bld switched from intel/24.0 to intel/26.0
    # (2026-08-15). is_intel260 confirmed in stampede3's own
    # compiler-defines.inc (2026-10-07) -> comp_fam_ver intel26.
    stampede3) VISIT_COMPILER_DEFINE=(--define 'is_intel260 1') ;;
    vista)     VISIT_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;  # see MPI-tree note below
esac

# Compiler flag for the MPI-linked packages' tree (VisIt, paraview-osmesa)
# on vista: is_gcc142 (-> gcc14/openmpi5), not is_gcc132 (2026-09-30).
# They're built with gcc/13.2.0 but link openmpi/5.0.5, which lives in the
# gcc14 tree and puts gcc14/openmpi5 (not gcc13/openmpi5) on MODULEPATH --
# gcc13/openmpi5 is only reachable via openmpi/5.0.11, so the old tag made
# them invisible. gcc/13.2.0 and gcc/15.1.0 both also put the gcc14 tree
# on MODULEPATH, so these show up under any of the three gccs once
# openmpi/5.0.5 (plain or CUDA) is loaded.
case "$SYSTEM" in
    vista) PVO_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;
    *)     PVO_COMPILER_DEFINE=("${COMPILER_DEFINE[@]}") ;;
esac

# ParaView GUI's tree follows paraview-osmesa's on vista (2026-10-06): no
# MPI of its own, but gcc/14.2.0 only puts the gcc14 tree on MODULEPATH
# (gcc/13.2.0 puts both gcc13 and gcc14), so in gcc13 it was invisible to
# gcc/14.2.0 users and split from paraview-osmesa. Its qt6 dependency is
# RPM-built into gcc14 too (VIS_TREES).
case "$SYSTEM" in
    vista) PV_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;
    *)     PV_COMPILER_DEFINE=("${COMPILER_DEFINE[@]}") ;;
esac

# MPI tag -- path-naming only (comp_fam_ver), not the actual runtime module.
# Needed for paraview-osmesa AND Visit (engine_par is MPI-linked
# too, unlike Qt6/paraview6/vtk's plain GUI variants). Each system's own
# mpi-defines.inc (not stampede3's) was checked directly: frontera (real
# impi/21.9.0), ls6 (real impi/21.12), stampede3 (real impi/21.9), and vista
# (real openmpi/5.0.5) all have an exact matching mpiV option in their own
# file.
case "$SYSTEM" in
    frontera)  MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_9') ;;
    ls6)       MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_12') ;;
    stampede3) MPI_DEFINE=(--define 'is_impi 1' --define 'mpiV 21_9') ;;
    vista)     MPI_DEFINE=(--define 'is_openmpi 1' --define 'mpiV 5_05') ;;
esac

# ── Generic build-one-RPM helper ────────────────────────────────────────────
# project_dir: e.g. "Qt6"          tarball_name: e.g. "qt6"
# spec_file: e.g. "qt6-tar.spec"   -- both must already be staged by
#                                     stage-rpm.sh in <project_dir>/rpm-tarballs/
build_one_rpm() {
    local project_dir="$1" tarball_name="$2" spec_file="$3"
    shift 3
    local extra_defines=("$@")

    local tarball="$HERE/$project_dir/rpm-tarballs/${tarball_name}-${SYSTEM}.tar.gz"
    local staged_spec="$HERE/$project_dir/rpm-tarballs/$spec_file"
    if [[ ! -f "$tarball" || ! -f "$staged_spec" ]]; then
        echo "[package.sh]   ERROR: staged tarball/spec not found for $project_dir ($tarball_name)."
        echo "[package.sh]          Run 'bash stage-rpm.sh' (Part 1) for this app first."
        return 1
    fi
    cp "$tarball" "$TOPDIR/SOURCES/"
    cp "$staged_spec" "$TOPDIR/SPECS/"
    cp "$INCS"/*.inc "$TOPDIR/SPECS/"
    # vis-apps.inc: this repo's own shared compiler-selection table
    # (%include'd by qt6-tar.spec/paraview6-tar.spec/paraview6-osmesa-tar.spec),
    # staged alongside the spec by stage-rpm.sh -- distinct from $INCS above,
    # which is the site's own TACC-private RPM macro includes.
    [[ -f "$HERE/$project_dir/rpm-tarballs/vis-apps.inc" ]] && \
        cp "$HERE/$project_dir/rpm-tarballs/vis-apps.inc" "$TOPDIR/SPECS/"

    echo "[package.sh]   rpmbuild -bb $spec_file"
    if ! (cd "$TOPDIR/SPECS" && rpmbuild -bb --define "_topdir $TOPDIR" \
            "${extra_defines[@]+"${extra_defines[@]}"}" "$spec_file"); then
        echo "[package.sh]   FAILED: rpmbuild -bb $spec_file"
        return 1
    fi
}

package_qt6() {
    echo "[package.sh] === Qt6 ($SYSTEM) ==="
    # One RPM per compiler tree (2026-09-25: qt6-tar.spec %includes
    # compiler-defines.inc again -- see its header).
    local rc=0 t
    for t in "${VIS_TREES[@]}"; do
        build_one_rpm Qt6 qt6 qt6-tar.spec --define "$t 1" || rc=1
    done
    return $rc
}

package_paraview() {
    echo "[package.sh] === Paraview ($SYSTEM) ==="
    local rc=0
    build_one_rpm Paraview paraview-install paraview6-tar.spec \
        "${PV_COMPILER_DEFINE[@]}" || rc=1
    build_one_rpm Paraview paraview-osmesa-install paraview6-osmesa-tar.spec \
        "${PVO_COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}" || rc=1
    return $rc
}

package_vtk() {
    echo "[package.sh] === VTK ($SYSTEM) ==="
    local rc=0
    # Single serial package, one RPM per compiler tree (see VIS_TREES).
    local t
    for t in "${VIS_TREES[@]}"; do
        build_one_rpm VTK vtk-install vtk-tar.spec --define "$t 1" || rc=1
    done
    return $rc
}

package_visit() {
    echo "[package.sh] === Visit ($SYSTEM) ==="
    build_one_rpm Visit visit-install visit-tar.spec \
        "${VISIT_COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}"
}

RC=0
case "$APP" in
    qt6)      package_qt6      || RC=1 ;;
    paraview) package_paraview || RC=1 ;;
    vtk)      package_vtk      || RC=1 ;;
    visit)    package_visit    || RC=1 ;;
    all)
        package_qt6;      [[ $? -ne 0 ]] && RC=1
        package_paraview; [[ $? -ne 0 ]] && RC=1
        package_vtk;      [[ $? -ne 0 ]] && RC=1
        package_visit;    [[ $? -ne 0 ]] && RC=1
        ;;
    *)
        echo "Usage: $0 [qt6|paraview|vtk|visit|all]"
        exit 1
        ;;
esac

echo ""
echo "[package.sh] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
