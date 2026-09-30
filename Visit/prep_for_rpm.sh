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
    local f="$1" rp="$2" errfile="$3" fname pristine cand
    patchelf --set-rpath "$rp" "$f" 2>/dev/null || {
        echo "    WARNING: could not set rpath on $f"
        return 0
    }

    command -v eu-elflint >/dev/null 2>&1 || {
        # Can't verify at all -- this used to silently proceed, meaning a
        # missing eu-elflint (or, as found live 2026-08-19, a missing
        # /usr/bin/patchelf further down this same function) let a
        # corrupted file ship in the tarball with nothing worse than an
        # easy-to-miss log line. Treat "can't verify" as itself a failure
        # now -- see the errfile check in clean_rpaths().
        echo "    ERROR: eu-elflint not found -- cannot verify $f, treating as broken"
        echo "$f" >>"$errfile"
        return 0
    }
    is_misaligned "$f" || return 0

    echo "    WARNING: promoted patchelf corrupted ELF alignment on ${f#$dir/} -- retrying with system patchelf"
    fname="$(basename "$f")"
    pristine=""
    for cand in "${QT6_LIBDIR:-}/$fname" "${QT6_DEPSDIR:-}/$fname" "${SRCDIR:-}/${f#$STAGE/}"; do
        [[ -n "$cand" && -f "$cand" ]] && { pristine="$cand"; break; }
    done

    if [[ -z "$pristine" ]]; then
        echo "    ERROR: could not find a pristine source copy of $f to retry -- left possibly broken"
        echo "$f" >>"$errfile"
        return 0
    fi
    if [[ ! -x /usr/bin/patchelf ]]; then
        echo "    ERROR: /usr/bin/patchelf not found -- left possibly broken"
        echo "$f" >>"$errfile"
        return 0
    fi

    cp -a "$pristine" "$f"
    /usr/bin/patchelf --set-rpath "$rp" "$f" 2>/dev/null || {
        echo "    ERROR: system patchelf failed to set rpath on $f -- left possibly broken"
        echo "$f" >>"$errfile"
        return 0
    }
    if is_misaligned "$f"; then
        echo "    ERROR: system patchelf also corrupted $f -- left possibly broken"
        echo "$f" >>"$errfile"
    else
        echo "    fixed via system patchelf (/usr/bin/patchelf): ${f#$dir/}"
    fi
}

