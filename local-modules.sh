# local-modules.sh — mimics what each package's real Lmod modulefile does,
# but rooted at wherever this script actually lives instead of the
# hardcoded /opt/apps the real modulefiles use (they're genuinely
# non-relocatable -- see Qt6/qt6-tar.spec's name-defines-noreloc.inc).
#
# Drop this file directly into the directory that contains your extracted
# `opt/` tree (i.e. `rpm2cpio pkg.rpm | cpio -idmv` was run *in* that same
# directory, or `opt/` was copied under it) -- _LM_HERE is derived from
# this script's own location, so it doesn't matter where that directory is.
#
# Usage (must be sourced, not executed):
#   module load gcc/13.2.0                  # or intel/24.1, intel/26.1 (ls6) --
#   source local-modules.sh qt6             #   picks the compiler tree, see below
#   source local-modules.sh vtk             # also loads qt6, same as the real module
#   source local-modules.sh paraview
#   source local-modules.sh paraview-osmesa
#   source local-modules.sh visit
#   source local-modules.sh mesagl          # Frontera only
#
#   SYSTEM=ls6 source local-modules.sh qt6  # override hostname detection
#   _LM_HERE=/some/other/dir source local-modules.sh qt6   # override root
#   LM_TREE=intel26 source local-modules.sh vtk  # force a compiler tree
#
# Compiler trees (2026-09-29, matches the 2026-09-25 redesign -- see
# VTK/NOTES.md): qt6 and vtk are RPM-built into *every* compiler tree whose
# gcc backend is >= 13.2 (ls6: gcc13_2, intel24, intel26), and their real
# modulefiles have no compiler guard -- Lmod only shows them when that
# tree's compiler is loaded. This script mimics that: it reads the loaded
# compiler from Lmod's LMOD_FAMILY_COMPILER{,_VERSION} and refuses (like
# Lmod would) if it isn't one the package is installed for. So load the
# compiler you want to test under *first*. vtk-osmesa is retired -- use vtk
# with VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow instead.
#
# What this does NOT do: it does not touch MODULEPATH or register these as
# real Lmod modules -- it just exports PATH/LD_LIBRARY_PATH/TACC_*_DIR the
# same way the generated .lua would, so you can run the actual binaries.
# The one thing it can't fake is the real compiler/MPI module load() calls
# each modulefile makes (gcc/13.2.0, impi/..., etc.) -- those are real site
# modules, so this script issues real `module load` calls for them, same as
# the Lmod modulefile would.
#
# Caveat: this is additive, not swap-aware -- unlike a real `module load`
# followed by `module unload`/`module swap`, sourcing this for one app does
# NOT clean up whatever a *previous* `source local-modules.sh <other-app>`
# in the same shell already left on PATH/LD_LIBRARY_PATH. Source it once
# per app in a fresh shell rather than stacking multiple apps' sources in
# the same one -- otherwise a stale LD_LIBRARY_PATH entry from an earlier
# app can silently shadow the one you actually meant to test. Hit live
# 2026-08-20: a vtk-osmesa smoke test picked up a GUI-variant VTK's
# libvtkRenderingOpenGL2.so (X11-linked) instead of its own (confirmed
# X-free via CMakeCache.txt + readelf) purely because the same shell had
# already sourced this for other apps earlier in the session -- a fresh
# shell resolved it immediately, no actual bug in the build or packaging.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[local-modules.sh] ERROR: this must be sourced, not executed — run 'source local-modules.sh <app>'"
    exit 1
fi

_LM_APP="$1"
_LM_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo _LM_APP ${_LM_APP}
echo _LM_HERE ${_LM_HERE}

# ── System detection (same convention as the rest of this repo) ────────────
if [[ -z "${SYSTEM:-}" ]]; then
    _LM_HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$_LM_HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$_LM_HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$_LM_HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$_LM_HN" | grep -qi vista;     then SYSTEM=vista
    else
        echo "[local-modules.sh] ERROR: cannot detect TACC system from hostname ($_LM_HN)"
        echo "                   Export SYSTEM=<frontera|ls6|stampede3|vista> and re-source."
        unset _LM_APP _LM_HERE _LM_HN
        return 1 2>/dev/null || exit 1
    fi
    unset _LM_HN
fi

