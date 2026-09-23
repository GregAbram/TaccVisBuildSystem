#!/bin/bash
# status.sh — top-level status dispatcher for TaccVisBuildSystem
#
# Delegates to each submodule's own status.sh, which already reports across all
# four TACC systems in one run (no per-system filtering needed here).
#
# Usage: bash status.sh [qt6|paraview|visit|vtk|all]
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$(echo "${1:-all}" | tr '[:upper:]' '[:lower:]')"

status_qt6() {
    echo ""
    echo "== Qt6 =="
    if [[ -f "$HERE/Qt6/status.sh" ]]; then
        (cd "$HERE/Qt6" && bash status.sh)
    else
        echo "  ERROR: Qt6/status.sh not found"
    fi
}

status_paraview() {
    echo ""
    echo "== Paraview =="
    if [[ -f "$HERE/Paraview/status.sh" ]]; then
        (cd "$HERE/Paraview" && bash status.sh)
    else
        echo "  ERROR: Paraview/status.sh not found"
    fi
}

status_visit() {
    echo ""
    echo "== Visit =="
    if [[ -f "$HERE/Visit/status.sh" ]]; then
        (cd "$HERE/Visit" && bash status.sh)
    else
        echo "  ERROR: Visit/status.sh not found"
    fi
}

status_vtk() {
    echo ""
    echo "== VTK =="
    if [[ -f "$HERE/VTK/status.sh" ]]; then
        (cd "$HERE/VTK" && bash status.sh)
    else
        echo "  ERROR: VTK/status.sh not found"
    fi
}

status_mesagl() {
    echo ""
    echo "== MesaGL (Frontera only) =="
    if [[ -f "$HERE/MesaGL/status.sh" ]]; then
        (cd "$HERE/MesaGL" && bash status.sh)
    else
        echo "  ERROR: MesaGL/status.sh not found"
    fi
}

case "$APP" in
    qt6)      status_qt6 ;;
    paraview) status_paraview ;;
    visit)    status_visit ;;
    vtk)      status_vtk ;;
    mesagl)   status_mesagl ;;
    all)
        status_qt6
        status_paraview
        status_visit
        status_vtk
        status_mesagl
        ;;
    *)
        echo "Usage: $0 [qt6|paraview|visit|vtk|mesagl|all]"
        exit 1
        ;;
esac
echo ""
