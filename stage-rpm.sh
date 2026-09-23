#!/bin/bash
# stage-rpm.sh — Part 1 of the RPM packaging workflow: build each app's
# source tarball and stage it next to its spec file, ready to hand off.
#
# For each requested app: runs that project's own prep_for_rpm.sh (tars up
# the already-built install tree into <Project>/rpm-tarballs/), then copies
# the matching *-tar.spec into that same rpm-tarballs/ dir (plus this
# repo's own vis-apps.inc for qt6/paraview, which their specs now
# %include instead of hand-copying a compiler-selection case statement --
# see vis-apps.inc's own header). No rpmbuild, no incs/, no RPM topdir
# involved — this step only needs the completed build (build.sh) to
# already exist.
#
# Result: <Project>/rpm-tarballs/ is self-contained per app — tarball,
# spec, and (for qt6/paraview) vis-apps.inc, nothing else needed — copy it
# (scp/rsync) to whatever host builds the official RPMs. That host uses
# its own real RPM macro includes; it doesn't need this repo's incs/ (see
# package.sh's header comment for why incs/ isn't this repo's to ship).
#
# For a local sanity-check build instead of shipping elsewhere, see
# package.sh (Part 2) — it consumes exactly what this script staged.
#
# Usage:
#   bash stage-rpm.sh [qt6|paraview|vtk|visit|mesagl|all]
#   SYSTEM=ls6 bash stage-rpm.sh vtk        # override system detection
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── System detection (same as build.sh/package.sh) ─────────────────────────
if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
    else
        echo "ERROR: cannot detect TACC system from hostname ($HN)"
        echo "       Export SYSTEM=<frontera|ls6|stampede3|vista> and re-run."
        exit 1
    fi
fi
export SYSTEM
echo "[stage-rpm.sh] System : $SYSTEM"

APP="$(echo "${1:-all}" | tr '[:upper:]' '[:lower:]')"

# ── Generic build-tarball-then-stage-spec helper ────────────────────────────
# project_dir: e.g. "Qt6"          prep_arg: arg to that project's own
# tarball_name: e.g. "qt6"                    prep_for_rpm.sh, "" for none
# spec_file: e.g. "qt6-tar.spec"
stage_one() {
    local project_dir="$1" prep_arg="$2" tarball_name="$3" spec_file="$4"

    echo "[stage-rpm.sh]   prep_for_rpm.sh ${prep_arg:-(no arg)}"
    if ! (cd "$HERE/$project_dir" && bash prep_for_rpm.sh $prep_arg); then
        echo "[stage-rpm.sh]   FAILED: prep_for_rpm.sh $prep_arg"
        return 1
    fi

    local tarball="$HERE/$project_dir/rpm-tarballs/${tarball_name}-${SYSTEM}.tar.gz"
    if [[ ! -f "$tarball" ]]; then
        echo "[stage-rpm.sh]   ERROR: expected tarball not found: $tarball"
        echo "                  (prep_for_rpm.sh SKIPs silently if the app isn't built yet)"
        return 1
    fi

    cp "$HERE/$project_dir/$spec_file" "$HERE/$project_dir/rpm-tarballs/"
    echo "[stage-rpm.sh]   staged: $tarball"
    echo "[stage-rpm.sh]   staged: $HERE/$project_dir/rpm-tarballs/$spec_file"
}

# Both stage_qt6/stage_paraview also copy vis-apps.inc into rpm-tarballs/:
# qt6-tar.spec, paraview6-tar.spec, and paraview6-osmesa-tar.spec all
# %include it now instead of each carrying their own hand-copied compiler-
# selection case statement (see vis-apps.inc's own header). visit/vtk
# don't %include it, so stage_vtk/stage_visit below don't copy it.
stage_qt6() {
    echo "[stage-rpm.sh] === Qt6 ($SYSTEM) ==="
    stage_one Qt6 "" qt6 qt6-tar.spec || return 1
    cp "$HERE/vis-apps.inc" "$HERE/Qt6/rpm-tarballs/"
    echo "[stage-rpm.sh]   staged: $HERE/Qt6/rpm-tarballs/vis-apps.inc"
}

stage_paraview() {
    echo "[stage-rpm.sh] === Paraview ($SYSTEM) ==="
    local rc=0
    stage_one Paraview paraview paraview-install paraview6-tar.spec || rc=1
    stage_one Paraview paraview-osmesa paraview-osmesa-install paraview6-osmesa-tar.spec || rc=1
    cp "$HERE/vis-apps.inc" "$HERE/Paraview/rpm-tarballs/"
    echo "[stage-rpm.sh]   staged: $HERE/Paraview/rpm-tarballs/vis-apps.inc"
    return $rc
}

stage_vtk() {
    echo "[stage-rpm.sh] === VTK ($SYSTEM) ==="
    local rc=0
    stage_one VTK vtk vtk-install vtk-tar.spec || rc=1
    stage_one VTK vtk-osmesa vtk-osmesa-install vtk-osmesa-tar.spec || rc=1
    return $rc
}

stage_visit() {
    echo "[stage-rpm.sh] === Visit ($SYSTEM) ==="
    stage_one Visit "" visit-install visit-tar.spec
}

stage_mesagl() {
    echo "[stage-rpm.sh] === MesaGL ($SYSTEM) ==="
    stage_one MesaGL "" mesagl mesagl-tar.spec
}

RC=0
case "$APP" in
    qt6)      stage_qt6      || RC=1 ;;
    paraview) stage_paraview || RC=1 ;;
    vtk)      stage_vtk      || RC=1 ;;
    visit)    stage_visit    || RC=1 ;;
    mesagl)   stage_mesagl   || RC=1 ;;
    all)
        stage_qt6;      [[ $? -ne 0 ]] && RC=1
        stage_paraview; [[ $? -ne 0 ]] && RC=1
        stage_vtk;      [[ $? -ne 0 ]] && RC=1
        stage_visit;    [[ $? -ne 0 ]] && RC=1
        # MesaGL is Frontera-only -- only stage it there, same reasoning as
        # top-level build.sh's "all" path.
        if [[ "$SYSTEM" == "frontera" ]]; then
            stage_mesagl; [[ $? -ne 0 ]] && RC=1
        fi
        ;;
    *)
        echo "Usage: $0 [qt6|paraview|vtk|visit|mesagl|all]"
        exit 1
        ;;
esac

echo ""
echo "[stage-rpm.sh] Done: $SYSTEM/$APP (exit $RC)"
exit $RC
