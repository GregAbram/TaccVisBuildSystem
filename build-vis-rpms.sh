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
#   INSTALLED=/path/rpm-installed-ls6.txt bash build-vis-rpms.sh
#       per-RPM release: installed release + 1 for the same name and version
#       (an upgrade in place), else 0 (a new name, or a new version dir).
#       The file is build.slurm's NAME/VERSION/RELEASE list from a compute
#       node; RELEASE_NUM, if set, still wins. make-rpms.sh sets this.
#   DRY_RUN=1 ...                                  # print what would be built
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

INSTALLED="${INSTALLED:-}"
DRY_RUN="${DRY_RUN:-0}"
if [[ -n "$INSTALLED" && ! -f "$INSTALLED" ]]; then
    echo "ERROR: INSTALLED=$INSTALLED not found"
    exit 1
fi
BUILT=()   # one "name-version-release  (replaces ...)" line per RPM, for the summary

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

# Compiler trees that VTK and Qt6 are each RPM-built into (2026-09-25
# redesign -- see VTK/NOTES.md): the same gcc/13.2.0-built tarball goes
# into every compiler tree whose gcc backend is >= 13.2, since Lmod's
# hierarchy has no notion of ABI compatibility. One RPM per entry, each
# with a different comp_fam_ver (so different package name and install
# path). Flag names are from each system's own compiler-defines.inc.
#   ls6: intel/24.1 and intel/26.1 both use /scratch/tacc/apps/gcc/13.2.0.
#   vista: gcc/13.2.0, 14.2.0, 15.1.0 -> gcc13, gcc14, gcc15. Every
#     nvidia/* compiler there uses the system gcc 11 backend, so none
#     qualify (checked 2026-09-29 via each version's compilers/bin/localrc).
#   stampede3: gcc13 + intel24 + intel26 (2026-10-07, deliberate subset;
#     intel24 added 2026-10-23). gcc/15.1.0 and gcc/16.1.0 already put the
#     gcc13 tree on MODULEPATH, so the gcc13 RPM covers them. intel/26.0
#     (gcc 16.1 backend) is the latest intel and VisIt's compiler, so
#     VisIt's depends_on("qt6") resolves there. intel/24.0 (gcc 13.2
#     backend, the default intel) is ParaView's tree now -- see
#     PV_COMPILER_DEFINE below -- so the GUI's depends_on("qt6") resolves
#     there. Not covered: gcc/14.2.0 (sees only gcc14) and intel/23.1/25.x
#     (each sees only its own tree).
case "$SYSTEM" in
    ls6)   VIS_TREES=(is_gcc132 is_intel241 is_intel261) ;;
    vista) VIS_TREES=(is_gcc132 is_gcc142 is_gcc151) ;;
    stampede3) VIS_TREES=(is_gcc132 is_intel240 is_intel260) ;;
    *)     VIS_TREES=(is_gcc132) ;;
esac

# ls6/stampede3's VisIt targets intel/24.1 and intel/26.0 respectively
# (was intel/19.1.1 and intel/24.0 -- see Visit/{ls6,stampede3}/visit.bld
# for why). ls6: is_intel241 confirmed against ls6's compiler-defines.inc
# (2026-09-25) -> comp_fam_ver intel24, so VisIt lands in
# /opt/apps/intel24/impi21/visit. stampede3: is_intel260 confirmed against
# stampede3's compiler-defines.inc (2026-10-07) -> comp_fam_ver intel26, so
# VisIt lands in /opt/apps/intel26/impi21/visit (impi/21.18 -> impi21).
case "$SYSTEM" in
    frontera)  VISIT_COMPILER_DEFINE=(--define 'is_gcc132 1') ;;
    ls6)       VISIT_COMPILER_DEFINE=(--define 'is_intel241 1') ;;
    stampede3) VISIT_COMPILER_DEFINE=(--define 'is_intel260 1') ;;
    vista)     VISIT_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;  # see MPI-tree note below
    *)         echo "ERROR: no VISIT_COMPILER_DEFINE mapping for SYSTEM=$SYSTEM"; exit 1 ;;
