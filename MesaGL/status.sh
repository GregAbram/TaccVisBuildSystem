#!/bin/bash
# status.sh — Build status for MesaGL (Frontera-only)
#
# Usage: bash status.sh

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
SOURCES="$HERE/sources"

_OS=$(uname)
_mstr() {
    [[ -e "$1" ]] || { echo "—"; return; }
    if [[ "$_OS" == "Darwin" ]]; then
        date -r "$1" '+%b %d %H:%M' 2>/dev/null || echo "?"
    else
        stat -c '%y' "$1" 2>/dev/null | awk '{print $1, substr($2,1,5)}'
    fi
}

GRN='\033[0;32m'; YLW='\033[1;33m'; RED='\033[0;31m'
BLU='\033[0;34m'; DIM='\033[2m'; NC='\033[0m'

echo ""
echo "TaccVisBuildSystem/MesaGL — status as of $(date '+%Y-%m-%d %H:%M:%S')"
echo "  build/   : $BUILD"
echo "  sources/ : $SOURCES"

SYSTEM=frontera
B="$BUILD/$SYSTEM"

printf "\n${BLU}══ %-12s ══════════════════════════════════════════════${NC}\n" "$SYSTEM"

if [[ -d "$SOURCES" ]]; then
    parts=()
    # One monorepo tarball covers both llvm and clang (unlike the old
    # separate llvm+cfe tarball era).
    [[ -f "$SOURCES/llvm-project-22.1.8.src.tar.xz" ]] && parts+=("llvm-project src") || parts+=("${RED}llvm-project src missing${NC}")
    [[ -f "$SOURCES/mesa-26.2.1.tar.xz" ]]             && parts+=("mesa src") || parts+=("${RED}mesa src missing${NC}")
    printf "  ${DIM}sources: %b${NC}\n" "$(printf '%b  ' "${parts[@]}")"
else
    printf "  ${YLW}sources/ not set up — run frontera/setup_deps.sh first${NC}\n"
fi

STATE_FILE="$B/mesagl.state"
if [[ -f "$STATE_FILE" ]]; then
    state=$(cat "$STATE_FILE" 2>/dev/null)
    case "$state" in
        done)        icon="✓"; color="$GRN"; label="DONE" ;;
        in-progress) icon="⟳"; color="$YLW"; label="IN PROGRESS" ;;
        *)           icon=" "; color="$DIM"; label="not started" ;;
    esac
    printf "  [${color}${icon}${NC}] %-28s ${color}%-22s${NC}  %s\n" "mesagl" "$label" "$(_mstr "$STATE_FILE")"
else
    printf "  [ ] %-28s not started (build.sh not yet run)\n" "mesagl"
fi

LLVM_CFG="$B/mesagl-install/llvm/22.1.8/lib/cmake/llvm/LLVMConfig.cmake"
MESA_LIB="$B/mesagl-install/mesa/26.2.1/lib/libGL.so.1"
WRAPPER="$B/mesagl-install/bin/mesagl-preload"
[[ -f "$LLVM_CFG" ]] && printf "      ${GRN}✓${NC} llvm 22.1.8 installed   %s\n" "$(_mstr "$LLVM_CFG")" \
                      || printf "      ${DIM}· llvm 22.1.8 not installed${NC}\n"
[[ -e "$MESA_LIB" ]]  && printf "      ${GRN}✓${NC} mesa 26.2.1 installed  %s\n" "$(_mstr "$MESA_LIB")" \
                      || printf "      ${DIM}· mesa 26.2.1 not installed${NC}\n"
[[ -x "$WRAPPER" ]]   && printf "      ${GRN}✓${NC} mesagl-preload generated  %s\n" "$(_mstr "$WRAPPER")" \
                      || printf "      ${DIM}· mesagl-preload not generated${NC}\n"

echo ""
