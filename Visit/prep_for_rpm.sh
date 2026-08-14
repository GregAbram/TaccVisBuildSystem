#!/bin/bash
# prep_for_rpm.sh — Package a completed VisIt install tree as an RPM-ready
# Source tarball.
#
# Ports Paraview/prep_for_rpm.sh's clean_rpaths() fix — see
# RPM-PACKAGING-NOTES.md, point 1 ("CHECKED 2026-07-09") for the relocation
# test this relies on: VisIt hits the identical missing-RPATH bug ParaView
# had (libvisitcommon.so, VisIt's bundled libpython3.13.so.1.0, bundled
# libQt6Core.so.6 — no RPATH at all, cascading to 998/1029 ELF files once
# isolated from LD_LIBRARY_PATH). Same fix, adjusted depth math: VisIt
# nests one level deeper than ParaView (install/<version>/linux-x86_64/...
# vs. a flat paraview-install/...), and plugins go several directories
# deeper still (e.g. plugins/databases/foo.so needs $ORIGIN/../../lib).
#
# What this does:
#   1. Copies the completed install/ tree to a scratch staging dir under
#      this repo (cp -a preserves the install/current -> <version> symlink
#      and the install/bin + install/<version>/{bin,linux-x86_64} layout
#      bin/visit's own version detection needs — do not flatten this).
#   2. Runs clean_rpaths() against install/<version>/linux-x86_64/ specifically
#      (where lib/ actually lives), not the whole staged tree.
#   3. Tars the cleaned copy into rpm-tarballs/visit-install-{system}.tar.gz.
#
# NOT handled here yet (see RPM-PACKAGING-NOTES.md):
#   - Frontera's cross-repo Qt dependency (point 2) — untested, may need
#     different handling. This script works as-is for ls6/stampede3/vista,
#     which build their own bundled Qt in-tree.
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

if [[ "$SYSTEM" == "frontera" ]]; then
    echo "WARNING: Frontera's VisIt links against TPBS's Qt6, not a bundled"
    echo "         copy — see RPM-PACKAGING-NOTES.md point 2. Untested here."
fi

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
# Called against install/<version>/linux-x86_64 specifically (see below),
# so relative-depth math is computed against that root, matching where
# lib/ actually lives.
# set_rpath_verified FILE RPATH -- same job as `patchelf --set-rpath FILE
# RPATH`, but patchelf 0.18.0 (the promoted tools/ build, needed on ls6
# because the *system* patchelf segfaults on huge ELFs like pvserver) has its
# own bug: when a file has NO existing RPATH/RUNPATH tag at all, adding one
# forces it to insert a new PT_LOAD segment, and it gets that segment's
# alignment wrong (p_offset ends up page-aligned, p_vaddr 2MB-aligned) --
# producing the exact "ELF load command address/offset not properly aligned"
# loader error. Confirmed 2026-08-10 against 5 real ls6 VisIt bundle files
# (libicui18n.so.60.3, libicuuc.so.60.3, libxkbcommon-x11.so.0.0.0,
# libxcb-image.so.0.0.0, libxcb-cursor.so.0.0.0 -- all started with zero
# RPATH, so the $ORIGIN backfill below is what triggers it). The old system
# patchelf (0.12) does not have this bug and handles these small files (all
# under 3MB) fine -- it was only avoided for large ELFs. So: patch, verify
# with eu-elflint, and if broken, redo that one file from a pristine copy
# using the system patchelf instead.
# is_misaligned FILE -- true if eu-elflint flags a LOAD segment alignment
# problem. Deliberately captures eu-elflint's output into a variable and
# pattern-matches in bash ([[ ... == *pat* ]]) instead of piping to `grep
# -q`: `eu-elflint ... | grep -q pat` was observed to silently miss a match
# it should have found (false negative -- the file WAS corrupted, confirmed
# by re-running eu-elflint standalone right afterward) whenever this ran
# nested inside clean_rpaths' find/while loop, even though the identical
# piped check was 100% reliable stand-alone. Root cause not pinned down
# (likely some pipe/fd timing quirk specific to this nesting depth) but
# command-substitution capture reproduced clean across repeated trials in
# the same nested context -- confirmed 2026-08-10.
is_misaligned() {
    local out
    out="$(eu-elflint --gnu-ld "$1" 2>&1)"
    [[ "$out" == *'not module of alignment'* ]]
}

