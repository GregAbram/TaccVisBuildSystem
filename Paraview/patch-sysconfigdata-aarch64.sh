#!/bin/bash
# patch-sysconfigdata-aarch64.sh
# Idempotent: add _sysconfigdata__linux_aarch64-linux-gnu to the hardcoded
# stdlib module list in common-superbuild's
# superbuild/projects/python3.functions.cmake
# (superbuild_install_superbuild_python3()), which decides which of the
# superbuild-built Python's stdlib modules get copied into the install tree.
# Upstream only lists the x86_64 and darwin variants, so on vista (aarch64)
# the module is built (paraview_build/install/lib/python3.12/) but never
# installed. Without it anything calling sysconfig.get_config_var() dies with
# "ModuleNotFoundError: No module named '_sysconfigdata__linux_aarch64-linux-gnu'"
# -- confirmed on vista (2026-10-06): `import scipy` fails that way
# (scipy/_lib/_testutils.py), and so does running pip under pvpython.
# Harmless on x86_64 systems: a listed module that doesn't exist is skipped.
#
# Usage: bash patch-sysconfigdata-aarch64.sh <path-to-paraview-superbuild-source>

set -e

SRC="${1:?Usage: patch-sysconfigdata-aarch64.sh <superbuild-source>}"
FILE="$SRC/superbuild/projects/python3.functions.cmake"

if grep -q '^    _sysconfigdata__linux_aarch64-linux-gnu$' "$FILE" 2>/dev/null; then
    echo "python3.functions.cmake: aarch64 _sysconfigdata already listed  [skip]"
elif grep -q '^    _sysconfigdata__linux_x86_64-linux-gnu$' "$FILE" 2>/dev/null; then
    sed -i 's/^    _sysconfigdata__linux_x86_64-linux-gnu$/&\n    _sysconfigdata__linux_aarch64-linux-gnu/' "$FILE"
    echo "python3.functions.cmake: aarch64 _sysconfigdata added  [OK]"
else
    echo "python3.functions.cmake: ERROR – could not find x86_64 _sysconfigdata line to anchor the patch" >&2
    exit 1
fi
