#!/bin/bash
# status.sh — Build status for all TaccVtkBuildSystem targets
# Checks build/{system}/ for artifacts; system dirs that don't exist yet
# are shown as "not started" without error.
#
# Usage: bash status.sh

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
SOURCES="$HERE/sources"

# ── Portable stat helpers ────────────────────────────────────────────────────
_OS=$(uname)
_mtime() {
    [[ -e "$1" ]] || { echo 0; return; }
    if [[ "$_OS" == "Darwin" ]]; then
        stat -f '%m' "$1" 2>/dev/null || echo 0
    else
        stat -c '%Y' "$1" 2>/dev/null || echo 0
    fi
}
_mstr() {
    [[ -e "$1" ]] || { echo "—"; return; }
    if [[ "$_OS" == "Darwin" ]]; then
        date -r "$1" '+%b %d %H:%M' 2>/dev/null || echo "?"
    else
        stat -c '%y' "$1" 2>/dev/null | awk '{print $1, substr($2,1,5)}'
    fi
}
_age_h() {
    [[ -e "$1" ]] || { echo ""; return; }
    local mt now
    mt=$(_mtime "$1"); now=$(date +%s)
    echo $(( (now - mt) / 3600 ))
}

# ── Colors ───────────────────────────────────────────────────────────────────
GRN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'
BLU='\033[0;34m'; DIM='\033[2m'; NC='\033[0m'

# check_build LABEL SENTINEL BUILDDIR LOGFILE
check_build() {
    local label="$1" sentinel="$2" builddir="$3" logfile="$4" statefile="${5:-}"
    local icon status color ts_str

    # State file (build/$SYSTEM/<variant>.state) is the primary signal now —
    # written by build.sh itself, describes build *products* not process
    # liveness (a killed/crashed build just leaves it truthfully wherever it
    # was, never lies). Falls back to the old sentinel-based heuristic below
    # only for builds that predate this feature (no state file yet).
    if [[ -n "$statefile" && -f "$statefile" ]]; then
        local state; state=$(cat "$statefile" 2>/dev/null)
        case "$state" in
            done)
                icon="✓"; color="$GRN"; status="DONE"
                ts_str=$(_mstr "$statefile")
                ;;
            in-progress)
                icon="⟳"; color="$YLW"; status="IN PROGRESS"
                ts_str="since $(_mstr "$statefile")"
                ;;
            *)
                icon=" "; color="$DIM"; status="not started"
                ts_str=""
                ;;
        esac
        printf "  [${color}${icon}${NC}] %-28s ${color}%-22s${NC}  %s\n" \
               "$label" "$status" "$ts_str"
        return
    fi

    if [[ -f "$sentinel" ]]; then
        # Sentinel existing only proves a PAST build finished — it doesn't mean
        # nothing has changed since. A single successful build's log naturally
        # finishes writing a few minutes after intermediate sentinels appear
        # (install runs in stages), so only flag a REBUILD when the log is
        # substantially newer than the sentinel (>1h) — a real second attempt,
        # not just normal end-of-build lag within one run.
        local gap=0
        if [[ -f "$logfile" ]]; then
            gap=$(( $(_mtime "$logfile") - $(_mtime "$sentinel") ))
        fi
        if [[ "$gap" -gt 3600 ]]; then
            local age; age=$(_age_h "$logfile")
            if [[ -n "$age" && "$age" -lt 12 ]]; then
                icon="⟳"; color="$YLW"; status="REBUILDING?"
                ts_str="was done $(_mstr "$sentinel")  —  log $(_mstr "$logfile")"
            else
                icon="✓"; color="$GRN"; status="DONE"
                ts_str="$(_mstr "$sentinel")  (stale rebuild attempt: $(_mstr "$logfile"))"
            fi
        else
            icon="✓"; color="$GRN"; status="DONE"
            ts_str=$(_mstr "$sentinel")
        fi
    elif [[ -f "$logfile" ]]; then
        local age; age=$(_age_h "$logfile")
        ts_str="log $(_mstr "$logfile")"
        if [[ -n "$age" && "$age" -lt 12 ]]; then
            icon="⟳"; color="$YLW"; status="RUNNING?"
        else
            icon="✗"; color="$RED"; status="FAILED"
        fi
    elif [[ -f "$builddir/CMakeCache.txt" ]]; then
        icon="·"; color="$DIM"; status="CONFIGURED"
        ts_str="cache $(_mstr "$builddir/CMakeCache.txt")"
    elif [[ -d "$builddir" ]]; then
        icon="·"; color="$DIM"; status="BUILD DIR EXISTS"
        ts_str=""
    else
        icon=" "; color="$DIM"; status="not started"
        ts_str=""
    fi

    printf "  [${color}${icon}${NC}] %-28s ${color}%-22s${NC}  %s\n" \
           "$label" "$status" "$ts_str"
}

