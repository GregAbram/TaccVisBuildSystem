#!/bin/bash
# patch-ospray-denoiser.sh
# Idempotent: make OSPRay's OSPRAY_MODULE_DENOISER follow openimagedenoise_enabled.
# Usage: bash patch-ospray-denoiser.sh <path-to-paraview-superbuild-source>

SRC="${1:?Usage: patch-ospray-denoiser.sh <superbuild-source>}"
FILE="$SRC/superbuild/projects/ospray.cmake"

# Patch 1: make OSPRAY_MODULE_DENOISER follow openimagedenoise_enabled
if grep -q 'OSPRAY_MODULE_DENOISER:BOOL=OFF' "$FILE" 2>/dev/null; then
    sed -i 's|OSPRAY_MODULE_DENOISER:BOOL=OFF|OSPRAY_MODULE_DENOISER:BOOL=${openimagedenoise_enabled}|' "$FILE"
    echo "ospray.cmake: OSPRAY_MODULE_DENOISER now follows openimagedenoise_enabled  [OK]"
elif grep -q 'OSPRAY_MODULE_DENOISER:BOOL=\${openimagedenoise_enabled}' "$FILE" 2>/dev/null; then
    echo "ospray.cmake: patch 1 already applied  [skip]"
else
    echo "ospray.cmake: ERROR – could not find OSPRAY_MODULE_DENOISER line" >&2
    exit 1
fi

# Patch 2: add openimagedenoise to DEPENDS_OPTIONAL so it builds before ospray configures
if grep -q 'DEPENDS_OPTIONAL openimagedenoise' "$FILE" 2>/dev/null; then
    echo "ospray.cmake: patch 2 already applied  [skip]"
elif grep -q 'DEPENDS_OPTIONAL ospraymodulempi' "$FILE" 2>/dev/null; then
    sed -i 's|DEPENDS_OPTIONAL ospraymodulempi|DEPENDS_OPTIONAL openimagedenoise ospraymodulempi|' "$FILE"
    echo "ospray.cmake: openimagedenoise added to DEPENDS_OPTIONAL  [OK]"
else
    echo "ospray.cmake: ERROR – could not find DEPENDS_OPTIONAL line" >&2
    exit 1
fi
