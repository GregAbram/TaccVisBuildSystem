#!/bin/bash
# visit.sh — module wrapper for VisIt.
# Usage: source modules/visit.sh
#
# Pulls in modules/qt6.sh first (VisIt's promoted-Qt6 wiring — see
# visit.bld's third_party/qt symlink). VisIt's own bin/visit launcher
# manages its internal LD_LIBRARY_PATH itself (version-specific lib/plugins
# dirs under install/<ver>/<arch>), so only PATH needs adding for VisIt.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/visit.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_VISIT:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/qt6.sh" || return 1
source "$_TVBS_HERE/modules/_common.sh"

VISIT_DIR="$_TVBS_HERE/Visit/build/$SYSTEM/install"
if [[ -d "$VISIT_DIR/bin" ]]; then
    export PATH="$VISIT_DIR/bin:$PATH"
    echo "[modules/visit.sh] Added: VisIt ($VISIT_DIR)"
else
    echo "[modules/visit.sh] WARNING: VisIt not built yet at $VISIT_DIR"
fi
_tvbs_add_rpm_deps "VisIt" "$_TVBS_HERE/Visit"

export TVBS_MOD_VISIT=1
unset VISIT_DIR
