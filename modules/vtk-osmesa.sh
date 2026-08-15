#!/bin/bash
# vtk-osmesa.sh — module wrapper for standalone VTK (OSMesa, headless).
# Usage: source modules/vtk-osmesa.sh
#
# Headless (built with VTK_GROUP_ENABLE_Qt=NO) — does NOT pull in
# modules/qt6.sh. libOSMesa.so is dlopen'd by VTK at runtime; standardized
# on VisIt's own private Mesa 17.3.9 build across all four systems (see
# VTK/NOTES.md) — requires VisIt to have already been built on this system.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "[modules/vtk-osmesa.sh] ERROR: must be sourced, not executed"
    exit 1
fi
[[ -n "${TVBS_MOD_VTK_OSMESA:-}" ]] && return 0

_TVBS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$_TVBS_HERE/modules/_common.sh"
_tvbs_detect_system || return 1
echo "[modules/vtk-osmesa.sh] System: $SYSTEM"

# Same compiler/MPI module stack every install here was built against.
ENVFILE="$_TVBS_HERE/Paraview/$SYSTEM/$SYSTEM.env"
[[ -f "$ENVFILE" ]] && source "$ENVFILE"

_tvbs_add_install "VTK (OSMesa)" "$_TVBS_HERE/VTK/build/$SYSTEM/vtk-osmesa-install"
_tvbs_add_rpm_deps "VTK" "$_TVBS_HERE/VTK"

# Must match VTK/prep_for_rpm.sh's own MESA_ARCH case -- see its comment
# for why stampede3/ls6 changed (2026-08-15, VisIt's own compiler moved).
case "$SYSTEM" in
    vista)      MESA_ARCH="linux-aarch64_gcc-13.2" ;;
    stampede3)  MESA_ARCH="linux-x86_64_gcc-16.1" ;;
    *)          MESA_ARCH="linux-x86_64_gcc-13.2" ;;
esac
_tvbs_add_install "VisIt Mesa (libOSMesa.so)" "$_TVBS_HERE/Visit/build/$SYSTEM/third_party/mesagl/17.3.9/$MESA_ARCH"
_tvbs_add_install "VisIt LLVM (Mesa dep)" "$_TVBS_HERE/Visit/build/$SYSTEM/third_party/llvm/6.0.1/$MESA_ARCH"

export TVBS_MOD_VTK_OSMESA=1
unset ENVFILE MESA_ARCH