esac

# Compiler flag for the MPI-linked packages' tree (VisIt, paraview-osmesa)
# on vista: is_gcc142 (-> gcc14/openmpi5), not is_gcc132 (2026-09-30).
# They're built with gcc/13.2.0 but link openmpi/5.0.5, which lives in the
# gcc14 tree and puts gcc14/openmpi5 (not gcc13/openmpi5) on MODULEPATH --
# gcc13/openmpi5 is only reachable via openmpi/5.0.11, so the old tag made
# them invisible. gcc/13.2.0 and gcc/15.1.0 both also put the gcc14 tree
# on MODULEPATH, so these show up under any of the three gccs once
# openmpi/5.0.5 (plain or CUDA) is loaded.
#
# stampede3 (2026-10-23): is_intel240 (-> intel24/impi21). Compute nodes have
# no usable impi under gcc/13.2.0 (the gcc13 impi/21.9 module is staff-node
# only), so gcc13/impi21 was unreachable there. Paraview/stampede3/
# stampede3.env now builds under intel/24.0 + impi/21.11 -- still gcc 13.2.0,
# which intel/24.0 puts on PATH -- and the default intel/24.0 + impi/21.11
# makes intel24/impi21 visible.
#
# ls6 (2026-11-09): is_intel241 (-> intel24/impi21), same reason. ls6's
# impi/21.12 exists only under intel/24.1 (gcc/13.2.0 offers impi/19.0.9 and
# 21.18), so the gcc13_2/impi21 modulefile's depends_on("impi/21.12") could
# never load. The build already linked intel24.1's impi 2021.12 with gcc
# 13.2.0, which intel/24.1 puts on PATH; Paraview/ls6/ls6.env now loads
# intel/24.1 explicitly.
case "$SYSTEM" in
    vista)     PVO_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;
    ls6)       PVO_COMPILER_DEFINE=(--define 'is_intel241 1') ;;
    stampede3) PVO_COMPILER_DEFINE=(--define 'is_intel240 1') ;;
    *)         PVO_COMPILER_DEFINE=("${COMPILER_DEFINE[@]}") ;;
esac

# ParaView GUI's tree follows paraview-osmesa's on vista (2026-10-06): no
# MPI of its own, but gcc/14.2.0 only puts the gcc14 tree on MODULEPATH
# (gcc/13.2.0 puts both gcc13 and gcc14), so in gcc13 it was invisible to
# gcc/14.2.0 users and split from paraview-osmesa. Its qt6 dependency is
# RPM-built into gcc14 too (VIS_TREES).
# stampede3 follows paraview-osmesa into intel24 the same way (2026-10-23),
# so the two variants never sit under different compiler families; ls6
# follows into intel24 (is_intel241) the same way (2026-11-09). qt6 is
# already RPM-built into intel24 on both (VIS_TREES).
case "$SYSTEM" in
    vista)     PV_COMPILER_DEFINE=(--define 'is_gcc142 1') ;;
    ls6)       PV_COMPILER_DEFINE=(--define 'is_intel241 1') ;;
    stampede3) PV_COMPILER_DEFINE=(--define 'is_intel240 1') ;;
    *)         PV_COMPILER_DEFINE=("${COMPILER_DEFINE[@]}") ;;
esac

