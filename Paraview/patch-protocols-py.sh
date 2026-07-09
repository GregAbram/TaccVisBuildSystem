#!/bin/bash
# patch-protocols-py.sh
# Idempotent: fix a crash in paraview/web/protocols.py's stillRender()
# (Web/Python/paraview/web/protocols.py in ParaView's own source, installed
# verbatim as lib/python*/site-packages/paraview/web/protocols.py).
#
# Root cause, confirmed against the actual paraview_SOURCE_SELECTION=6.1.1
# source: stillRender() unconditionally does
#   reply["memsize"] = reply_image.GetDataSize() if reply_image else 0
# but reply_image comes from one of two branches selected a few lines above
# by self.decode: app.StillRenderToString() (a plain Python str, no
# GetDataSize) when self.decode is True, or app.StillRenderToBuffer() (a VTK
# buffer object that does have GetDataSize) when False. Any ParaViewWeb
# server using decode=True (the ParaViewWebPublishImageDelivery class
# default) crashes on every render:
#   AttributeError: 'str' object has no attribute 'GetDataSize'
# Confirmed via a real wslink client round-trip against this exact build
# (2026-07-09): decode=False doesn't crash, but StillRenderToBuffer's output
# turns out to itself be base64 text (not real binary, despite the "Buffer"
# name) — so decode=True + this fix is the correct, working code path, not
# just a crash workaround.
#
# This patches the *install tree's* copy (not the mid-build superbuild
# source), since it's a plain .py file copied verbatim by `make install`
# every time regardless of staleness — patching post-install is simpler and
# just as durable as patching the ExternalProject source, and matches how
# prep_for_rpm.sh already operates on completed install trees rather than
# hooking into the superbuild's own CMake-level patch macros.
#
# Usage: bash patch-protocols-py.sh <path-to-paraview-install-or-osmesa-install>

set -e

INSTALL_DIR="${1:?Usage: patch-protocols-py.sh <paraview-install-dir>}"
FILE=$(find "$INSTALL_DIR" -path '*/site-packages/paraview/web/protocols.py' 2>/dev/null | head -1)

if [[ -z "$FILE" ]]; then
    echo "patch-protocols-py.sh: SKIP - protocols.py not found under $INSTALL_DIR (paraviewweb not enabled, or not built yet)"
    exit 0
fi

if grep -q 'if self.decode:$' "$FILE" && grep -A2 'reply\["memsize"\] = len(reply_image)' "$FILE" >/dev/null 2>&1; then
    echo "protocols.py: memsize GetDataSize fix already present  [skip]"
elif grep -q '^        reply\["memsize"\] = reply_image.GetDataSize() if reply_image else 0$' "$FILE"; then
    sed -i 's|^        reply\["memsize"\] = reply_image.GetDataSize() if reply_image else 0$|        if self.decode:\n            reply["memsize"] = len(reply_image) if reply_image else 0\n        else:\n            reply["memsize"] = reply_image.GetDataSize() if reply_image else 0|' "$FILE"
    echo "protocols.py: memsize GetDataSize fix applied  [OK]"
else
    echo "protocols.py: ERROR - could not find the memsize line to anchor the patch" >&2
    exit 1
fi
