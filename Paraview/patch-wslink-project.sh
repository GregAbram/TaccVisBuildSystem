#!/bin/bash
# patch-wslink-project.sh
# Idempotent: add pythonwslinkasync to paraview-superbuild's own hardcoded
# project allowlist (CMakeLists.txt's superbuild_find_projects() function),
# so -DENABLE_pythonwslinkasync=ON actually does something instead of
# silently being ignored ("CMake Warning: Manually-specified variables were
# not used by the project"). The project's own .cmake definition already
# exists in the shared common-superbuild submodule
# (superbuild/projects/pythonwslinkasync.cmake) and is never touched here —
# only paraview-superbuild's own curated project list needs it added so
# that file actually gets discovered/processed at all. Confirmed via an
# actual stampede3 build (2026-07-08): -DENABLE_paraviewweb=ON worked fine
# because paraviewweb/paraviewwebglance are both already on this list, but
# pythonwslinkasync (needed for the actual wslink Python package ParaViewWeb
# uses to talk to a browser client) is not. Its DEPENDS (pythonsetuptools,
# pythonaiohttp) are already on the list, so no other additions are needed.
#
# Usage: bash patch-wslink-project.sh <path-to-paraview-superbuild-source>

set -e

SRC="${1:?Usage: patch-wslink-project.sh <superbuild-source>}"
FILE="$SRC/CMakeLists.txt"

if grep -q '^    pythonwslinkasync$' "$FILE" 2>/dev/null; then
    echo "CMakeLists.txt: pythonwslinkasync already in project list  [skip]"
elif grep -q '^    pythonwheel$' "$FILE" 2>/dev/null; then
    sed -i 's/^    pythonwheel$/    pythonwheel\n    pythonwslinkasync/' "$FILE"
    echo "CMakeLists.txt: pythonwslinkasync added to project list  [OK]"
else
    echo "CMakeLists.txt: ERROR – could not find pythonwheel line to anchor the patch" >&2
    exit 1
fi