echo system ${SYSTEM}

OPT_DIR=${_LM_HERE}/opt
echo OPT_DIR ${OPT_DIR}

# DejaVu's RPM installs its fonts under a different directory name
# depending on the OS family -- same fact visit-tar.spec's own modulefile
# generation already accounts for (see its QT_FONTDIR logic): Rocky8
# (ls6/vista) uses .../dejavu-sans-fonts, but Frontera's RHEL7-family
# image uses the shorter .../dejavu instead (that path doesn't exist
# there at all -- confirmed 2026-08-11 on a real Frontera node). This
# script had the Rocky8 path hardcoded in all four QT_QPA_FONTDIR
# exports below with no Frontera override at all until hit live
# 2026-08-20 ("QFontDatabase: Cannot find font directory") -- same class
# of simulator/spec drift as everything else in this file's own header
# caveat. stampede3 is grouped with frontera elsewhere in this repo (see
# tools/setup_deps.sh) as the same older OS family, so it likely needs
# the short name too, but that's unverified -- only frontera has actually
# been checked, so only it is special-cased here, matching visit-tar.spec.
_LM_QT_FONTDIR="/usr/share/fonts/dejavu-sans-fonts"
[[ "$SYSTEM" == "frontera" ]] && _LM_QT_FONTDIR="/usr/share/fonts/dejavu"

# Confirmed directly from each system's own real compiler-defines.inc --
# frontera/ls6 tag "gcc13_2", stampede3/vista tag "gcc13" -- despite all
# four building against the same gcc/13.2.0 (stampede3 briefly moved to
# gcc/16.1.0 to match its latest intel's own backend, then reverted:
# gcc/16.1.0 is too new to compile the bundled LLVM ospray needs -- see
# Qt6/qt6-tar.spec's own comment). Do not assume these tags match the
# module version string; they don't.
case "$SYSTEM" in
    frontera|ls6)         _LM_COMP=gcc13_2 ;;
    stampede3|vista)      _LM_COMP=gcc13   ;;
    *) echo "[local-modules.sh] ERROR: no comp_fam_ver mapping for SYSTEM=$SYSTEM"; return 1 2>/dev/null || exit 1 ;;
esac

echo _LM_COMP ${_LM_COMP}

# ── MPI module: real site module names, same values
# paraview6-osmesa-tar.spec load()s in its real modulefile.
case "$SYSTEM" in
    frontera)  _LM_MPI="impi/21.9.0"   ;;
    ls6)       _LM_MPI="impi/21.12"    ;;
    stampede3) _LM_MPI="impi/21.11"    ;;   # under intel/24.0 (2026-10-23)
    vista)     _LM_MPI="openmpi/5.0.5" ;;
esac


echo _LM_MPI ${_LM_MPI}

# ── mpi_fam_ver directory tag: the real name-defines-noreloc.inc "Compiler
# *and* MPI Specific" branch inserts this as its own path segment --
# %{comp_fam_ver}/%{mpi_fam_ver}/%{pkg_base_name}/%{pkg_version} -- for
# vtk-osmesa/paraview-osmesa, and (as of 2026-08-11) VisIt too, now that
# visit-tar.spec includes mpi-defines.inc (it links the site's own MPI for
# engine_par same as the osmesa variants do -- see visit-tar.spec's and
# build-vis-rpms.sh's comments). Confirmed against the real extracted
# vtk-osmesa/paraview-osmesa trees only: stampede3 is
# gcc13/impi21/vtk-osmesa/9.5.0, frontera is gcc13_2/impi21_9/...,
# ls6 is gcc13_2/impi21/... (and VisIt intel24/impi21/..., confirmed
# 2026-09-27), vista is gcc13/openmpi5/... -- NOT the same
# string as the module name/version (_LM_MPI above), confirmed per-system
# since it doesn't just follow mpiV mechanically (frontera "impi21_9" vs
# stampede3 "impi21" despite both being impi/21.9-ish). VisIt's own tag is
# NOT yet confirmed against a real extracted tree -- build-vis-rpms.sh now
# passes it the same MPI_DEFINE values as the osmesa variants get on each
# system, so it should produce the identical tag string, but this hasn't
# been checked against an actual rebuilt/reinstalled VisIt yet. Verify the
# WARNING below doesn't fire once you've reinstalled with the fixed spec,
# and correct this if the real path differs.
case "$SYSTEM" in
    frontera)  _LM_MPI_TAG="impi21_9"  ;;
    ls6)       _LM_MPI_TAG="impi21"    ;;
    stampede3) _LM_MPI_TAG="impi21"    ;;
    vista)     _LM_MPI_TAG="openmpi5"  ;;
