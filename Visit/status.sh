#!/bin/bash
# status.sh — Build status for all TaccVisitBuildSystem targets
#
# Usage: bash status.sh

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
SOURCES="$HERE/sources"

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

GRN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'
BLU='\033[0;34m'; DIM='\033[2m'; NC='\033[0m'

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
        icon="✓"; color="$GRN"; status="DONE"
        ts_str=$(_mstr "$sentinel")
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

check_sources() {
    local system="$1"
    local src="$SOURCES/$system"
    local parts=()
    [[ -d "$SOURCES/visit/.git" ]]            && parts+=("visit-src") || parts+=("${YLW}visit-src missing${NC}")
    [[ -d "$SOURCES/third-party" ]] && [[ -f "$SOURCES/third-party/cmake-3.24.4.tar.gz" ]] \
                                              && parts+=("tarballs")  || parts+=("${YLW}tarballs missing${NC}")
    case "$system" in
        frontera)
            parts+=("(system pkgs)")
            ;;
        ls6|stampede3)
            [[ -d "$src/deps/usr" ]] && parts+=("deps") || parts+=("${RED}deps missing${NC}")
            ;;
        vista)
            [[ -d "$src/deps/usr" ]] && parts+=("deps") || parts+=("${RED}deps missing${NC}")
            ;;
    esac
    local joined
    joined=$(printf '%b  ' "${parts[@]}")
    printf "  ${DIM}sources: %b${NC}\n" "$joined"
}

echo ""
echo "TaccVisitBuildSystem — status as of $(date '+%Y-%m-%d %H:%M:%S')"
echo "  build/   : $BUILD"
echo "  sources/ : $SOURCES"

total=0; done_=0

for SYSTEM in frontera ls6 stampede3 vista; do
    B="$BUILD/$SYSTEM"

    printf "\n${BLU}══ %-12s ══════════════════════════════════════════════${NC}\n" "$SYSTEM"

    if [[ -d "$SOURCES/$SYSTEM" ]] || [[ "$SYSTEM" == "frontera" ]]; then
        check_sources "$SYSTEM"
    else
        printf "  ${YLW}sources/%s not set up — run setup_deps.sh first${NC}\n" "$SYSTEM"
    fi

    if [[ ! -d "$B" ]]; then
        printf "  ${DIM}[ ] %-28s not started (setup_deps.sh + visit.bld not yet run)${NC}\n" "visit"
        (( total += 1 ))
        continue
    fi

    # VisIt sentinel: either the packaged tarball or the install dir
    SENTINEL=""
    [[ -f "$B/install/bin/visit" ]] && SENTINEL="$B/install/bin/visit"
    [[ -z "$SENTINEL" ]] && ls "$B"/*.tar.gz 2>/dev/null | head -1 | read -r SENTINEL || true

    check_build "visit" \
        "${B}/install/bin/visit" \
        "${B}/visit/build" \
        "${B}/build_visit_log" \
        "${B}/visit.state"

    (( total += 1 ))
    if [[ -f "$B/visit.state" ]]; then
        [[ "$(cat "$B/visit.state" 2>/dev/null)" == "done" ]] && (( done_++ ))
    else
        [[ -f "$B/install/bin/visit" ]] && (( done_++ ))
    fi
done

echo ""
printf "${GRN}${done_}${NC} / ${total} targets complete\n\n"