clean_rpaths() {
    local dir="$1" f rp newrp kept reldir depth up i bundle_sonames needs_bundle needed errfile
    # All sonames actually present in the bundle -- used below to skip the
    # $ORIGIN backfill on files that have no same-bundle dependency at all.
    bundle_sonames=$(find "$dir" -name '*.so*' -printf '%f\n' 2>/dev/null | sort -u)

    # File-based, not a shell variable: the find|while loop below runs in a
    # subshell (piped), so any plain variable set_rpath_verified assigned
    # inside it would vanish once the loop exits -- writes to a file don't
    # have that problem. This is what actually lets a corruption
    # set_rpath_verified couldn't repair (e.g. no /usr/bin/patchelf, hit
    # live 2026-08-19 on ls6) turn into a real build failure below instead
    # of a log line nobody notices.
    errfile="$(mktemp)"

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
            set_rpath_verified "$f" "$rp" "$errfile"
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
                set_rpath_verified "$f" "$newrp" "$errfile"
            fi
        fi
    done

    if [[ -s "$errfile" ]]; then
        echo "[prep_for_rpm] ERROR: clean_rpaths left $(wc -l <"$errfile") file(s) possibly broken (RPATH set but corrupted, unrepairable):"
        sed 's/^/    /' "$errfile"
        rm -f "$errfile"
        return 1
    fi
    rm -f "$errfile"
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

# Qt6 core libs (libQt6*.so*) -- build_visit's own CPack packaging
# physically bundles these (built against the promoted Qt6, see
# visit.bld's own symlink trick), same mechanical "not resolved from
# /lib,/usr/lib,/usr/local/lib" bundling ParaView's fixup_bundle does.
# Previously this script *added to* that bundle rather than replacing it
# -- copying in libQt6DBus.so* (confirmed missing 2026-07-28: build_visit's
# own install never included it, even though libQt6Gui.so.6 and everything
# depending on it -- OpenGL/OpenGLWidgets/PrintSupport/Svg/UiTools/Widgets/
# XcbQpa -- needs it) and the rpm2cpio-extracted xcb-util/xkbcommon-x11
# deps (needed by libQt6XcbQpa.so.6, AppStream/EPEL-only, not on the base
# OS). Both of those were themselves raw, zero-RPATH files -- the actual
# trigger for a whole session's worth of patchelf $ORIGIN-backfill
# alignment-corruption debugging on ls6 (2026-08).
#
# Switched (2026-08-15) to deleting ALL bundled Qt6 core libs here and
# relying on load("qt6") + Requires: instead (see visit-tar.spec's
# modulefile and %{PACKAGE} subpackage) -- same fix as
# Paraview/prep_for_rpm.sh's unbundle_shared_deps(), and it makes the
# libQt6DBus.so gap-fill unnecessary too (the whole family comes from the
# qt6 module now, not a partial private copy). Does NOT touch
# lib/qtplugins/ (platforms/libqxcb.so etc.) -- confirmed via patchelf
# --print-rpath those are genuinely built by this project's own Qt6, with
# a proper $ORIGIN RPATH already, safe to keep bundling same as
# ParaView's plugins/.
echo "  un-bundling Qt6 core libs (now load(\"qt6\") + Requires:, not physically copied)"
rm -f "$LIBDIR"/libQt6*.so*

# ICU (libicui18n/libicuuc/libicudata) -- same class of bug as the Qt6 core
# libs above and the xcb-util/xkbcommon-x11 family (see visit-tar.spec's own
# Requires: comment): these arrive as raw, zero-RPATH files from wherever
# Qt/VisIt's own build pulled ICU from, and $ORIGIN-backfilling them is
# exactly the patchelf alignment-corruption trigger -- confirmed live
# 2026-08-19 on ls6 (libicui18n.so.60.3/libicuuc.so.60.3 both corrupted,
# and unrepairable in that specific build environment because it had no
# working /usr/bin/patchelf -- see set_rpath_verified()'s own errfile
# handling above, added the same day). ls6 confirmed to have real `libicu`
# +`libicu-devel` RPMs installed (providing these exact libraries) --
# same "don't bundle what the system already provides" fix as Qt6/xcb,
# rather than depending on every build environment having a working system
# patchelf just to backfill an RPATH these files don't need to carry at
# all. See visit-tar.spec's Requires: for the matching declaration.
echo "  un-bundling ICU (now Requires: libicu, not physically copied)"
rm -f "$LIBDIR"/libicu{i18n,uc,data}.so*

# xcb-util/xkbcommon-x11 family -- same bug, same fix, and visit-tar.spec
# already declares Requires: for the xcb-util-* packages + libxkbcommon-x11
# (this was the ORIGINAL fix this whole family was supposed to get, per its
# own comment there -- "prep_for_rpm.sh no longer copies these in" -- but
# that was never actually true; only libQt6*.so* was ever stripped here).
# Confirmed live 2026-08-19 on ls6: the full bundled set (base libxcb +
# every xcb-* extension lib + the xcb-util-*/libxkbcommon(-x11) family) all
# come from real, already-installed system packages there except
# xcb-util-cursor specifically (genuinely EPEL-only, not on Rocky 8's own
# repos -- covered by the existing Requires: xcb-util-cursor once that
# package is actually installed on the target system, not by bundling a
# private copy that hits the same corruption bug as everything else here).
echo "  un-bundling xcb-util/xkbcommon-x11 (now Requires:, not physically copied)"
rm -f "$LIBDIR"/libxcb.so*
rm -f "$LIBDIR"/libxcb-{xinerama,xkb,xselinux,randr,render,screensaver,xfixes,shape,glx,present,xtest,dri3,shm,xvmc,damage,xv,dpms,sync,xf86dri,res,composite,dri2,xinput,record}.so*
rm -f "$LIBDIR"/libxcb-{util,image,keysyms,render-util,icccm,ewmh,cursor}.so*
rm -f "$LIBDIR"/libxkbcommon.so* "$LIBDIR"/libxkbcommon-x11.so*

echo "  stripping vestigial /work RPATH entries + backfilling \$ORIGIN..."
clean_rpaths "$STAGE/$VERSION_DIR/linux-x86_64" || {
    echo "[prep_for_rpm] ERROR: aborting -- not packaging a tarball with known-corrupted files in it."
    echo "                See the file list above; each one needs eu-elflint + a working"
    echo "                /usr/bin/patchelf available in this environment for the repair"
    echo "                path in set_rpath_verified() to actually fix it."
    rm -rf "$STAGE"
    exit 1
}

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
