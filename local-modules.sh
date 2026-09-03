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
#   source local-modules.sh qt6
#   source local-modules.sh vtk             # also loads qt6, same as the real module
#   source local-modules.sh vtk-osmesa
#   source local-modules.sh paraview
#   source local-modules.sh paraview-osmesa
#   source local-modules.sh visit
#   source local-modules.sh mesagl          # Frontera only
#
#   SYSTEM=ls6 source local-modules.sh qt6  # override hostname detection
#   _LM_HERE=/some/other/dir source local-modules.sh qt6   # override root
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

# ── MPI module: real site module names, same values vtk-osmesa-tar.spec /
# paraview6-osmesa-tar.spec load() in their real modulefiles.
case "$SYSTEM" in
    frontera)  _LM_MPI="impi/21.9.0"   ;;
    ls6)       _LM_MPI="impi/21.12"    ;;
    stampede3) _LM_MPI="impi/21.9"     ;;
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
# ls6 is gcc13_2/impi21/..., vista is gcc13/openmpi5/... -- NOT the same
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

# ── Qt6/ParaView/VTK's own compiler -- uniformly gcc/13.2.0 (stampede3
# briefly moved to gcc/16.1.0 to match its latest intel's own backend,
# then reverted -- see Qt6/qt6-tar.spec's own comment). Also the Intel
# compiler (if any) already known to satisfy that need without an
# explicit load, mirroring qt6-tar.spec's own isloaded()-guarded load()
# (still applies after the gcc/13.2.0 revert -- intel/26.0's gcc/16.1.0
# libstdc++ is a strict ABI superset of gcc/13.2.0's, so it still covers
# gcc/13.2.0-built Qt6 at runtime regardless of which gcc built it) --
# `module is-loaded <name>` is a real Lmod CLI subcommand (confirmed
# working from plain bash, not just Lua modulefiles), used below instead
# of unconditionally loading, so this script doesn't clobber an
# already-loaded Intel compiler the way an unguarded `module load` would
# via Lmod's family("compiler") exclusivity -- exactly the bug this whole
# session started from (VisIt's own intel19 vs. Qt6's gcc need on ls6).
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

# VisIt's own comp_fam_ver, genuinely different from qt6/vtk/paraview's on
# ls6 and stampede3. stampede3's "intel24" tag CONFIRMED 2026-08-19 against
# a real extracted RPM (opt/apps/intel24/impi21/visit/3.5.0 exists exactly
# as constructed) despite VisIt's actual build compiler having moved on to
# intel/26.0 -- the site's own comp_fam_ver tag apparently doesn't track
# the exact Intel version number the way gcc's tags loosely do (see the
# gcc13 vs gcc13_2 split above, which also isn't a mechanical function of
# the module version string). Do not assume "intel24"/"intel19" will bump
# just because the underlying intel/NN.n module does.
#
# ls6's "intel19" tag is still UNCONFIRMED against a real extracted tree
# (no ls6 RPM checked yet) -- given the stampede3 result above, don't
# assume it needs to change to "intel24" just because ls6's VisIt moved
# from intel/19.1.1 to intel/24.1; verify against a real ls6 extraction
# before touching it.
case "$SYSTEM" in
    frontera)  _LM_VISIT_COMP=gcc13_2 ;;
    ls6)       _LM_VISIT_COMP=intel19 ;;  # UNCONFIRMED -- see comment above
    stampede3) _LM_VISIT_COMP=intel24 ;;  # CONFIRMED 2026-08-19 against a real extracted RPM
    vista)     _LM_VISIT_COMP=gcc13   ;;
esac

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
    vista)     _LM_VISIT_RUNTIME=(ucc/1.7.0 ucx/1.20.0 xalt/3.1 gcc/13.2.0 openmpi/5.0.5) ;;
esac

