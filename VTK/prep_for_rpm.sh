#!/bin/bash
# prep_for_rpm.sh — Package completed VTK install trees as RPM-ready
# Source tarballs.
#
# Unlike Paraview/Visit, VTK's install tree is already fully
# $ORIGIN-relocatable as built (checked 2026-07-10 via readelf: 0 files
# with no $ORIGIN entry, 0 /work-tainted entries). So clean_rpaths() below
# is a defensive pass (protects against a future rebuild regressing this),
# not something known to be currently necessary.
#
# What DOES need handling (2026-09-25 redesign -- single serial package,
# no separate vtk-osmesa; see NOTES.md): VTK always builds its OSMesa
# render window, but libOSMesa itself is dlopen'd at runtime
# (vtkOSOpenGLRenderWindow.cxx: dlopen("libOSMesa.so.8") by bare name from
# libvtkRenderingOpenGL2, whose DT_RPATH is $ORIGIN). So we bundle VisIt's
# private Mesa 17.3.9 build's libOSMesa into lib64/ where that RPATH finds
# it -- no LD_LIBRARY_PATH needed. Only two files are needed: libOSMesa has
# LLVM statically linked; its sole non-system NEEDED is libglapi.so.0.
#   - libOSMesa.so.8* -> lib64/
#   - libglapi.so.0*  -> lib64/osmesa/ (private, NOT lib64/: system Mesa's
#     libGLX_mesa also NEEDs libglapi.so.0 and could otherwise pick up this
#     old Mesa 17 copy through VTK's $ORIGIN RPATH chain on X/GLX nodes)
#   - libOSMesa gets DT_RPATH (not RUNPATH) = $ORIGIN/osmesa: RUNPATH is
#     searched *after* LD_LIBRARY_PATH, and the python/3.12.11 module puts
#     /usr/lib64 on LD_LIBRARY_PATH, which made libOSMesa pick up the
#     system libglapi instead (confirmed 2026-09-25 on ls6 via LD_DEBUG).
# Never bundle Mesa's libGL/libGLU/libswr* -- they'd shadow the vendor
# libGL on GPU nodes.
#
# vtk needs the promoted Qt6 at runtime (no RPATH pointing at it, relies
# on LD_LIBRARY_PATH). Handled by vtk-tar.spec's modulefile
# depends_on("qt6"), not by bundling -- qt6 is its own package.
#
# Usage: bash prep_for_rpm.sh [vtk|all]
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

    if [[ "$name" == "vtk-install" ]]; then
        # VisIt's own private third_party/mesagl build dir -- tagged with
        # whatever compiler VisIt itself was built with (visit.bld's
        # PYTHON_BIN_ARCH), not VTK's. ls6's VisIt is intel/24.1, whose gcc
        # backend is 13.2 -> gcc-13.2 tag.
        case "$SYSTEM" in
            vista)      MESA_ARCH="linux-aarch64_gcc-13.2" ;;
            stampede3)  MESA_ARCH="linux-x86_64_gcc-16.1" ;;
            *)          MESA_ARCH="linux-x86_64_gcc-13.2" ;;
        esac
        MESA_LIB="$HERE/../Visit/build/$SYSTEM/third_party/mesagl/17.3.9/$MESA_ARCH/lib"
        if [[ ! -e "$MESA_LIB/libOSMesa.so.8" || ! -e "$MESA_LIB/libglapi.so.0" ]]; then
            echo "  ERROR: libOSMesa.so.8/libglapi.so.0 not found in $MESA_LIB"
            echo "         Build VisIt first (its build_visit produces this Mesa)."
            exit 1
        fi
        echo "  bundling libOSMesa (lib64/) + libglapi (lib64/osmesa/) from $MESA_LIB"
        mkdir -p "$stage/lib64/osmesa"
        cp -a "$MESA_LIB"/libOSMesa.so.8* "$stage/lib64/"
        cp -a "$MESA_LIB"/libglapi.so.0* "$stage/lib64/osmesa/"
        local osm; osm="$(readlink -f "$stage/lib64/libOSMesa.so.8")"
        patchelf --force-rpath --set-rpath '$ORIGIN/osmesa' "$osm"
        [[ "$(patchelf --print-rpath "$osm")" == '$ORIGIN/osmesa' ]] || {
            echo "  ERROR: could not set RPATH on $osm"; exit 1; }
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
echo ""
echo "[prep_for_rpm] Output tarballs in: $OUTDIR"
ls -la "$OUTDIR"/*"-${SYSTEM}.tar.gz" 2>/dev/null || true
echo ""
echo "Drop these into your RPM build environment's SOURCES/ dir, renamed to"
echo "whatever the corresponding .spec's Source0 tag expects."
