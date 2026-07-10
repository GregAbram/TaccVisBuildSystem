#!/bin/bash
# qt6.sh — module wrapper for the promoted Qt6 install.
# Usage: source modules/qt6.sh
#   SYSTEM=stampede3 source modules/qt6.sh   # override hostname detection
#
# Sourced automatically by paraview.sh/vtk.sh/visit.sh — the variants that
# link against this promoted Qt6 rather than building their own. Safe to
# source directly, or more than once (no-ops after the first load).

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/qt6.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_QT6:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/_common.sh"
_tvbs_detect_system || return 1
echo "[modules/qt6.sh] System: $SYSTEM"

# Same compiler/MPI module stack every install here was built against.
ENVFILE="$_TVBS_HERE/Paraview/$SYSTEM/$SYSTEM.env"
[[ -f "$ENVFILE" ]] && source "$ENVFILE"

_tvbs_add_install "Qt6" "$_TVBS_HERE/Qt6/build/$SYSTEM/qt6"

# Promoted Qt6's xcb platform plugin (libQt6XcbQpa.so) needs several
# xcb-util libraries (libxcb-cursor, -icccm, -image, -keysyms,
# -render-util) that aren't standard OS packages on any of these systems —
# fetched by Qt6's own setup_deps.sh from AppStream/EPEL just to build the
# xcb plugin, but never bundled into qt6/ itself. Stopgap until these are
# real system RPMs.
_tvbs_add_rpm_deps "Qt6" "$_TVBS_HERE/Qt6"

export TVBS_MOD_QT6=1
unset ENVFILE
