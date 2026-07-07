#!/usr/bin/env python3
# patch-ispc-aarch64.py
# Idempotent patch for Vista (aarch64) ispc/ospray support in the
# paraview-superbuild source tree.  Safe to run multiple times.
#
# Usage (put this BEFORE the cmake call in your configure wrapper):
#   python3 "$SCRIPT_DIR/patch-ispc-aarch64.py" "$SRC"
#
# Patches three files in $SRC:
#   1. superbuild/versions.cmake      – add aarch64 branch to the Linux else()
#                                       block and use ${ispc_1.21.0_url} in
#                                       SELECT 2.12.0
#   2. superbuild/projects/ispc.cmake – exclude aarch64 from ispc_fix_lib64
#   3. superbuild/projects/ospray.cmake – remove openimagedenoise from ospray
#                                         DEPENDS and disable denoiser module
#                                         (OIDN uses x86-only cpuid intrinsic)

import sys, re

if len(sys.argv) != 2:
    print("Usage: patch-ispc-aarch64.py <path-to-paraview-superbuild-source>")
    sys.exit(1)

SRC = sys.argv[1].rstrip("/")

# -----------------------------------------------------------------------
# Patch 1: superbuild/versions.cmake
# -----------------------------------------------------------------------
VERSIONS = f"{SRC}/superbuild/versions.cmake"

with open(VERSIONS) as f:
    content = f.read()

# ---- 1a. Replace the Linux else()...endif() block ----
OLD_ELSE = (
    'else()\n'
    '  set(ispc_1.16.1_suffix "linux.tar.gz")\n'
    '  set(ispc_1.21.0_suffix "linux-oneapi.tar.gz")\n'
    '  set(ispc_1.16.1_md5 4665c577541003e31c8ce0afd64b6952)\n'
    '  set(ispc_1.21.0_md5 2e6a06ee73e5bb5542648295b9c93ada)\n'
    'endif()'
)

NEW_ELSE = (
    'else()\n'
    '  if (CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64")\n'
    '    set(ispc_1.21.0_suffix "linux.aarch64.tar.gz")\n'
    '    set(ispc_1.21.0_md5 5819aa073bbe8b0e9bd7fda69cfd3d43)\n'
    '    set(ispc_1.21.0_url "https://github.com/ispc/ispc/releases/download/v1.21.0/ispc-v1.21.0-linux.aarch64.tar.gz")\n'
    '  else()\n'
    '    set(ispc_1.16.1_suffix "linux.tar.gz")\n'
    '    set(ispc_1.21.0_suffix "linux-oneapi.tar.gz")\n'
    '    set(ispc_1.16.1_md5 4665c577541003e31c8ce0afd64b6952)\n'
    '    set(ispc_1.21.0_md5 2e6a06ee73e5bb5542648295b9c93ada)\n'
    '    set(ispc_1.21.0_url "https://www.paraview.org/files/dependencies/ispc-v1.21.0-${ispc_1.21.0_suffix}")\n'
    '  endif()\n'
    'endif()'
)

if OLD_ELSE in content:
    content = content.replace(OLD_ELSE, NEW_ELSE)
    print("versions.cmake: replaced Linux else()...endif() block  [OK]")
elif NEW_ELSE in content:
    print("versions.cmake: Linux else()...endif() block already patched  [skip]")
else:
    print("versions.cmake: ERROR – could not find target Linux else()...endif() block")
    sys.exit(1)

# ---- 1b. Replace the SELECT 2.12.0 URL to use the variable ----
OLD_URL = '    URL     "https://www.paraview.org/files/dependencies/ispc-v1.21.0-${ispc_1.21.0_suffix}"'
NEW_URL = '    URL     "${ispc_1.21.0_url}"'

if OLD_URL in content:
    content = content.replace(OLD_URL, NEW_URL)
    print("versions.cmake: replaced SELECT 2.12.0 URL  [OK]")
elif NEW_URL in content:
    print("versions.cmake: SELECT 2.12.0 URL already patched  [skip]")
else:
    print("versions.cmake: ERROR – could not find SELECT 2.12.0 URL line")
    sys.exit(1)

with open(VERSIONS, "w") as f:
    f.write(content)

# -----------------------------------------------------------------------
# Patch 2: superbuild/projects/ispc.cmake
# -----------------------------------------------------------------------
ISPC_CMAKE = f"{SRC}/superbuild/projects/ispc.cmake"

with open(ISPC_CMAKE) as f:
    content2 = f.read()

OLD_FIX = (
    'if (UNIX AND NOT APPLE)\n'
    '  set(ispc_fix_lib64 1)\n'
    'endif ()'
)
NEW_FIX = (
    'if (UNIX AND NOT APPLE AND NOT CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64")\n'
    '  set(ispc_fix_lib64 1)\n'
    'endif ()'
)

if OLD_FIX in content2:
    content2 = content2.replace(OLD_FIX, NEW_FIX)
    print("ispc.cmake: excluded aarch64 from ispc_fix_lib64  [OK]")
    with open(ISPC_CMAKE, "w") as f:
        f.write(content2)
elif NEW_FIX in content2:
    print("ispc.cmake: aarch64 exclusion already in place  [skip]")
else:
    print("ispc.cmake: ERROR – could not find ispc_fix_lib64 block")
    sys.exit(1)

