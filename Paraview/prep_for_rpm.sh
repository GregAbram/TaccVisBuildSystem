#!/bin/bash
# prep_for_rpm.sh — Package completed TPBS install trees as RPM-ready Source tarballs
#
# Produces relocatable tarballs of qt6, paraview-install, and paraview-osmesa-install
# for whichever targets have finished building on this system. See
# RPM-PACKAGING-NOTES.md for the relocatability findings this relies on.
#
# What this does, per target:
#   1. Copies the completed install tree to a scratch staging dir under this repo
#      (never mutates the live build/{system}/ tree; avoids /tmp since these installs
#      can be several GB and /tmp is often small/tmpfs on login nodes).
#   2. Strips vestigial absolute RUNPATH/RPATH entries pointing at this build tree
#      (e.g. .../build/{system}/qt6/lib, left over from linking against Qt before it
#      got bundled) via patchelf. Only strips entries containing "/work", so
#      legitimate absolute RUNPATH entries — e.g. paraview-osmesa's MPI dependency
#      under /opt/apps/... — are left alone.
#   3. ParaView installs only: adds the superbuild's own python3.12 executable
#      (plus the stdlib modules its install step leaves out), then converts every
#      RUNPATH to RPATH so the bundled libs win over LD_LIBRARY_PATH -- see
#      RPM-PACKAGING-NOTES.md, "Bundled python3 and RPATH".
#   4. Tars the cleaned copy into rpm-tarballs/{name}-{system}.tar.gz
#
# Output tarballs are what you'd drop into an RPM build environment's SOURCES/ dir —
# rename to match whatever a given .spec's Source: tag expects.
#
# Usage: bash prep_for_rpm.sh [qt6|paraview|paraview-osmesa|all]
#        SYSTEM=<name> bash prep_for_rpm.sh ...
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$HERE"
BUILD="$TREE/build"
STAGE_ROOT="$TREE/rpm-stage"
OUTDIR="$TREE/rpm-tarballs"

# ── Detect system ────────────────────────────────────────────────────────────
if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
    else echo "ERROR: could not detect TACC system from hostname '$HN'; set SYSTEM=<name>"; exit 1
    fi
fi
B="$BUILD/$SYSTEM"
echo "[prep_for_rpm] system: $SYSTEM"
echo "[prep_for_rpm] build dir: $B"

# Auto-add the promoted tools/ patchelf build to PATH if present — cross-
# project need (every project's prep_for_rpm.sh uses it), not Paraview-
# specific, so it lives in ../tools/, not here. See ../tools/setup_deps.sh.
TOOLS_BIN="$HERE/../tools/build/$SYSTEM/bin"
[[ -d "$TOOLS_BIN" ]] && export PATH="$TOOLS_BIN:$PATH"

command -v patchelf >/dev/null 2>&1 || {
    echo "ERROR: patchelf not found in PATH."
    echo "  Build one: cd \$TaccVisBuildSystem/tools && bash setup_deps.sh"
    echo "  or use the system patchelf if one is available on $SYSTEM."
    exit 1
}

mkdir -p "$OUTDIR" "$STAGE_ROOT"

# Absolute RPATH/RUNPATH entries clean_rpaths() strips. Always: build-tree
# paths -- /work (the repo's usual home) and wherever this checkout really
# lives (/admin/build/... on vista, which the old /work-only match missed,
# leaking build-tree entries into the RPMs). On vista also the site MPI's
# lib dir (2026-09-30): VisIt/paraview-osmesa there link the gcc14 tree's
# CUDA openmpi/5.0.5 but install into gcc14/openmpi5, reachable from both
# the plain and the CUDA openmpi/5.0.5 -- stripping it lets the loaded
# module's LD_LIBRARY_PATH pick libmpi, instead of a DT_RPATH entry forcing
# the CUDA copy in next to the plain one. Only ever shortens the entry, so
# no patchelf growth/alignment risk. Other systems keep their MPI entry
# (verified that way on ls6).
REPO_ROOT="$(realpath "$HERE/..")"
BUILD_TREE_RE="^/work|^${REPO_ROOT}(/|\$)"
STRIP_RPATH_RE="$BUILD_TREE_RE"
[[ "$SYSTEM" == "vista" ]] && STRIP_RPATH_RE="${STRIP_RPATH_RE}|^/opt/apps/[^/]+(/cuda[0-9]+)?/openmpi/"
echo "[prep_for_rpm] stripping RPATH entries matching: $STRIP_RPATH_RE"