_lm_pkgdir() {
    # $1 = pkg_base_name (e.g. qt6, vtk, vtk-osmesa, paraview, paraview-osmesa, visit)
    # $2 = version
    # $3 = optional mpi_fam_ver tag (vtk-osmesa/paraview-osmesa only) --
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
        # TODO(2026-08-15): path no longer nested under $_LM_COMP -- qt6
        # moved to the top-level, compiler-independent module tier (see
        # Qt6/qt6-tar.spec's own comment), so _lm_pkgdir's comp-prefixed
        # helper no longer applies here. Direct path below assumes
        # name-defines-noreloc.inc's "Compiler Non-specific" branch
        # (INSTALL_SUFFIX = pkg_base_name/pkg_version, no comp_fam_ver
        # segment) -- unconfirmed against a real extracted tree yet since
        # qt6 hasn't been rebuilt/restaged with this fix.
        _LM_DIR="${OPT_DIR}/apps/qt6/6.8.3"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        _lm_load_qt6_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        export LD_LIBRARY_PATH="$_LM_DIR/lib:$LD_LIBRARY_PATH"
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        _lm_export_common QT6 "$_LM_DIR" lib
        echo "[local-modules.sh] qt6 -> $_LM_DIR"
        ;;

    vtk)
        source "${BASH_SOURCE[0]}" qt6
        _LM_DIR="$(_lm_pkgdir vtk 9.5.0)"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        _lm_load_qt6_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        # No LD_LIBRARY_PATH for VTK's own libs -- $ORIGIN-relative RUNPATH
        # throughout (confirmed in vtk-tar.spec's own comments). Qt6's
        # LD_LIBRARY_PATH, already set by the qt6 source above, is what
        # VTK's GUI variant actually needs.
        _lm_export_common VTK "$_LM_DIR" lib64
        echo "[local-modules.sh] vtk -> $_LM_DIR"
        ;;

    vtk-osmesa)
        _LM_DIR="$(_lm_pkgdir vtk-osmesa 9.5.0 "$_LM_MPI_TAG")"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        module load "$_LM_MPI"
        _lm_load_qt6_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        export LD_LIBRARY_PATH="$_LM_DIR/mesagl/lib:$_LM_DIR/llvm/lib:$LD_LIBRARY_PATH"
        _lm_export_common VTK_OSMESA "$_LM_DIR" lib64
        echo "[local-modules.sh] vtk-osmesa -> $_LM_DIR"
        ;;

    paraview)
        # TODO(2026-08-15): CHANGED -- ParaView no longer bundles Qt6/the
        # compiler runtime (see Paraview/prep_for_rpm.sh's
        # unbundle_shared_deps()), so this now needs the same qt6 source +
        # explicit compiler load VTK's case already does, rather than
        # relying on a private bundled copy.
        source "${BASH_SOURCE[0]}" qt6
        _LM_DIR="$(_lm_pkgdir paraview 6.1.1)"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        _lm_load_qt6_compiler
        export PATH="$_LM_DIR/bin:$PATH"
        # No LD_LIBRARY_PATH for ParaView's own libs -- $ORIGIN-relative
        # RUNPATH (clean_rpaths()). Qt6's LD_LIBRARY_PATH, already set by
        # the qt6 source above, is what the now-unbundled Qt6 core libs
        # need.
        export QT_QPA_FONTDIR="$_LM_QT_FONTDIR"
        _lm_export_common PARAVIEW "$_LM_DIR" lib
        echo "[local-modules.sh] paraview -> $_LM_DIR"
        ;;

    paraview-osmesa)
        # TODO(2026-08-15): CHANGED -- this variant never bundled Qt6
        # (headless), but did bundle the compiler runtime, which is now
        # also unbundled -- needs an explicit compiler load, same as
        # paraview above (but no qt6 source -- not needed for this
        # variant).
        _LM_DIR="$(_lm_pkgdir paraview-osmesa 6.1.1 "$_LM_MPI_TAG")"
        [[ -d "$_LM_DIR" ]] || echo "[local-modules.sh] WARNING: $_LM_DIR does not exist"
        module load "$_LM_MPI"
        _lm_load_qt6_compiler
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
        # MPI layer added 2026-08-11 -- see the _LM_MPI_TAG comment above
        # for why this is unconfirmed against a real extracted tree yet.
        #
        # _LM_DIR is deliberately computed AFTER the recursive qt6 source
        # below, not before -- `source "${BASH_SOURCE[0]}" qt6` runs this
        # same script recursively in this shell, and its own end-of-script
        # `unset _LM_APP _LM_HERE _LM_DIR` wipes out whatever this case
        # already assigned to the shared global _LM_DIR, since it's not
        # scoped to that inner invocation. Hit live 2026-08-19: `source
        # local-modules.sh visit` printed "visit -> " with _LM_DIR empty,
        # PATH left without VisIt's own bin/ at all. vtk/paraview avoid
        # this only because they already happen to compute their own
        # _LM_DIR after their recursive qt6 source call -- matching that
        # order here fixes it without touching the module-load ordering
        # above (still load()s VisIt's own RUNTIME_MODULES before sourcing
        # qt6, for the Lmod compiler-guard reason described above).
        module load "${_LM_VISIT_RUNTIME[@]}"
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
        # mesagl-tar.spec's modulefile comment: swr-preload is an explicit,
        # opt-in, process-scoped LD_PRELOAD wrapper, not something that
        # should apply to every process in the shell just because this
        # module is loaded. Mesa's own .so files find each other via
        # $ORIGIN-relative RPATH (prep_for_rpm.sh's clean_rpaths backfill).
        _lm_export_common MESAGL "$_LM_DIR" mesa/26.2.1/lib
        echo "[local-modules.sh] mesagl -> $_LM_DIR"
        echo "[local-modules.sh]   try: swr-preload <some GLX binary>"
        ;;

    *)
        echo "[local-modules.sh] Usage: source local-modules.sh <app>"
        echo "                   <app> one of: qt6 | vtk | vtk-osmesa | paraview | paraview-osmesa | visit | mesagl"
        unset _LM_APP _LM_HERE
        return 1 2>/dev/null || exit 1
        ;;
esac

unset _LM_APP _LM_HERE _LM_DIR