# -----------------------------------------------------------------------
# Patch 3: superbuild/projects/ospray.cmake
# Remove openimagedenoise from ospray DEPENDS and disable denoiser module.
# OIDN uses x86-only cpuid intrinsics and cannot be built on aarch64.
# -----------------------------------------------------------------------
OSPRAY_CMAKE = f"{SRC}/superbuild/projects/ospray.cmake"

with open(OSPRAY_CMAKE) as f:
    content3 = f.read()

# ---- 3a. Remove openimagedenoise from DEPENDS ----
OLD_DEPENDS = '    ispc tbb cxx11 embree ospraymaterials openimagedenoise rkcommon openvkl'
NEW_DEPENDS = '    ispc tbb cxx11 embree ospraymaterials rkcommon openvkl'

if OLD_DEPENDS in content3:
    content3 = content3.replace(OLD_DEPENDS, NEW_DEPENDS)
    print("ospray.cmake: removed openimagedenoise from DEPENDS  [OK]")
elif NEW_DEPENDS in content3:
    print("ospray.cmake: openimagedenoise already removed from DEPENDS  [skip]")
else:
    print("ospray.cmake: ERROR – could not find expected DEPENDS line")
    sys.exit(1)

# ---- 3b. Disable OSPRAY_MODULE_DENOISER ----
# The denoiser patch may have already set this to ${openimagedenoise_enabled};
# on aarch64 OIDN is disabled so that evaluates to OFF — either form is fine.
OLD_DENOISER = '    -DOSPRAY_MODULE_DENOISER:BOOL=ON'
ALT_DENOISER = '    -DOSPRAY_MODULE_DENOISER:BOOL=${openimagedenoise_enabled}'
NEW_DENOISER = '    -DOSPRAY_MODULE_DENOISER:BOOL=OFF'

if OLD_DENOISER in content3:
    content3 = content3.replace(OLD_DENOISER, NEW_DENOISER)
    print("ospray.cmake: disabled OSPRAY_MODULE_DENOISER  [OK]")
elif NEW_DENOISER in content3 or ALT_DENOISER in content3:
    print("ospray.cmake: OSPRAY_MODULE_DENOISER already disabled or conditional  [skip]")
else:
    print("ospray.cmake: ERROR – could not find OSPRAY_MODULE_DENOISER line")
    sys.exit(1)

with open(OSPRAY_CMAKE, "w") as f:
    f.write(content3)

# -----------------------------------------------------------------------
# Patch 4: projects/unix/paraview.bundle.unix.cmake
# _8 and _16 openvkl SIMD variants don't exist on aarch64 (128-bit NEON only)
# -----------------------------------------------------------------------
BUNDLE_CMAKE = f"{SRC}/projects/unix/paraview.bundle.unix.cmake"

with open(BUNDLE_CMAKE) as f:
    content4 = f.read()

OLD_VKL = (
    '    list(APPEND extra_libraries\n'
    '      openvkl_module_cpu_device_4\n'
    '      openvkl_module_cpu_device_8\n'
    '      openvkl_module_cpu_device_16)\n'
)
NEW_VKL = (
    '    list(APPEND extra_libraries\n'
    '      openvkl_module_cpu_device_4)\n'
    '    if (NOT CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm64")\n'
    '      list(APPEND extra_libraries\n'
    '        openvkl_module_cpu_device_8\n'
    '        openvkl_module_cpu_device_16)\n'
    '    endif ()\n'
)

if OLD_VKL in content4:
    content4 = content4.replace(OLD_VKL, NEW_VKL)
    print("paraview.bundle.unix.cmake: guarded _8/_16 openvkl libs for aarch64  [OK]")
    with open(BUNDLE_CMAKE, "w") as f:
        f.write(content4)
elif NEW_VKL in content4:
    print("paraview.bundle.unix.cmake: openvkl aarch64 guard already in place  [skip]")
else:
    print("paraview.bundle.unix.cmake: ERROR – could not find openvkl_module_cpu_device_4 block")
    sys.exit(1)

# -----------------------------------------------------------------------
# Patch 5: projects/unix/paraview.bundle.unix.cmake
# ospray_module_denoiser requires OIDN which is disabled on aarch64
# -----------------------------------------------------------------------
OLD_DENOISER_BUNDLE = (
    'if (ospray_enabled)\n'
    '  list(APPEND extra_libraries\n'
    '    ospray_module_denoiser)\n'
    '  if (ospray_SOURCE_SELECTION STREQUAL "2.12.0")\n'
)
NEW_DENOISER_BUNDLE = (
    'if (ospray_enabled)\n'
    '  if (openimagedenoise_enabled)\n'
    '    list(APPEND extra_libraries\n'
    '      ospray_module_denoiser)\n'
    '  endif ()\n'
    '  if (ospray_SOURCE_SELECTION STREQUAL "2.12.0")\n'
)

if OLD_DENOISER_BUNDLE in content4:
    content4 = content4.replace(OLD_DENOISER_BUNDLE, NEW_DENOISER_BUNDLE)
    print("paraview.bundle.unix.cmake: guarded ospray_module_denoiser behind openimagedenoise_enabled  [OK]")
    with open(BUNDLE_CMAKE, "w") as f:
        f.write(content4)
elif NEW_DENOISER_BUNDLE in content4:
    print("paraview.bundle.unix.cmake: ospray_module_denoiser guard already in place  [skip]")
else:
    print("paraview.bundle.unix.cmake: ERROR – could not find ospray_module_denoiser block")
    sys.exit(1)

print("All patches done.")