# clean_rpaths DIR — strip any RUNPATH/RPATH entry containing "/work" from every
# ELF file under DIR (leaving other absolute entries, e.g. site MPI, untouched),
# then backfill a $ORIGIN-relative path to DIR/lib on any file left with no
# $ORIGIN entry at all. The backfill matters because fixup_bundle.unix.py only
# rewrites entries that were already absolute-and-under-the-build-tree — a
# handful of bundled libraries end up with NO rpath at all (confirmed via an
# actual relocation test: paraview-install's libnetcdf/libbz2/libszip/liblzma
# chain, which — since RUNPATH isn't transitive — silently broke every binary
# depending on it, including paraview/pvpython/pvbatch/pvserver themselves, the
# moment LD_LIBRARY_PATH wasn't set. Confirmed fixed the same way for VisIt's
# libvisitcommon/bundled-python/bundled-Qt6Core, though VisIt has no packaging
# script yet to carry the fix — see Visit/RPM-PACKAGING-NOTES.md).
# is_misaligned FILE -- true if eu-elflint flags a LOAD segment alignment
# problem. Deliberately captures eu-elflint's output into a variable and
# pattern-matches in bash instead of piping to `grep -q` -- ported from
# Visit/prep_for_rpm.sh, where the piped form was observed to intermittently
# miss a real match when called from inside clean_rpaths' find/while loop
# (confirmed 2026-08-10).
is_misaligned() {
    local out
    out="$(eu-elflint --gnu-ld "$1" 2>&1)"
    [[ "$out" == *'not module of alignment'* ]]
}

# set_rpath_verified FILE RPATH -- same job as `patchelf --set-rpath FILE
# RPATH`, but patchelf 0.18.0 (the promoted tools/ build, needed on ls6
# because the *system* patchelf segfaults on huge ELFs like pvserver) has
# its own bug: when a file has NO existing RPATH/RUNPATH tag at all, adding
# one forces it to insert a new PT_LOAD segment, and it gets that segment's
# alignment wrong -- producing the exact "ELF load command address/offset
# not properly aligned" loader error. Confirmed 2026-08-14 against
# ParaView's own bundled libxcb-cursor.so.0/libxcb-image.so.0 on ls6 (same
# bug class Visit hit on ls6 -- ported from Visit/prep_for_rpm.sh, adapted
# to use $srcdir/$dir -- both in scope here via clean_rpaths' own locals,
# thanks to bash's dynamic scoping -- as the pristine-copy source, instead
# of Visit's QT6_LIBDIR/QT6_DEPSDIR/SRCDIR three-way fallback, since
# Paraview's package() always has exactly one untouched srcdir to retry
# from). So: patch, verify with eu-elflint, and if broken, redo that one
# file from a pristine copy using the system patchelf instead.
set_rpath_verified() {
    local f="$1" rp="$2" pristine
    patchelf --set-rpath "$rp" "$f" 2>/dev/null || {
        echo "    WARNING: could not set rpath on $f"
        return 0
    }

    command -v eu-elflint >/dev/null 2>&1 || return 0
    is_misaligned "$f" || return 0

    echo "    WARNING: promoted patchelf corrupted ELF alignment on ${f#$dir/} -- retrying with system patchelf"
    pristine="$srcdir/${f#$dir/}"
    if [[ ! -f "$pristine" ]]; then
        echo "    ERROR: could not find a pristine source copy of $f to retry ($pristine) -- left possibly broken"
        return 0
    fi
    if [[ ! -x /usr/bin/patchelf ]]; then
        echo "    ERROR: /usr/bin/patchelf not found -- left possibly broken"
        return 0
    fi

    cp -a "$pristine" "$f"
    /usr/bin/patchelf --set-rpath "$rp" "$f" 2>/dev/null || {
        echo "    ERROR: system patchelf failed to set rpath on $f -- left possibly broken"
        return 0
    }
    if is_misaligned "$f"; then
        echo "    ERROR: system patchelf also corrupted $f -- left possibly broken"
    else
        echo "    fixed via system patchelf (/usr/bin/patchelf): ${f#$dir/}"
    fi
}