esac

echo _LM_MPI_TAG ${_LM_MPI_TAG}

# ── ParaView's own compiler -- gcc/13.2.0, installed only in the gcc tree,
# and its real modulefile still has the vis-apps.inc isloaded()-guarded
# compiler load (which can never fire there, but is mimicked as-is).
# `module is-loaded <name>` is a real Lmod CLI subcommand (works from
# plain bash), so this doesn't clobber an already-loaded Intel compiler via
# Lmod's family("compiler") exclusivity. Also reused by mesagl (Frontera).
case "$SYSTEM" in
    stampede3) _LM_QT6_COMPILER="gcc/13.2.0"; _LM_QT6_COMPILER_ALT="intel/26.0" ;;
    ls6)       _LM_QT6_COMPILER="gcc/13.2.0"; _LM_QT6_COMPILER_ALT="intel/24.1" ;;
    *)         _LM_QT6_COMPILER="gcc/13.2.0"; _LM_QT6_COMPILER_ALT=""           ;;
esac

_lm_load_qt6_compiler() {
    module is-loaded "$_LM_QT6_COMPILER" 2>/dev/null && return 0
    [[ -n "$_LM_QT6_COMPILER_ALT" ]] && module is-loaded "$_LM_QT6_COMPILER_ALT" 2>/dev/null && return 0
    module load "$_LM_QT6_COMPILER"
}

# ── Compiler trees qt6/vtk are installed into, as "<module> <comp_fam_ver>"
# pairs -- keep in sync with build-vis-rpms.sh's VIS_TREES. comp_fam_ver
# values are from each system's own compiler-defines.inc (ls6: is_gcc132 ->
# gcc13_2, is_intel241 -> intel24, is_intel261 -> intel26); they are NOT a
# mechanical function of the module version (stampede3/vista tag gcc/13.2.0
# as "gcc13", frontera/ls6 as "gcc13_2").
case "$SYSTEM" in
    ls6)             _LM_TREES=("gcc/13.2.0 gcc13_2" "intel/24.1 intel24" "intel/26.1 intel26") ;;
    frontera)        _LM_TREES=("gcc/13.2.0 gcc13_2") ;;
    vista)           _LM_TREES=("gcc/13.2.0 gcc13" "gcc/14.2.0 gcc14" "gcc/15.1.0 gcc15") ;;
    stampede3)       _LM_TREES=("gcc/13.2.0 gcc13" "gcc/15.1.0 gcc13" "gcc/16.1.0 gcc13"
                                "intel/24.0 intel24" "intel/26.0 intel26") ;;   # gcc15/16 see gcc13's tree
esac

# _lm_tree: echo the comp_fam_ver tree for the currently loaded compiler
# (or $LM_TREE if set), or nothing if the loaded compiler has no tree --
# i.e. where Lmod would say the module doesn't exist.
_lm_tree() {
    if [[ -n "${LM_TREE:-}" ]]; then echo "$LM_TREE"; return; fi
    local cur="${LMOD_FAMILY_COMPILER:-}/${LMOD_FAMILY_COMPILER_VERSION:-}" t
    for t in "${_LM_TREES[@]}"; do
        [[ "${t% *}" == "$cur" ]] && { echo "${t#* }"; return; }
    done
}

# _lm_require_tree PKG: set _LM_TREE or complain the way Lmod would.
_lm_require_tree() {
    _LM_TREE="$(_lm_tree)"
    if [[ -z "$_LM_TREE" ]]; then
        echo "[local-modules.sh] ERROR: $1 isn't installed for the loaded compiler"
        echo "                   (${LMOD_FAMILY_COMPILER:-none}/${LMOD_FAMILY_COMPILER_VERSION:-}) -- load one of:"
        local t; for t in "${_LM_TREES[@]}"; do echo "                     ${t% *}"; done
        return 1
    fi
}