set_rpath_verified() {
    local f="$1" rp="$2" fname pristine cand
    patchelf --set-rpath "$rp" "$f" 2>/dev/null || {
        echo "    WARNING: could not set rpath on $f"
        return 0
    }

    command -v eu-elflint >/dev/null 2>&1 || return 0
    is_misaligned "$f" || return 0

    echo "    WARNING: promoted patchelf corrupted ELF alignment on ${f#$dir/} -- retrying with system patchelf"
    fname="$(basename "$f")"
    pristine=""
    for cand in "${QT6_LIBDIR:-}/$fname" "${QT6_DEPSDIR:-}/$fname" "${SRCDIR:-}/${f#$STAGE/}"; do
        [[ -n "$cand" && -f "$cand" ]] && { pristine="$cand"; break; }
    done

    if [[ -z "$pristine" ]]; then
        echo "    ERROR: could not find a pristine source copy of $f to retry -- left possibly broken"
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
    local dir="$1" f rp newrp kept reldir depth up i bundle_sonames needs_bundle needed
    # All sonames actually present in the bundle -- used below to skip the
    # $ORIGIN backfill on files that have no same-bundle dependency at all.
    bundle_sonames=$(find "$dir" -name '*.so*' -printf '%f\n' 2>/dev/null | sort -u)

    find "$dir" -type f \( -perm -u+x -o -name '*.so*' \) 2>/dev/null | while read -r f; do
        rp=$(patchelf --print-rpath "$f" 2>/dev/null) || continue

        if [[ "$rp" == *"/work"* ]]; then
            rp=$(echo "$rp" | tr ':' '\n' | { grep -v '^/work' || true; } | paste -sd: -)
            echo "    stripped /work entry: ${f#$dir/}"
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

SRCDIR="$B/install"
SENTINEL="$SRCDIR/bin/visit"
if [[ ! -e "$SENTINEL" ]]; then
    echo "[prep_for_rpm] SKIP visit — not built yet ($SENTINEL not found)"
    exit 0
fi

echo "[prep_for_rpm] === visit ==="
STAGE="$STAGE_ROOT/install"
rm -rf "$STAGE"

echo "  staging $SRCDIR -> $STAGE"
cp -a "$SRCDIR" "$STAGE"

# Find the version dir the same way stage.sh does elsewhere in this repo —
# don't hardcode "3.5.0", it's whatever build_visit actually produced.
VERSION_DIR="$(basename "$(dirname "$(find "$STAGE" -maxdepth 2 -mindepth 2 -type d -name 'linux-x86_64' 2>/dev/null | head -1)")")"
if [[ -z "$VERSION_DIR" || "$VERSION_DIR" == "." ]]; then
    echo "ERROR: could not find <version>/linux-x86_64 under $STAGE"
    exit 1
fi
echo "  version dir: $VERSION_DIR"

LIBDIR="$STAGE/$VERSION_DIR/linux-x86_64/lib"

# libQt6DBus.so.6 -- confirmed missing 2026-07-28 via ldd against a real
# installed module on stampede3: libQt6Gui.so.6 (and everything that
# transitively depends on it -- OpenGL, OpenGLWidgets, PrintSupport, Svg,
# UiTools, Widgets, XcbQpa) needs it, but build_visit's own install step
# never copies it into install/<version>/linux-x86_64/lib/, even though
# VisIt was built against the promoted Qt6 (which has it). Unlike Paraview's
# fixup_bundle, there's no general dependency-closure step here, and this
# spec's modulefile deliberately sets no LD_LIBRARY_PATH (see
# visit-tar.spec) -- so it has to be physically bundled in, same as Qt6's
# own prep_for_rpm.sh bundles its rpm2cpio xcb-util deps.
QT6_LIBDIR="$HERE/../Qt6/build/$SYSTEM/qt6/lib"
if [[ -f "$QT6_LIBDIR/libQt6DBus.so.6" ]]; then
    # Copy the whole libQt6DBus.so* family, not just the .so.6 name -- that's
    # a symlink to the real libQt6DBus.so.6.8.3, and `cp -a` on a single
    # symlink copies the link itself, not its target, leaving a dangling
    # link in $LIBDIR (confirmed 2026-07-28: exactly this happened on a real
    # install). Matches Qt6/prep_for_rpm.sh's own *.so* glob bundling.
    echo "  bundling libQt6DBus.so* (missing from build_visit's own install, needed by libQt6Gui.so.6)"
    cp -a "$QT6_LIBDIR"/libQt6DBus.so* "$LIBDIR/"
else
    echo "  WARNING: $QT6_LIBDIR/libQt6DBus.so.6 not found -- libQt6Gui.so.6 and its dependents will fail to load"
fi

# xcb-util/xkbcommon-x11 deps (libxcb-cursor, -icccm, -image, -keysyms,
# -render-util, libxkbcommon-x11) -- same story as libQt6DBus.so above:
# needed by Qt6's own libQt6XcbQpa.so.6 platform plugin (confirmed missing
# 2026-07-28, starting with libxcb-cursor), AppStream/EPEL-only so not on
# the base OS, rpm2cpio-extracted by Qt6/setup_deps.sh but never copied
# into build_visit's install. Bundle the whole deps dir wholesale, same as
# Qt6/prep_for_rpm.sh's own DEPSDIR step, rather than chasing these one
# library at a time.
QT6_DEPSDIR="$HERE/../Qt6/sources/$SYSTEM/deps/usr/lib64"
if [[ -d "$QT6_DEPSDIR" ]]; then
    echo "  bundling rpm2cpio xcb-util/xkbcommon-x11 deps into lib/ ($(find "$QT6_DEPSDIR" -maxdepth 1 -name '*.so*' | wc -l) files)"
    cp -a "$QT6_DEPSDIR"/*.so* "$LIBDIR/"
else
    echo "  WARNING: $QT6_DEPSDIR not found -- libQt6XcbQpa.so.6 will be missing its runtime deps"
fi

echo "  stripping vestigial /work RPATH entries + backfilling \$ORIGIN..."
clean_rpaths "$STAGE/$VERSION_DIR/linux-x86_64"

OUT="$OUTDIR/visit-install-${SYSTEM}.tar.gz"
echo "  tarring -> $OUT"
tar -C "$STAGE_ROOT" -czf "$OUT" install

rm -rf "$STAGE"
echo "  done: $OUT ($(du -h "$OUT" | cut -f1))"

echo ""
echo "[prep_for_rpm] Output tarball in: $OUTDIR"
ls -la "$OUTDIR"/visit-install-"${SYSTEM}".tar.gz 2>/dev/null || true
echo ""
echo "Drop this into your RPM build environment's SOURCES/ dir, renamed to"
echo "whatever visit-tar.spec's Source0 tag expects."