clean_rpaths() {
    local dir="$1" srcdir="$2" f rp newrp kept reldir depth up i bundle_sonames needs_bundle needed
    # All sonames actually present in the bundle -- used below to skip the
    # $ORIGIN backfill on files that have no same-bundle dependency at all.
    bundle_sonames=$(find "$dir" -name '*.so*' -printf '%f\n' 2>/dev/null | sort -u)

    find "$dir" -type f \( -perm -u+x -o -name '*.so*' \) 2>/dev/null | while read -r f; do
        rp=$(patchelf --print-rpath "$f" 2>/dev/null) || continue

        if tr ':' '\n' <<<"$rp" | grep -qE "$STRIP_RPATH_RE"; then
            local had_build=0 bl
            tr ':' '\n' <<<"$rp" | grep -qE "$BUILD_TREE_RE" && had_build=1
            rp=$(tr ':' '\n' <<<"$rp" | { grep -vE "$STRIP_RPATH_RE" || true; } | paste -sd: -)
            # A build-tree entry may have been this file's only route to the
            # bundle's own lib/ (mpi4py's MPI.so had just $ORIGIN = its own
            # dir, and found libvtkCommonCore etc. only via the absolute
            # build-tree install/lib -- i.e. the RPM silently depended on
            # the build tree still existing). Replace it with the
            # $ORIGIN-relative path to lib/ -- always shorter than the
            # absolute entry it replaces, so still an in-place edit.
            if [[ "$had_build" -eq 1 ]]; then
                reldir="${f%/*}"; reldir="${reldir#$dir}"; reldir="${reldir#/}"
                up=""
                if [[ -n "$reldir" ]]; then
                    depth=$(awk -F/ '{print NF}' <<<"$reldir")
                    for ((i = 0; i < depth; i++)); do up="../$up"; done
                fi
                bl="\$ORIGIN/${up}lib"
                case ":$rp:" in *":$bl:"*) ;; *) rp="${rp:+$rp:}$bl" ;; esac
            fi
            echo "    stripped build-tree/MPI entry: ${f#$dir/} -> [$rp]"
            set_rpath_verified "$f" "$rp"
        fi

        if [[ "$rp" != *'$ORIGIN'* ]]; then
            # Only backfill $ORIGIN if this file actually NEEDs something
            # that lives in the bundle -- unconditionally backfilling into
            # every ELF, including passthrough files with no bundled
            # dependencies of their own (e.g. system-extracted libxkbcommon.so),
            # can corrupt files that use a large (e.g. 2MB) LOAD segment
            # alignment: patchelf/chrpath growing the file to fit a longer
            # RPATH string sometimes miscomputes the new segment's placement,
            # producing "ELF load command address/offset not properly
            # aligned" at load time -- confirmed 2026-08-04 against a real
            # ls6 VisIt build (12 bundled XCB/xkb/ICU libs corrupted by a
            # backfill none of them needed in the first place).
            needs_bundle=0
            while IFS= read -r needed; do
                [[ -z "$needed" ]] && continue
                if grep -qxF "$needed" <<<"$bundle_sonames"; then
                    needs_bundle=1
                    break
                fi
            done < <(patchelf --print-needed "$f" 2>/dev/null)

            if [[ "$needs_bundle" -eq 0 ]]; then
                echo "    skipped \$ORIGIN backfill (no same-bundle NEEDED entries): ${f#$dir/}"
            else
                reldir="${f%/*}"
                reldir="${reldir#$dir/}"
                depth=$(echo "$reldir" | awk -F/ '{print NF}')
                up=""
                for ((i = 0; i < depth; i++)); do up="../$up"; done
                kept="$rp"
                newrp="\$ORIGIN:\$ORIGIN/${up}lib"
                [[ -n "$kept" ]] && newrp="$newrp:$kept"
                echo "    backfilled \$ORIGIN (had no \$ORIGIN entry): ${f#$dir/}"
                set_rpath_verified "$f" "$newrp"
            fi
        fi
    done
}

