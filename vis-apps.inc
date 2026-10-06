# vis-apps.inc — shared per-system compiler-selection table for TACC's
# visualization tar-based RPM specs.
#
# %include'd inside PERCENTinstall (after $TACC_SYSTEM is set) by qt6-tar.spec,
# paraview6-tar.spec, and paraview6-osmesa-tar.spec -- all three need the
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
# libstdc++ -- see qt6-tar.spec's own comment for the full reasoning, and
# Paraview/RPM-PACKAGING-NOTES.md).
#
# NOT used by visit-tar.spec: VisIt's own per-system runtime-module set
# (RUNTIME_MODULES) solves a different problem -- replicating the exact
# toolchain each system's VisIt was actually built with (which genuinely
# varies, unlike Qt6/ParaView/VTK's uniform gcc/13.2.0), not "one uniform
# build plus ABI-compatible-alternate detection". Forcing it into this
# table would be the wrong abstraction.
case $TACC_SYSTEM in
  frontera)  VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
  ls6)       VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0") or isloaded("intel/24.1")' ;;
  stampede3) VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0") or isloaded("intel/26.0")' ;;
  vista)     VISAPPS_COMPILER="gcc/13.2.0"; VISAPPS_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
esac
