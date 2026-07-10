#!/bin/bash
# paraview.sh — module wrapper for ParaView (GUI, no MPI).
# Usage: source modules/paraview.sh
#
# Pulls in modules/qt6.sh first — ParaView's GUI variant links against the
# promoted Qt6 install, same as VTK's GUI variant and VisIt.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/paraview.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_PARAVIEW:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/qt6.sh" || return 1
source "$_TVBS_HERE/modules/_common.sh"

_tvbs_add_install "ParaView (GUI)" "$_TVBS_HERE/Paraview/build/$SYSTEM/paraview-install"
_tvbs_add_rpm_deps "ParaView" "$_TVBS_HERE/Paraview"

export TVBS_MOD_PARAVIEW=1