# unbundle_shared_deps DIR — delete files that fixup_bundle.unix.py swept
# into DIR/lib purely because they were resolved from outside /lib,
# /usr/lib, /usr/local/lib (its own bundling rule -- see
# RPM-PACKAGING-NOTES.md) but that are now meant to come from elsewhere at
# runtime instead of being physically bundled:
#   - Qt6's own core libs (libQt6*.so*) -- from the qt6 module now
#     (load("qt6") in the modulefile), not a private copy. Does NOT touch
#     plugins/ (platforms/libqxcb.so, imageformats/, etc.) -- those are
#     genuinely compiled by *this* Qt6 build with a proper $ORIGIN RPATH
#     already (confirmed via patchelf --print-rpath, unlike the raw
#     rpm2cpio xcb-util files below), and ParaView's own qt.conf expects
#     them alongside its binary -- safe and correct to keep bundling.
#   - xcb-util/xkbcommon-x11 raw .so files -- from a real system package
#     now (Requires: in the spec), not a private rpm2cpio-extracted copy.
#     These started with zero RPATH and were the actual trigger for the
#     patchelf $ORIGIN-backfill alignment-corruption bug debugged
#     extensively this session (2026-08) on ls6's VisIt/Qt6 bundles --
#     not bundling them at all removes that failure mode here too, same
#     as the fix already applied to Qt6/prep_for_rpm.sh.
#   - compiler runtime (libstdc++/libgcc_s/libssp) -- from the compiler
#     module now (load(), matching VTK's own already-correct pattern),
#     not a private copy tied to whatever gcc paraview happened to
#     compile with.
# Safe because of standard ELF loader behavior: the binaries that needed
# these keep whatever $ORIGIN-relative RPATH clean_rpaths() below leaves
# on them (pointing at lib/, where these files used to be) -- when the
# loader doesn't find a NEEDED soname there, it just continues past that
# RPATH entry to LD_LIBRARY_PATH (populated by load("qt6")/the compiler
# module) rather than failing outright.
unbundle_shared_deps() {
    local libdir="$1/lib"
    [[ -d "$libdir" ]] || return 0
    echo "  un-bundling Qt6 core libs + xcb-util/xkbcommon-x11 + compiler runtime (now Requires:/load(), not physically copied)"
    rm -f "$libdir"/libQt6*.so*
    rm -f "$libdir"/libxcb-cursor.so* "$libdir"/libxcb-icccm.so* \
          "$libdir"/libxcb-image.so* "$libdir"/libxcb-keysyms.so* \
          "$libdir"/libxcb-render-util.so* \
          "$libdir"/libxkbcommon.so* "$libdir"/libxkbcommon-x11.so*
    rm -f "$libdir"/libstdc++.so* "$libdir"/libgcc_s.so* "$libdir"/libssp.so*
}

# unbundle_mpi_stack DIR -- paraview-osmesa on vista only (2026-09-30):
# fixup_bundle swept the whole openmpi/5.0.5 stack it linked (libmpi,
# libopen-pal, libpmix, hwloc, libevent) plus UCX 1.20/UCC into lib/.
# Nothing loads them -- the executables' RUNPATH lets the openmpi module's
# LD_LIBRARY_PATH win (checked with LD_DEBUG for pvbatch/pvpython/pvserver)
# -- but a second MPI in lib/ is a trap. Outside the stack itself, only
# libmpi (78 files) and UCX (adios2_core) are NEEDed, and the openmpi
# module (depends_on ucx) supplies both. Not paraview-install: it has no
# MPI module and its adios2 needs the bundled UCX.
#
# stampede3 too (2026-10-24): fixup_bundle only excludes libmpi when the
# superbuild built MPI itself, so with USE_SYSTEM_mpi it copies Intel MPI's
# libmpi/libmpicxx into lib/ (the 2026-10-23 gcc13 RPMs shipped impi 2021.9's).
# The absolute /opt/intel/oneapi/mpi/2021.11/lib RPATH entry, which comes
# before $ORIGIN, already resolves libmpi to the system copy the modulefile's
# impi/21.11 matches; the bundled one is just a second MPI waiting to be
# picked up.
#
# ls6 too (2026-10-26): same story with impi 2021.12 (the July build shipped
# its libmpi/libmpicxx), and there it is actually picked up: pvserver/
# pvpython carry DT_RPATH $ORIGIN/../lib with no MPI entry, which the loader
# searches before the impi/21.12 module's LD_LIBRARY_PATH.
unbundle_mpi_stack() {
    local libdir="$1/lib"
    [[ -d "$libdir" ]] || return 0
    echo "  un-bundling the MPI stack (libmpi[cxx|fort]/open-pal/pmix/hwloc/libevent/UCX/UCC -- from the MPI module)"
    rm -f "$libdir"/libmpi.so* "$libdir"/libmpicxx.so* "$libdir"/libmpifort.so* \
          "$libdir"/libopen-pal.so* "$libdir"/libpmix.so* \
          "$libdir"/libhwloc.so* "$libdir"/libevent_core*.so* "$libdir"/libevent_pthreads*.so* \
          "$libdir"/libucc.so* "$libdir"/libucm.so* "$libdir"/libucp.so* \
          "$libdir"/libucs.so* "$libdir"/libuct.so*
}