# VisIt's own comp_fam_ver. ls6's "intel24" CONFIRMED 2026-09-27 against
# the real RPM (opt/apps/intel24/impi21/visit/3.5.0) built with
# is_intel241. stampede3 is "intel26" from is_intel260 (2026-10-07; was
# intel24 from the stale is_intel240 before VisIt moved to intel/26.0).
# Not yet confirmed against a real RPM built with the new flag.
case "$SYSTEM" in
    frontera)  _LM_VISIT_COMP=gcc13_2 ;;
    ls6)       _LM_VISIT_COMP=intel24 ;;
    stampede3) _LM_VISIT_COMP=intel26 ;;
    vista)     _LM_VISIT_COMP=gcc14   ;;   # 2026-09-30: see _LM_PVO_COMP
esac

# paraview-osmesa's comp_fam_ver -- the gcc tree everywhere except vista,
# where it and VisIt are packaged is_gcc142 -> gcc14 (2026-09-30): they
# link openmpi/5.0.5, which lives in the gcc14 tree and puts gcc14/openmpi5
# on MODULEPATH (build-vis-rpms.sh's PVO_COMPILER_DEFINE comment). The
# ParaView GUI follows it on vista (2026-10-06, PV_COMPILER_DEFINE).
# stampede3 (2026-10-23): both in intel24 (is_intel240) -- built under
# intel/24.0 + impi/21.11 since compute nodes have no impi under gcc/13.2.0;
# see build-vis-rpms.sh's PVO_COMPILER_DEFINE comment. ls6 (2026-11-09):
# both in intel24 (is_intel241) -- impi/21.12 only loads under intel/24.1.
case "$SYSTEM" in
    vista)     _LM_PVO_COMP=gcc14;   _LM_PV_COMP=gcc14 ;;
    stampede3) _LM_PVO_COMP=intel24; _LM_PV_COMP=intel24 ;;
    ls6)       _LM_PVO_COMP=intel24; _LM_PV_COMP=intel24 ;;
    *)         _LM_PVO_COMP="$_LM_COMP"; _LM_PV_COMP="$_LM_COMP" ;;
esac

# ParaView's compiler: what makes its tree visible. intel/24.0 on stampede3,
# intel/24.1 on ls6 (their gcc 13.2.0 backend is what ParaView was built
# with); elsewhere the same guarded gcc/13.2.0 load as qt6.
_lm_load_pv_compiler() {
    if [[ "$SYSTEM" == "stampede3" ]]; then
        module is-loaded intel/24.0 2>/dev/null || module load intel/24.0
    elif [[ "$SYSTEM" == "ls6" ]]; then
        module is-loaded intel/24.1 2>/dev/null || module load intel/24.1
    else
        _lm_load_qt6_compiler
    fi
}

echo _LM_VISIT_COMP ${_LM_VISIT_COMP}

# ── VisIt's own runtime module list, real site module names, same values
# visit-tar.spec's real modulefile load()s. ls6/stampede3's impi/python
# pairings are both confirmed against real interactive checks (2026-08-15
# stampede3, 2026-08-16 ls6 -- see Visit/{ls6,stampede3}/*.env's own
# comments and visit-tar.spec's matching RUNTIME_MODULES case block).
case "$SYSTEM" in
    frontera)  _LM_VISIT_RUNTIME=(gcc/13.2.0 impi/21.9.0) ;;
    ls6)       _LM_VISIT_RUNTIME=(intel/24.1 impi/21.12 python/3.12.11) ;;
    stampede3) _LM_VISIT_RUNTIME=(intel/26.0 impi/21.18 python/3.12.11) ;;
    # vista's real modulefile depends on nothing (2026-09-30: the gcc14/
    # openmpi5 tree guarantees a gcc + openmpi/5.0.5); load the pair a user
    # would have to have loaded to see it.
    vista)     _LM_VISIT_RUNTIME=(gcc/13.2.0 openmpi/5.0.5) ;;
esac

# vista's real VisIt/paraview-osmesa modulefiles load nothing (2026-09-30):
# they sit in gcc14/openmpi5, visible only once a gcc and openmpi/5.0.5 are
# loaded. Mimic that without swapping out a compiler/MPI the caller already
# has (a gcc/14.2.0 or 15.1.0 user keeps it): load _LM_VISIT_RUNTIME only
# when no MPI family is loaded yet.
_lm_load_vista_mpi_prereqs() {
    [[ -n "${LMOD_FAMILY_MPI:-}" ]] && return 0
    module load "${_LM_VISIT_RUNTIME[@]}"
}

