#!/usr/bin/python3
# patch-ospray-denoiser.py
# Idempotent patch: make OSPRay's OSPRAY_MODULE_DENOISER follow the
# superbuild's openimagedenoise_enabled flag instead of being hardcoded OFF.
#
# Usage (put this BEFORE the cmake call in pv.bld / pvo.bld):
#   python3 "$TREE/patch-ospray-denoiser.py" "$SRC"

import sys

if len(sys.argv) != 2:
    print("Usage: patch-ospray-denoiser.py <path-to-paraview-superbuild-source>")
    sys.exit(1)

SRC = sys.argv[1].rstrip("/")

OSPRAY_CMAKE = f"{SRC}/superbuild/projects/ospray.cmake"

with open(OSPRAY_CMAKE) as f:
    content = f.read()

OLD = "-DOSPRAY_MODULE_DENOISER:BOOL=OFF"
NEW = "-DOSPRAY_MODULE_DENOISER:BOOL=${openimagedenoise_enabled}"

if OLD in content:
    content = content.replace(OLD, NEW)
    with open(OSPRAY_CMAKE, "w") as f:
        f.write(content)
    print("ospray.cmake: OSPRAY_MODULE_DENOISER now follows openimagedenoise_enabled  [OK]")
elif NEW in content:
    print("ospray.cmake: already patched  [skip]")
else:
    print("ospray.cmake: ERROR – could not find OSPRAY_MODULE_DENOISER line")
    sys.exit(1)

print("Done.")