# add_bundled_python DIR SBINSTALL -- give the install a real python3. The
# superbuild compiles CPython (3.12.7) and builds numpy/scipy/... with it, but
# its bundling step ships only pvpython & co plus libpython and a pruned stdlib;
# the interpreter itself stays behind in the superbuild's staging prefix
# (SBINSTALL = <variant>/paraview-build/install). Copy it into bin/ with a
# python3 symlink, so loading the paraview module provides a python3 that
# matches pvpython exactly (`python3 -m venv --system-site-packages` then gives
# trame & co a venv for `pvpython --venv`). Its absolute staging RPATH is a
# build-tree entry, so clean_rpaths() turns it into $ORIGIN/../lib.
#
# Also copies back top-level stdlib entries the bundling's hardcoded module
# list omits (the same list that dropped vista's aarch64 _sysconfigdata, see
# patch-sysconfigdata-aarch64.sh). On stampede3 6.1.1 that was tomllib,
# graphlib, zipimport, _pydatetime, _pylong and config-3.12-*: pvpython never
# noticed, but pip needs tomllib, so `python3 -m venv` failed in ensurepip.
add_bundled_python() {
    local dir="$1" sb="$2" py e added=""
    py=$(ls "$sb"/bin/python3.[0-9]* 2>/dev/null | grep -E '/python3\.[0-9]+$' | head -1 || true)
    if [[ -z "$py" ]]; then
        echo "  WARNING: no python3.N under $sb/bin -- install ships without python3"
        return 0
    fi
    local pyver="${py##*/}"
    echo "  adding bin/$pyver (+ python3 symlink) from the superbuild staging prefix"
    cp -p "$py" "$dir/bin/$pyver"
    ln -sfn "$pyver" "$dir/bin/python3"

    local sblib="$sb/lib/$pyver" lib="$dir/lib/$pyver"
    [[ -d "$sblib" && -d "$lib" ]] || return 0
    for e in "$sblib"/*; do
        e="${e##*/}"
        [[ "$e" == "__pycache__" || "$e" == "site-packages" || -e "$lib/$e" ]] && continue
        cp -a "$sblib/$e" "$lib/"
        added+=" $e"
    done
    if [[ -n "$added" ]]; then
        echo "  restored stdlib entries missing from the bundle:$added"
    fi
}