# MPI tag -- paraview-osmesa and VisIt
# (2026-08-11: visit-tar.spec now includes mpi-defines.inc too, since VisIt
# links the site's own MPI module for engine_par rather than bundling one --
# same reasoning as the osmesa variants, see visit-tar.spec's comment).
# Path naming only (mpi_fam_ver), not the actual runtime module -- every
# impi 21.x mpiV maps to the same impi21 tree in mpi-defines.inc.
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
    local base_defines=(
        --define "_sourcedir $SOURCEDIR"
        --define "_specdir $HERE"
        --define "tacc_system $SYSTEM"
        "${extra_defines[@]+"${extra_defines[@]}"}"
    )

    # The binary package names and version these defines produce (e.g.
    # tacc-vtk-intel24-package/-modulefile 9.5.0), straight from the spec,
    # so the release lookup can't drift from what rpmbuild names them.
    local nv names=() version="" n v extra
    nv="$(rpmspec -q --builtrpms --qf '%{NAME} %{VERSION}\n' "${base_defines[@]}" "$HERE/$spec" 2>/dev/null)"
    while read -r n v extra; do
        # Only "NAME VERSION" lines: a site include can print to stdout while
        # the spec is parsed (vista's prints comp_fam=gcc).
        [[ -n "$v" && -z "$extra" && "$n" =~ ^[A-Za-z0-9._+-]+$ ]] || continue
        names+=("$n")
        version="$v"
    done <<< "$nv"
    if [[ ${#names[@]} -eq 0 ]]; then
        echo "[build-vis-rpms]   ERROR: rpmspec could not parse $spec"
        RC=1
        return
    fi

    # Release: RELEASE_NUM if set; else installed release + 1 for any of
    # these names at this version; else 0. Installed releases carry the
    # dist tag (1.el8) -- only the leading number counts.
    local release=0 replaces="" max=-1 line r
    if [[ -n "${RELEASE_NUM:-}" ]]; then
        release="$RELEASE_NUM"
    elif [[ -n "$INSTALLED" ]]; then
        for n in "${names[@]}"; do
            while IFS=$'\t' read -r line v r; do
                [[ "$line" == "$n" && "$v" == "$version" ]] || continue
                r="${r%%.*}"
                [[ "$r" =~ ^[0-9]+$ ]] || continue
                (( r > max )) && max=$r
            done < <(grep -v '^#' "$INSTALLED")
        done
        if (( max >= 0 )); then
            release=$((max + 1))
            replaces="  (replaces $version-$max)"
        fi
    fi

    for n in "${names[@]}"; do
        BUILT+=("$n-$version-$release$replaces")
    done

    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[build-vis-rpms]   would build $spec as release $release: ${names[*]}"
        return
    fi
    echo "[build-vis-rpms]   rpmbuild -bb $spec (release $release)"
    rpmbuild -bb \
        "${base_defines[@]}" \
        --define "release_num $release" \
        "$HERE/$spec" || RC=1
}

build_vtk() {
    echo "[build-vis-rpms] === VTK ($SYSTEM) ==="
    # Single serial package (no vtk-osmesa since the 2026-09-25 redesign),
    # one RPM per compiler tree.
    local t
    for t in "${VIS_TREES[@]}"; do
        build_one vtk-tar.spec "vtk-install-${SYSTEM}.tar.gz" --define "$t 1"
    done
}
build_paraview() {
    echo "[build-vis-rpms] === ParaView ($SYSTEM) ==="
    build_one paraview6-tar.spec        "paraview-install-${SYSTEM}.tar.gz"        "${PV_COMPILER_DEFINE[@]}"
    build_one paraview6-osmesa-tar.spec "paraview-osmesa-install-${SYSTEM}.tar.gz" "${PVO_COMPILER_DEFINE[@]}" "${MPI_DEFINE[@]}"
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
    # One RPM per compiler tree, same as VTK (2026-09-25: qt6-tar.spec
    # %includes compiler-defines.inc again -- it moved back out of the
    # core tree; see its header).
    local t
    for t in "${VIS_TREES[@]}"; do
        build_one qt6-tar.spec "qt6-${SYSTEM}.tar.gz" --define "$t 1"
    done
}
build_mesagl() {
    echo "[build-vis-rpms] === MesaGL ($SYSTEM) ==="
    # mesagl-tar.spec deliberately doesn't %include compiler-defines.inc
    # (Frontera-only core-tree package; needs to be reachable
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
if [[ ${#BUILT[@]} -gt 0 ]]; then
    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[build-vis-rpms] Would build:"
    else
        echo "[build-vis-rpms] Built (install list):"
    fi
    printf '  %s\n' "${BUILT[@]}"
fi
echo "[build-vis-rpms] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
