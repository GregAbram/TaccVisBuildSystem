#!/bin/bash
# prep_for_rpm.sh — Package completed VTK install trees as RPM-ready
# Source tarballs.
#
# Unlike Paraview/Visit, VTK's install trees are already fully
# $ORIGIN-relocatable as built (checked 2026-07-10 via readelf against
# every ELF file in build/{system}/vtk-install and vtk-osmesa-install):
#   - vtk (GUI): 0/N files with no $ORIGIN entry, 0 /work-tainted entries.
#   - vtk-osmesa: same, except one intentional exception —
#     lib64/python3.12/site-packages/mpi4py/MPI...so, which has a
#     legitimate absolute RUNPATH to the site MPI install (not /work --
#     correct HPC practice, same as Paraview's own pvserver/pvdataserver,
#     left untouched by clean_rpaths' /work-only strip rule).
# So clean_rpaths() below is a defensive pass (protects against a future
# rebuild regressing this), not something known to be currently necessary.
#
# What DOES need handling, for vtk-osmesa specifically: libOSMesa.so is
# dlopen'd at runtime (not linked), provided by VisIt's own private
# Mesa/LLVM build (17.3.9/6.0.1 -- see VTK/NOTES.md and
# stage.sh's own "install/<system>/visit-mesa/" staging, same source).
# Bundled directly into the vtk-osmesa tarball's own lib/mesagl,lib/llvm
# so the RPM package is self-contained rather than depending on VisIt
# being separately installed.
#
# vtk (GUI) needs the promoted Qt6 at runtime (no RPATH pointing at it,
# relies entirely on LD_LIBRARY_PATH -- confirmed via the same readelf
# check: unlike Paraview, VTK's own Qt-linked libs have no absolute RPATH
# leak at all, meaning they never had one to leak, meaning LD_LIBRARY_PATH
# is the *only* mechanism, not just a redundant safety net). Handled by
# vtk-tar.spec's modulefile load()ing the qt6 module, not by bundling —
# qt6 is already its own separately-packaged shared dependency.
#
# Usage: bash prep_for_rpm.sh [vtk|vtk-osmesa|all]
#        SYSTEM=<name> bash prep_for_rpm.sh ...
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
STAGE_ROOT="$HERE/rpm-stage"
OUTDIR="$HERE/rpm-tarballs"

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

# clean_rpaths DIR — same as Paraview/prep_for_rpm.sh's, ported verbatim.
clean_rpaths() {
    local dir="$1" f rp newrp kept reldir depth up i bundle_sonames needs_bundle needed
    # All sonames actually present in the bundle -- used below to skip the
    # $ORIGIN backfill on files that have no same-bundle dependency at all.
    bundle_sonames=$(find "$dir" -name '*.so*' -printf '%f\n' 2>/dev/null | sort -u)

    find "$dir" -type f \( -perm -u+x -o -name '*.so*' \) 2>/dev/null | while read -r f; do
        rp=$(patchelf --print-rpath "$f" 2>/dev/null) || continue

        if [[ "$rp" == *"/work"* ]]; then
            rp=$(echo "$rp" | tr ':' '\n' | { grep -v '^/work' || true; } | paste -sd: -)
            echo "    stripped /work entry: ${f#$dir/}"
            patchelf --set-rpath "$rp" "$f" 2>/dev/null || \
                echo "    WARNING: could not set rpath on $f"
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
                newrp="\$ORIGIN:\$ORIGIN/${up}lib64"
                [[ -n "$kept" ]] && newrp="$newrp:$kept"
                echo "    backfilled \$ORIGIN (had no \$ORIGIN entry): ${f#$dir/}"
                patchelf --set-rpath "$newrp" "$f" 2>/dev/null || \
                    echo "    WARNING: could not set rpath on $f"
            fi
        fi
    done
}

# package NAME SRCDIR SENTINEL — stage, clean, tar
package() {
    local name="$1" srcdir="$2" sentinel="$3"
    if [[ ! -e "$sentinel" ]]; then
        echo "[prep_for_rpm] SKIP $name — not built yet ($sentinel not found)"
        return
    fi
    echo "[prep_for_rpm] === $name ==="
    local stage="$STAGE_ROOT/$name"
    rm -rf "$stage"

    echo "  staging $srcdir -> $stage"
    cp -a "$srcdir" "$stage"

    if [[ "$name" == "vtk-osmesa-install" ]]; then
        # Tags VisIt's own private third_party/{mesagl,llvm} build dir --
        # must match whatever compiler VisIt itself was actually built
        # with on each system (visit.bld's own PYTHON_BIN_ARCH), not
        # Qt6/ParaView/VTK's compiler. Was uniformly gcc-13.2 (+
        # aarch64_gcc-13.2 on vista) -- stampede3 changed to gcc-16.1
        # (2026-08-15, see Visit/stampede3/visit.bld); ls6 changed from
        # gcc-9.4 to gcc-13.2 the same day, so the old fallback value here
        # was actually already wrong for ls6 before that fix and only
        # happens to be right now by coincidence.
        case "$SYSTEM" in
            vista)      MESA_ARCH="linux-aarch64_gcc-13.2" ;;
            stampede3)  MESA_ARCH="linux-x86_64_gcc-16.1" ;;
            *)          MESA_ARCH="linux-x86_64_gcc-13.2" ;;
        esac
        MESA_SRC="$HERE/../Visit/build/$SYSTEM/third_party/mesagl/17.3.9/$MESA_ARCH"
        LLVM_SRC="$HERE/../Visit/build/$SYSTEM/third_party/llvm/6.0.1/$MESA_ARCH"
        if [[ -d "$MESA_SRC" && -d "$LLVM_SRC" ]]; then
            echo "  bundling VisIt's private Mesa/LLVM (libOSMesa.so provider, dlopen'd at runtime)"
            mkdir -p "$stage/mesagl" "$stage/llvm"
            cp -a "$MESA_SRC/." "$stage/mesagl/"
            cp -a "$LLVM_SRC/." "$stage/llvm/"
        else
            echo "  WARNING: VisIt's Mesa/LLVM not found at $MESA_SRC / $LLVM_SRC"
            echo "           vtk-osmesa's OSMesa-dependent rendering will not work at runtime"
        fi
    fi

    echo "  stripping vestigial /work RPATH entries + backfilling \$ORIGIN (defensive)..."
    clean_rpaths "$stage"

    local out="$OUTDIR/${name}-${SYSTEM}.tar.gz"
    echo "  tarring -> $out"
    tar -C "$STAGE_ROOT" -czf "$out" "$name"

    rm -rf "$stage"
    echo "  done: $out ($(du -h "$out" | cut -f1))"
}

TARGETS="${1:-all}"

if [[ "$TARGETS" == "vtk" || "$TARGETS" == "all" ]]; then
    package "vtk-install" "$B/vtk-install" "$B/vtk-install/bin/vtkpython"
fi
if [[ "$TARGETS" == "vtk-osmesa" || "$TARGETS" == "all" ]]; then
    package "vtk-osmesa-install" "$B/vtk-osmesa-install" "$B/vtk-osmesa-install/bin/vtkpython"
fi

echo ""
echo "[prep_for_rpm] Output tarballs in: $OUTDIR"
ls -la "$OUTDIR"/*"-${SYSTEM}.tar.gz" 2>/dev/null || true
echo ""
echo "Drop these into your RPM build environment's SOURCES/ dir, renamed to"
echo "whatever the corresponding .spec's Source0 tag expects."
