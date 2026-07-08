#!/bin/bash
# status.sh — Build status for all TaccQt6BuildSystem targets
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
        # Sentinel existing only proves a PAST build finished — if the log is
        # substantially newer (>1h), a real rebuild attempt happened since.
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

# check_qxcb QT6DIR — once qt6 is installed, verify libqxcb.so got built
# (the xcb platform plugin; without it Qt has no way to open an X11 window).
check_qxcb() {
    local qt6dir="$1"
    local qxcb="$qt6dir/plugins/platforms/libqxcb.so"

    [[ -f "$qt6dir/lib/cmake/Qt6/Qt6Config.cmake" ]] || return

    if [[ -f "$qxcb" ]]; then
        printf "      ${GRN}✓${NC} libqxcb.so  %s\n" "$(_mstr "$qxcb")"
    else
        printf "      ${RED}✗ libqxcb.so missing${NC} (expected %s)\n" "$qxcb"
    fi
}

# ── Sources check ─────────────────────────────────────────────────────────────
check_sources() {
    local system="$1"
    local src="$SOURCES/$system"
    local parts=()
    [[ -d "$src/deps/usr" ]]                    && parts+=("deps") || parts+=("${RED}deps missing${NC}")
    [[ -d "$SOURCES/qt-everywhere-src-6.8.3" ]] && parts+=("qtsrc") || parts+=("${YLW}qtsrc missing${NC}")
    local joined
    joined=$(printf '%b  ' "${parts[@]}")
    printf "  ${DIM}sources: %b${NC}\n" "$joined"
}

# ── Main ─────────────────────────────────────────────────────────────────────
echo ""
echo "TaccQt6BuildSystem — status as of $(date '+%Y-%m-%d %H:%M:%S')"
echo "  build/   : $BUILD"
echo "  sources/ : $SOURCES"

total=0; done_=0

for SYSTEM in frontera ls6 stampede3 vista; do
    B="$BUILD/$SYSTEM"

    printf "\n${BLU}══ %-12s ══════════════════════════════════════════════${NC}\n" "$SYSTEM"

    if [[ -d "$SOURCES/$SYSTEM" ]]; then
        check_sources "$SYSTEM"
    else
        printf "  ${YLW}sources/%s not set up — run setup_deps.sh first${NC}\n" "$SYSTEM"
    fi

    if [[ ! -d "$B" ]]; then
        printf "  ${DIM}[ ] %-28s not started (build.sh not yet run on %s)${NC}\n" \
               "qt6" "$SYSTEM"
        (( total += 1 ))
        continue
    fi

    case "$SYSTEM" in
        frontera) QT_BUILD="$B/qt6-build" ;;
        ls6)      QT_BUILD="$B/qt6.build-dir" ;;
        *)        QT_BUILD="$B/qt-build" ;;
    esac
    check_build "qt6" \
        "$B/qt6/lib/cmake/Qt6/Qt6Config.cmake" \
        "$QT_BUILD" "$B/logs/qt6.log" "$B/qt6.state"
    check_qxcb "$B/qt6"

    (( total += 1 ))
    if [[ -f "$B/qt6.state" ]]; then
        [[ "$(cat "$B/qt6.state" 2>/dev/null)" == "done" ]] && (( done_++ ))
    else
        [[ -f "$B/qt6/lib/cmake/Qt6/Qt6Config.cmake" ]] && (( done_++ ))
    fi
done

echo ""
printf "${GRN}${done_}${NC} / ${total} targets complete\n\n"