# ── Sources check ─────────────────────────────────────────────────────────────
check_sources() {
    local system="$1"
    local src="$SOURCES/$system"
    local parts=()
    if [[ "$system" == "frontera" ]]; then
        parts+=("no rpm2cpio extraction needed")
    else
        [[ -d "$src/deps/usr" ]] && parts+=("deps") || parts+=("${RED}deps missing${NC}")
    fi
    [[ -d "$SOURCES/VTK/.git" ]] && parts+=("vtksrc (shared)") || parts+=("${YLW}vtksrc missing${NC}")
    local joined
    joined=$(printf '%b  ' "${parts[@]}")
    printf "  ${DIM}sources: %b${NC}\n" "$joined"
}

# ── Main ─────────────────────────────────────────────────────────────────────
echo ""
echo "TaccVtkBuildSystem — status as of $(date '+%Y-%m-%d %H:%M:%S')"
echo "  build/   : $BUILD"
echo "  sources/ : $SOURCES"

total=0; done_=0

for SYSTEM in frontera ls6 stampede3 vista; do
    B="$BUILD/$SYSTEM"

    printf "\n${BLU}══ %-12s ══════════════════════════════════════════════${NC}\n" "$SYSTEM"

    # Sources readiness
    if [[ -d "$SOURCES/$SYSTEM" || -d "$SOURCES/VTK" ]]; then
        check_sources "$SYSTEM"
    else
        printf "  ${YLW}sources/%s not set up — run setup_deps.sh first${NC}\n" "$SYSTEM"
    fi

    # Build dir doesn't exist → all targets not started
    if [[ ! -d "$B" ]]; then
        printf "  ${DIM}[ ] %-28s not started${NC}\n" "vtk"
        (( total += 1 ))
        if [[ -d "$HERE/$SYSTEM/vtk-osmesa" ]]; then
            printf "  ${DIM}[ ] %-28s not started${NC}\n" "vtk-osmesa"
            (( total += 1 ))
        fi
        continue
    fi

    # VTK (single serial package since the 2026-09-25 redesign)
    VTK_BUILD="$B/vtk/vtk-build"
    check_build "vtk" \
        "$B/vtk-install/lib64/libvtkCommonCore-9.5.so" \
        "$VTK_BUILD" "$VTK_BUILD/mk.out" "$B/vtk.state"

    # Legacy OSMesa/MPI variant -- only on systems not yet ported to the
    # single-package redesign (ls6 has no vtk-osmesa/ dir any more; see
    # NOTES.md "2026-09-25 redesign").
    HAS_VTKO=0; [[ -d "$HERE/$SYSTEM/vtk-osmesa" ]] && HAS_VTKO=1
    if [[ $HAS_VTKO -eq 1 ]]; then
        VTKO_BUILD="$B/vtk-osmesa/vtk-build"
        check_build "vtk-osmesa" \
            "$B/vtk-osmesa-install/lib64/libvtkCommonCore-9.5.so" \
            "$VTKO_BUILD" "$VTKO_BUILD/mk.out" "$B/vtk-osmesa.state"
    fi

    (( total += 1 + HAS_VTKO ))
    if [[ -f "$B/vtk.state" ]]; then
        [[ "$(cat "$B/vtk.state" 2>/dev/null)" == "done" ]] && (( done_++ ))
    else
        [[ -f "$B/vtk-install/lib64/libvtkCommonCore-9.5.so" ]] && (( done_++ ))
    fi
    if [[ $HAS_VTKO -eq 0 ]]; then
        :
    elif [[ -f "$B/vtk-osmesa.state" ]]; then
        [[ "$(cat "$B/vtk-osmesa.state" 2>/dev/null)" == "done" ]] && (( done_++ ))
    else
        [[ -f "$B/vtk-osmesa-install/lib64/libvtkCommonCore-9.5.so" ]] && (( done_++ ))
    fi
done

echo ""
printf "${GRN}${done_}${NC} / ${total} targets complete\n\n"
