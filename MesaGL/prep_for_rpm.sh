#!/bin/bash
# prep_for_rpm.sh — Package a completed MesaGL install tree as an
# RPM-ready source tarball.
#
# Applies the same $ORIGIN-RPATH backfill every other package's
# prep_for_rpm.sh uses (clean_rpaths(), ported verbatim from Qt6/VTK/
# Paraview's own copies) -- Mesa/LLVM's own build bakes in the absolute
# build-tree install path via CMAKE_BUILD_WITH_INSTALL_RPATH=ON (LLVM) and
# autotools' own --prefix (Mesa), neither of which survives being moved to
# a real RPM %{INSTALL_DIR} without this.
#
# Usage: bash prep_for_rpm.sh
#        SYSTEM=<name> bash prep_for_rpm.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
STAGE_ROOT="$HERE/rpm-stage"
OUTDIR="$HERE/rpm-tarballs"

if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if echo "$HN" | grep -qi frontera; then SYSTEM=frontera
    else echo "ERROR: MesaGL is Frontera-only; set SYSTEM=frontera to package anyway"; exit 1
    fi
fi
B="$BUILD/$SYSTEM"
echo "[prep_for_rpm] system: $SYSTEM"
echo "[prep_for_rpm] build dir: $B"

TOOLS_BIN="$HERE/../tools/build/$SYSTEM/bin"
[[ -d "$TOOLS_BIN" ]] && export PATH="$TOOLS_BIN:$PATH"

command -v patchelf >/dev/null 2>&1 || {
    echo "ERROR: patchelf not found in PATH."
    echo "  Build one: cd \$TaccVisBuildSystem/tools && bash setup_deps.sh"
    exit 1
}

mkdir -p "$OUTDIR" "$STAGE_ROOT"

# clean_rpaths DIR — ported verbatim from Qt6/prep_for_rpm.sh (itself
# ported from Paraview/prep_for_rpm.sh). See that file's own comment for
# why the "only backfill if this file actually NEEDs something in the
# bundle" guard matters (unconditional backfill corrupted ls6 VisIt's
# bundled XCB libs once, via a LOAD-segment alignment bug).
clean_rpaths() {
    local dir="$1" f rp newrp kept reldir depth up i bundle_sonames needs_bundle needed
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

SRCDIR="$B/mesagl-install"
SENTINEL="$SRCDIR/bin/mesagl-preload"
if [[ ! -e "$SENTINEL" ]]; then
    echo "[prep_for_rpm] SKIP mesagl — not built yet ($SENTINEL not found)"
    exit 0
fi

echo "[prep_for_rpm] === mesagl ==="
STAGE="$STAGE_ROOT/mesagl"
rm -rf "$STAGE"

echo "  staging $SRCDIR -> $STAGE"
cp -a "$SRCDIR" "$STAGE"

# LLVM's own headers/static archives/build-only tools aren't needed at
# runtime by anything downstream (Mesa links LLVM statically, per
# --disable-llvm-shared-libs) -- only Mesa's actual lib/ + mesagl-preload are
# ever used. Keeping LLVM's install out of the shipped tarball entirely
# would shrink this a lot, but leaving it in for now (first pass) rather
# than assuming that's safe without confirming nothing else expects it.

echo "  stripping vestigial /work RPATH entries + backfilling \$ORIGIN..."
clean_rpaths "$STAGE"

OUT="$OUTDIR/mesagl-${SYSTEM}.tar.gz"
echo "  tarring -> $OUT"
tar -C "$STAGE_ROOT" -czf "$OUT" mesagl

rm -rf "$STAGE"
echo "  done: $OUT ($(du -h "$OUT" | cut -f1))"

echo ""
echo "[prep_for_rpm] Output tarball in: $OUTDIR"
ls -la "$OUTDIR"/mesagl-"${SYSTEM}".tar.gz 2>/dev/null || true