# runpath_to_rpath DIR -- rewrite every DT_RUNPATH under DIR as DT_RPATH with
# the same value. The loader searches LD_LIBRARY_PATH *before* RUNPATH but
# *after* RPATH, so with RUNPATH any module that puts its own libpython3.12 /
# libtbb on LD_LIBRARY_PATH (python/3.12.11, the Intel compilers) silently
# replaces the bundled copies -- seen on stampede3 2026-10-23: pvpython
# reported 3.12.11 and loaded the python module's libtbb. Must cover every
# ELF: a file with RUNPATH makes the loader ignore the executable's RPATH for
# that file's own dependencies. Same string, so no file growth / alignment
# risk. Libs the bundle doesn't ship (Qt6, compiler runtime, vista's MPI)
# aren't in lib/, so the loader still falls through to LD_LIBRARY_PATH for
# those. Absolute MPI entries stay, and now win over LD_LIBRARY_PATH too --
# they're the same MPI the modulefile depends_on.
runpath_to_rpath() {
    local dir="$1" f rp n=0 left
    echo "  converting RUNPATH -> RPATH..."
    while IFS= read -r -d '' f; do
        [[ "$(head -c4 "$f" 2>/dev/null | tr -d '\0')" == $'\x7fELF' ]] || continue
        rp=$(readelf -d "$f" 2>/dev/null | sed -n 's/.*(RUNPATH).*\[\(.*\)\]/\1/p')
        [[ -n "$rp" ]] || continue
        if patchelf --force-rpath --set-rpath "$rp" "$f" 2>/dev/null; then
            n=$((n + 1))
        else
            echo "    WARNING: could not convert RUNPATH on ${f#$dir/}"
        fi
    done < <(find "$dir" -type f -print0)
    left=$(find "$dir" -type f -exec readelf -d {} + 2>/dev/null | grep -c '(RUNPATH)' || true)
    echo "    converted $n files; RUNPATH left: $left"
}

# package NAME SRCDIR SENTINEL [SBINSTALL] — stage, clean, tar. SBINSTALL (the
# superbuild's staging prefix) marks a ParaView install: add python3, RPATH.
package() {
    local name="$1" srcdir="$2" sentinel="$3" sbinstall="${4:-}"
    if [[ ! -e "$sentinel" ]]; then
        echo "[prep_for_rpm] SKIP $name — not built yet ($sentinel not found)"
        return
    fi
    echo "[prep_for_rpm] === $name ==="
    local stage="$STAGE_ROOT/$name"
    rm -rf "$stage"

    echo "  staging $srcdir -> $stage"
    cp -a "$srcdir" "$stage"

    [[ -n "$sbinstall" ]] && add_bundled_python "$stage" "$sbinstall"
    unbundle_shared_deps "$stage"
    [[ ( "$SYSTEM" == "vista" || "$SYSTEM" == "stampede3" || "$SYSTEM" == "ls6" ) && "$name" == "paraview-osmesa-install" ]] && unbundle_mpi_stack "$stage"

    echo "  stripping vestigial /work RPATH entries..."
    clean_rpaths "$stage" "$srcdir"
    [[ -n "$sbinstall" ]] && runpath_to_rpath "$stage"

    local out="$OUTDIR/${name}-${SYSTEM}.tar.gz"
    echo "  tarring -> $out"
    tar -C "$STAGE_ROOT" -czf "$out" "$name"

    rm -rf "$stage"
    echo "  done: $out ($(du -h "$out" | cut -f1))"
}

TARGETS="${1:-all}"

# Superbuild build dir per variant, as each system's pv.bld/pvo.bld sets
# BLDDIR: vista's are paraview_build / paraview-osmesa_build, everyone
# else's paraview-build. add_bundled_python() reads <BLDDIR>/install.
case "$SYSTEM" in
    vista) PV_SBDIR="paraview_build";  PVO_SBDIR="paraview-osmesa_build" ;;
    *)     PV_SBDIR="paraview-build";  PVO_SBDIR="paraview-build" ;;
esac

if [[ "$TARGETS" == "qt6" || "$TARGETS" == "all" ]]; then
    package "qt6" "$B/qt6" "$B/qt6/lib/cmake/Qt6/Qt6Config.cmake"
fi
if [[ "$TARGETS" == "paraview" || "$TARGETS" == "all" ]]; then
    package "paraview-install" "$B/paraview-install" "$B/paraview-install/bin/paraview" \
        "$B/paraview/$PV_SBDIR/install"
fi
if [[ "$TARGETS" == "paraview-osmesa" || "$TARGETS" == "all" ]]; then
    package "paraview-osmesa-install" "$B/paraview-osmesa-install" "$B/paraview-osmesa-install/bin/pvserver" \
        "$B/paraview-osmesa/$PVO_SBDIR/install"
fi

echo ""
echo "[prep_for_rpm] Output tarballs in: $OUTDIR"
ls -la "$OUTDIR"/*"-${SYSTEM}.tar.gz" 2>/dev/null || true
echo ""
echo "Drop these into your RPM build environment's SOURCES/ dir, renamed to match"
echo "whatever the corresponding .spec's Source: tag expects."
