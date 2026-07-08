#!/bin/bash
# patch-cmake-policy-minimum.sh
# Idempotent: add -DCMAKE_POLICY_VERSION_MINIMUM=3.5 to the shared CMAKE_ARGS
# block inside superbuild_add_project() (superbuild/cmake/SuperbuildMacros.cmake),
# so it applies to every sub-project built through the superbuild, not just
# one at a time as each old bundled C library hits the same wall.
#
# Root cause, hit on an actual stampede3 build (2026-07-08): CMake 3.27+
# removed compatibility with a project's own cmake_minimum_required(VERSION
# <x>) when x < 3.5 — a hard error, not a warning: "Compatibility with
# CMake < 3.5 has been removed from CMake." Several of the old bundled
# third-party C libraries this superbuild vendors (first hit: szip) declare
# exactly that. CMake's own error message names the fix directly ("add
# -DCMAKE_POLICY_VERSION_MINIMUM=3.5 to try configuring anyway") — this is a
# compatibility shim for interpreting the OLD project's cmake_minimum_required
# call, not a real functional change, so it's a no-op for any project whose
# own minimum is already >= 3.5.
#
# Usage: bash patch-cmake-policy-minimum.sh <path-to-paraview-superbuild-source>

set -e

SRC="${1:?Usage: patch-cmake-policy-minimum.sh <superbuild-source>}"
FILE="$SRC/superbuild/cmake/SuperbuildMacros.cmake"

if grep -q 'CMAKE_POLICY_VERSION_MINIMUM' "$FILE" 2>/dev/null; then
    echo "SuperbuildMacros.cmake: CMAKE_POLICY_VERSION_MINIMUM already present  [skip]"
elif grep -q '      -DCMAKE_EXPORT_NO_PACKAGE_REGISTRY:BOOL=ON$' "$FILE" 2>/dev/null; then
    sed -i 's|^      -DCMAKE_EXPORT_NO_PACKAGE_REGISTRY:BOOL=ON$|      -DCMAKE_EXPORT_NO_PACKAGE_REGISTRY:BOOL=ON\n      -DCMAKE_POLICY_VERSION_MINIMUM=3.5|' "$FILE"
    echo "SuperbuildMacros.cmake: CMAKE_POLICY_VERSION_MINIMUM added to shared CMAKE_ARGS  [OK]"
else
    echo "SuperbuildMacros.cmake: ERROR – could not find CMAKE_EXPORT_NO_PACKAGE_REGISTRY line to anchor the patch" >&2
    exit 1
fi
