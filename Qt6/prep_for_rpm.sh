#!/bin/bash
# prep_for_rpm.sh — Package a completed Qt6 install tree as an RPM-ready
# Source tarball.
#
# Unlike Paraview/Visit's own install trees, Qt6's core install is already
# fully $ORIGIN-relocatable (checked 2026-07-10 via readelf against every
# ELF file in build/{system}/qt6 -- 0 files with no RUNPATH, all
# $ORIGIN-relative, no /work-tainted absolute entries). What this script
# actually needs to handle:
#
#   1. Bundle in the rpm2cpio-extracted xcb-util/xkbcommon-x11 deps
#      (sources/$system/deps/usr/lib64 -- libxcb-cursor, -icccm, -image,
#      -keysyms, -render-util, needed by Qt6's own xcb platform plugin but
#      never copied into qt6/ itself, see modules/qt6.sh). Merged directly
#      into the staged qt6/lib/, matching how ParaView bundles the exact
#      same libraries into its own lib/ rather than relying on a
#      LD_LIBRARY_PATH addition (see Paraview/RPM-PACKAGING-NOTES.md).
#   2. Defensive clean_rpaths() pass over those newly-bundled libs (they're
#      raw RPM-extracted .so files, not verified $ORIGIN-clean the way the
#      rest of qt6/ is).
#
# NOT handled here — must happen in qt6-tar.spec's %install instead, since
# it needs the true final install path (%{INSTALL_DIR}), which isn't known
# yet at prep time:
#   - Rewriting the .pc/.prl/bootstrap-cmake absolute-path leaks (what
#     Qt6/relocate.sh does for the whole-repo-relocation case -- that
#     script assumes the standard Qt6/build/$system/qt6 repo layout at the
#     target, which an arbitrary RPM %{INSTALL_DIR} doesn't have, so it
#     can't be reused directly here. qt6-tar.spec does its own equivalent
#     fix inline instead.)
#
# Usage: bash prep_for_rpm.sh
#        SYSTEM=<name> bash prep_for_rpm.sh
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
                newrp="\$ORIGIN:\$ORIGIN/${up}lib"
                [[ -n "$kept" ]] && newrp="$newrp:$kept"
                echo "    backfilled \$ORIGIN (had no \$ORIGIN entry): ${f#$dir/}"
                patchelf --set-rpath "$newrp" "$f" 2>/dev/null || \
                    echo "    WARNING: could not set rpath on $f"
            fi
        fi
    done
}

SRCDIR="$B/qt6"
SENTINEL="$SRCDIR/lib/cmake/Qt6/Qt6Config.cmake"
if [[ ! -e "$SENTINEL" ]]; then
    echo "[prep_for_rpm] SKIP qt6 — not built yet ($SENTINEL not found)"
    exit 0
fi

echo "[prep_for_rpm] === qt6 ==="
STAGE="$STAGE_ROOT/qt6"
rm -rf "$STAGE"

echo "  staging $SRCDIR -> $STAGE"
cp -a "$SRCDIR" "$STAGE"

DEPSDIR="$HERE/sources/$SYSTEM/deps/usr/lib64"
if [[ -d "$DEPSDIR" ]]; then
    echo "  bundling rpm2cpio xcb-util/xkbcommon-x11 deps into lib/ ($(find "$DEPSDIR" -maxdepth 1 -name '*.so*' | wc -l) files)"
    cp -a "$DEPSDIR"/*.so* "$STAGE/lib/"
else
    echo "  WARNING: $DEPSDIR not found — qt6's xcb platform plugin will be missing its runtime deps"
fi

echo "  stripping vestigial /work RPATH entries + backfilling \$ORIGIN..."
clean_rpaths "$STAGE"

OUT="$OUTDIR/qt6-${SYSTEM}.tar.gz"
echo "  tarring -> $OUT"
tar -C "$STAGE_ROOT" -czf "$OUT" qt6

rm -rf "$STAGE"
echo "  done: $OUT ($(du -h "$OUT" | cut -f1))"

echo ""
echo "[prep_for_rpm] Output tarball in: $OUTDIR"
ls -la "$OUTDIR"/qt6-"${SYSTEM}".tar.gz 2>/dev/null || true
echo ""
echo "Drop this into your RPM build environment's SOURCES/ dir, renamed to"
echo "whatever qt6-tar.spec's Source0 tag expects."
