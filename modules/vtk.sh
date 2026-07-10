#!/bin/bash
# vtk.sh — module wrapper for standalone VTK (GUI: X11/GLX + Qt6, no MPI).
# Usage: source modules/vtk.sh
#
# Pulls in modules/qt6.sh first — same promoted Qt6 install ParaView uses.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/vtk.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_VTK:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/qt6.sh" || return 1
source "$_TVBS_HERE/modules/_common.sh"

_tvbs_add_install "VTK (GUI)" "$_TVBS_HERE/VTK/build/$SYSTEM/vtk-install"
_tvbs_add_rpm_deps "VTK" "$_TVBS_HERE/VTK"

export TVBS_MOD_VTK=1