# _lm_pvps_shim: stand-in for ParaView's bin/pv-parallel-startup (2026-09-30).
# The RPM's script -- run by name from bin/default_servers.pvsc's "auto"
# server -- does `module load openmpi/... paraview-osmesa` then `ibrun
# pvserver`; in a local-modules.sh tree paraview-osmesa isn't an installed
# module, so that load fails. Generate a same-named script in
# $_LM_HERE/.local-modules-bin that sources this file's paraview-osmesa case
# instead, and put it ahead of ParaView's bin/ on PATH. Nothing in the
# unpacked opt/ tree is modified, so re-unpacking an RPM doesn't undo it.
_lm_pvps_shim() {
    # Not $_LM_HERE: the paraview case's nested `source ... qt6` unsets it
    # on the way out (same trap as _LM_DIR, see the visit case).
    local here; here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local d="$here/.local-modules-bin"
    local self="$here/$(basename "${BASH_SOURCE[0]}")"
    mkdir -p "$d" || return 0
    cat > "$d/pv-parallel-startup" <<EOS
#!/bin/bash
# Generated by local-modules.sh (paraview case) -- see _lm_pvps_shim there.
type module >/dev/null 2>&1 || source "\${LMOD_PKG:-/opt/apps/lmod/lmod}/init/bash"
source "$self" paraview-osmesa > /dev/null 2>&1 || exit 1
ibrun "\$TACC_PARAVIEW_OSMESA_BIN/pvserver" > /dev/null 2>&1
EOS
    chmod 755 "$d/pv-parallel-startup"
    export PATH="$d:$PATH"
}

_lm_pkgdir() {
    # For the gcc-tree-only packages (paraview, paraview-osmesa).
    # $1 = pkg_base_name  $2 = version
    # $3 = optional mpi_fam_ver tag (paraview-osmesa only) --
    #      inserted between comp_fam_ver and pkg_base_name, matching the
    #      real name-defines-noreloc.inc "Compiler *and* MPI Specific"
    #      INSTALL_SUFFIX layout.
    if [[ -n "${3:-}" ]]; then
        echo "${OPT_DIR}/apps/$_LM_COMP/$3/$1/$2"
    else
        echo "${OPT_DIR}/apps/$_LM_COMP/$1/$2"
    fi
}

_lm_export_common() {
    # $1=MODULE_VAR (e.g. QT6)  $2=pkg_dir  $3=lib subdir name (lib or lib64)
    local var="$1" dir="$2" libsub="${3:-lib}"
    export "${var}_DIR=$dir"
    export "TACC_${var}_DIR=$dir"
    export "TACC_${var}_INC=$dir/include"
    export "TACC_${var}_LIB=$dir/$libsub"
    export "TACC_${var}_BIN=$dir/bin"
}

