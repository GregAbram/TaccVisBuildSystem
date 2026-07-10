#!/bin/bash
# paraview-osmesa.sh — module wrapper for ParaView (OSMesa/MPI, no GUI).
# Usage: source modules/paraview-osmesa.sh
#
# Headless (built with ENABLE_qt=OFF) — does NOT pull in modules/qt6.sh.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/paraview-osmesa.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_PARAVIEW_OSMESA:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/_common.sh"
_tvbs_detect_system || return 1
echo "[modules/paraview-osmesa.sh] System: $SYSTEM"

# Same compiler/MPI module stack every install here was built against.
ENVFILE="$_TVBS_HERE/Paraview/$SYSTEM/$SYSTEM.env"
[[ -f "$ENVFILE" ]] && source "$ENVFILE"

_tvbs_add_install "ParaView (OSMesa)" "$_TVBS_HERE/Paraview/build/$SYSTEM/paraview-osmesa-install"
_tvbs_add_rpm_deps "ParaView" "$_TVBS_HERE/Paraview"

export TVBS_MOD_PARAVIEW_OSMESA=1
unset ENVFILE
