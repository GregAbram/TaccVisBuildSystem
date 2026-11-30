# vis-apps.inc — shared per-system compiler-selection table for TACC's
# visualization tar-based RPM specs.
#
# Included inside the install section (after $TACC_SYSTEM is set) by
# paraview6-tar.spec and paraview6-osmesa-tar.spec -- both need the
# same answer to "which compiler module (or already-loaded ABI-compatible
# alternate) satisfies this package's gcc/13.2.0-built runtime dependency
# (libstdc++/libgcc_s/libssp)". Previously three hand-copied case
# statements that had to be kept in sync by hand; this is the single
# source of truth instead.
#
# Sets $VISAPPS_COMPILER (the compiler module to load if nothing suitable
# is already loaded) and $VISAPPS_COMPILER_ISLOADED_CHECK (a Lua
# isloaded()-based boolean expression used to skip that load when an
# already-loaded compiler already covers the need via a strict ABI-superset
# libstdc++ -- see Paraview/RPM-PACKAGING-NOTES.md).
#
# 2026-09-25: qt6-tar.spec no longer uses this -- qt6 (like vtk) is now
# RPM-built into each compiler tree, which makes a compiler guard
# unnecessary. ParaView is installed in a single tree per system, so under
# the same logic its guard here can never fire either (gcc/13.2.0 is
# always loaded when its modulefile is visible) -- harmless, but a
# candidate for removal. Except on vista, where both ParaView variants
# live in the gcc14 tree (2026-10-06) and their specs skip this guard
# instead -- there it would swap gcc/14.2.0 users to 13.2.0.
#
# NOT used by visit-tar.spec: VisIt's own per-system runtime-module set
# (RUNTIME_MODULES) solves a different problem -- replicating the exact
# toolchain each system's VisIt was actually built with (which genuinely
# varies, unlike Qt6/ParaView/VTK's uniform gcc/13.2.0), not "one uniform
# build plus ABI-compatible-alternate detection". Forcing it into this
# table would be the wrong abstraction.
case $TACC_SYSTEM in
  frontera)  VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
  # ls6 (2026-11-09): same as stampede3 -- both ParaView variants live in
  # intel24 (built with intel/24.1's gcc 13.2.0 backend).
  ls6)       VISAPPS_COMPILER="intel/24.1"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("intel/24.1")' ;;
  # stampede3 (2026-10-23): both ParaView variants live in the intel24 tree
  # (built with intel/24.0's gcc 13.2.0 backend), so intel/24.0 is the
  # compiler; a gcc/13.2.0 fallback would swap it out and hide the package.
  stampede3) VISAPPS_COMPILER="intel/24.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("intel/24.0")' ;;
  vista)     VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
esac