case "$_LM_APP" in
    qt6)
        # Installed per compiler tree (2026-09-25), no compiler guard in the
        # real modulefile -- only visible when a tree's compiler is loaded.
        _lm_require_tree qt6 || { unset _LM_APP _LM_HERE; return 1 2>/dev/null || exit 1; }
        _LM_DIR="${OPT_DIR}/apps/${_LM_TREE}/qt6/6.8.3"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        export PATH="$_LM_DIR/bin:$PATH"
        export LD_LIBRARY_PATH="$_LM_DIR/lib:$LD_LIBRARY_PATH"
        export CMAKE_PREFIX_PATH="$_LM_DIR${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        _lm_export_common QT6 "$_LM_DIR" lib
        echo "[local-modules.sh] qt6 -> $_LM_DIR"
        ;;

    vtk)
        # Same tree as qt6 (the real modulefile depends_on("qt6"), which
        # resolves in the same compiler tree).
        _lm_require_tree vtk || { unset _LM_APP _LM_HERE; return 1 2>/dev/null || exit 1; }
        source "${BASH_SOURCE[0]}" qt6
        _LM_DIR="${OPT_DIR}/apps/$(_lm_tree)/vtk/9.5.0"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        export PATH="$_LM_DIR/bin:$PATH"
        # No LD_LIBRARY_PATH for VTK's own libs (incl. the bundled
        # libOSMesa) -- $ORIGIN-relative RPATH throughout. Qt6's
        # LD_LIBRARY_PATH, set by the qt6 source above, is what VTK needs.
        export CMAKE_PREFIX_PATH="$_LM_DIR${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
        _lm_export_common VTK "$_LM_DIR" lib64
        echo "[local-modules.sh] vtk -> $_LM_DIR"
        echo "[local-modules.sh]   headless: falls back to EGL without DISPLAY; force OSMesa with"
        echo "[local-modules.sh]   export VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow"
        ;;

    vtk-osmesa)
        echo "[local-modules.sh] vtk-osmesa was retired 2026-09-25 -- use 'vtk' (it bundles OSMesa);"
        echo "                   export VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow to force it."
        unset _LM_APP _LM_HERE
        return 1 2>/dev/null || exit 1
        ;;

    paraview)
        # TODO(2026-08-15): CHANGED -- ParaView no longer bundles Qt6/the
        # compiler runtime (see Paraview/prep_for_rpm.sh's
        # unbundle_shared_deps()), so this now needs the same qt6 source +
        # explicit compiler load VTK's case already does, rather than
        # relying on a private bundled copy.
        # ParaView is installed in one gcc tree ($_LM_PV_COMP).
        if [[ "$SYSTEM" == "vista" ]]; then
            # vista (2026-10-06): gcc14 tree, and the real modulefile loads
            # no compiler -- visible under gcc/13.2.0, 14.2.0 or 15.1.0,
            # with depends_on("qt6") resolving in the loaded compiler's
            # tree. Keep the caller's compiler; load gcc/13.2.0 only if
            # none is loaded (same idea as _lm_load_vista_mpi_prereqs).
            [[ -n "${LMOD_FAMILY_COMPILER:-}" ]] || module load gcc/13.2.0
            source "${BASH_SOURCE[0]}" qt6 || { unset _LM_APP _LM_HERE; return 1 2>/dev/null || exit 1; }
        else
            # Make sure the qt6 source below resolves to ParaView's tree.
            _lm_load_pv_compiler
            LM_TREE="$_LM_PV_COMP" source "${BASH_SOURCE[0]}" qt6
        fi
        _LM_DIR="${OPT_DIR}/apps/${_LM_PV_COMP}/paraview/6.1.1"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        [[ "$SYSTEM" == "vista" ]] || _lm_load_pv_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        # No LD_LIBRARY_PATH for ParaView's own libs -- $ORIGIN-relative
        # RUNPATH (clean_rpaths()). Qt6's LD_LIBRARY_PATH, already set by
        # the qt6 source above, is what the now-unbundled Qt6 core libs
        # need.
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        _lm_export_common PARAVIEW "$_LM_DIR" lib
        _lm_pvps_shim
        echo "[local-modules.sh] paraview -> $_LM_DIR (pv-parallel-startup -> $(command -v pv-parallel-startup))"
        ;;

    paraview-osmesa)
        # TODO(2026-08-15): CHANGED -- this variant never bundled Qt6
        # (headless), but did bundle the compiler runtime, which is now
        # also unbundled -- needs an explicit compiler load, same as
        # paraview above (but no qt6 source -- not needed for this
        # variant).
        _LM_DIR="${OPT_DIR}/apps/${_LM_PVO_COMP}/${_LM_MPI_TAG}/paraview-osmesa/6.1.1"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        if [[ "$SYSTEM" == "vista" ]]; then
            _lm_load_vista_mpi_prereqs
        else
            # Compiler first: under intel/24.0 (stampede3) impi/21.11 and
            # under intel/24.1 (ls6) impi/21.12 only
            # becomes loadable once the compiler is.
            _lm_load_pv_compiler
            module load "$_LM_MPI"
        fi
        export PATH="$_LM_DIR/bin:$PATH"
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        _lm_export_common PARAVIEW_OSMESA "$_LM_DIR" lib
        echo "[local-modules.sh] paraview-osmesa -> $_LM_DIR"
        ;;

    visit)
        # TODO(2026-08-15): CHANGED -- VisIt no longer bundles Qt6 either
        # (see Visit/prep_for_rpm.sh), needs the qt6 source now, same as
        # paraview above. Order matters: load VisIt's own RUNTIME_MODULES
        # (its compiler/MPI) first, *then* source qt6 -- qt6's own compiler
        # load is guarded (_lm_load_qt6_compiler, using `module is-loaded`
        # instead of an unconditional `module load`), but the guard only
        # works if VisIt's Intel compiler is already active *when qt6's
        # case runs* -- sourcing qt6 first would see nothing loaded yet and
        # load gcc unconditionally, which VisIt's own later RUNTIME_MODULES
        # load would then swap back out, leaving the wrong compiler active
        # at the end either way.
        #
        # qt6 resolves in VisIt's own compiler tree (intel24 on ls6), since
        # VisIt's RUNTIME_MODULES load that compiler first -- matching the
        # real depends_on("qt6").
        #
        # _LM_DIR is deliberately computed AFTER the recursive qt6 source
        # below, not before -- `source "${BASH_SOURCE[0]}" qt6` runs this
        # same script recursively in this shell, and its own end-of-script
        # `unset _LM_APP _LM_HERE _LM_DIR _LM_TREE` wipes out whatever this case
        # already assigned to the shared global _LM_DIR, since it's not
        # scoped to that inner invocation. Hit live 2026-08-19: `source
        # local-modules.sh visit` printed "visit -> " with _LM_DIR empty,
        # PATH left without VisIt's own bin/ at all. vtk/paraview avoid
        # this only because they already happen to compute their own
        # _LM_DIR after their recursive qt6 source call -- matching that
        # order here fixes it without touching the module-load ordering
        # above (still load()s VisIt's own RUNTIME_MODULES before sourcing
        # qt6, so qt6 picks up VisIt's compiler tree).
        if [[ "$SYSTEM" == "vista" ]]; then
            _lm_load_vista_mpi_prereqs
        else
            module load "${_LM_VISIT_RUNTIME[@]}"
        fi
        source "${BASH_SOURCE[0]}" qt6
        _LM_DIR="${OPT_DIR}/apps/${_LM_VISIT_COMP}/${_LM_MPI_TAG}/visit/3.5.0"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        export PATH="$_LM_DIR/bin:$PATH"
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        # No LD_LIBRARY_PATH, deliberately -- same RPATH-backfill reasoning
        # as paraview's, see visit-tar.spec's own modulefile comment. Qt6's
        # own LD_LIBRARY_PATH (from the qt6 source above) covers the
        # now-unbundled Qt6 core libs.
        _lm_export_common VISIT "$_LM_DIR" lib
        echo "[local-modules.sh] visit -> $_LM_DIR"
        ;;

    mesagl)
        # Frontera-only (no other system needs a private GLX+swr Mesa) --
        # top-level, compiler-non-specific install path, same reasoning and
        # same layout convention as qt6's own case above (mesagl-tar.spec
        # deliberately doesn't %include compiler-defines.inc either).
        _LM_DIR="${OPT_DIR}/apps/mesagl/26.2.1"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        # Same compiler (gcc/13.2.0), same guard reasoning as qt6's own —
        # reusing the helper directly rather than duplicating the isloaded()
        # check.
        _lm_load_qt6_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        # No LD_LIBRARY_PATH, deliberately -- same reasoning as
        # mesagl-tar.spec's modulefile comment: mesagl is an explicit,
        # opt-in, process-scoped LD_PRELOAD wrapper, not something that
        # should apply to every process in the shell just because this
        # module is loaded. Mesa's own .so files find each other via
        # $ORIGIN-relative RPATH (prep_for_rpm.sh's clean_rpaths backfill).
        _lm_export_common MESAGL "$_LM_DIR" mesa/26.2.1/lib
        echo "[local-modules.sh] mesagl -> $_LM_DIR"
        echo "[local-modules.sh]   try: mesagl <some GLX binary>"
        ;;

    *)
        echo "[local-modules.sh] Usage: source local-modules.sh <app>"
        echo "                   <app> one of: qt6 | vtk | paraview | paraview-osmesa | visit | mesagl"
        unset _LM_APP _LM_HERE
        return 1 2>/dev/null || exit 1
        ;;
esac

unset _LM_APP _LM_HERE _LM_DIR _LM_TREE
