#
# Greg Abram
# 2026-07-10
#
# Qt 6.8.3 install for TACC systems — tar-based, shared build/runtime
# dependency for paraview/vtk/visit.
#
# Installs a pre-built tarball produced by this repo's own qt6.bld +
# prep_for_rpm.sh (see prep_for_rpm.sh's header for what it already
# handles: bundling the rpm2cpio xcb-util/xkbcommon-x11 deps into lib/,
# and a defensive $ORIGIN-RPATH backfill on those newly-bundled libs).
# Qt6's own core install is already fully $ORIGIN-relocatable (checked
# 2026-07-10 via readelf -- 0 files with no RUNPATH, all $ORIGIN-relative,
# no /work-tainted absolute entries), so unlike Paraview/Visit's specs,
# there's no clean_rpaths() step needed here at PERCENTinstall time.
#
# What IS needed here, unlike Paraview/Visit: Qt6's pkg-config (.pc) and
# qmake (.prl) files, plus one CMake bootstrap file, bake in an absolute
# prefix= (or -L"...") from wherever qt6.bld happened to build. CMake-based
# consumers (ParaView/VTK's -DQt6_DIR=.../lib/cmake/Qt6) don't need this --
# Qt6*Config.cmake already computes its own prefix relative to
# CMAKE_CURRENT_LIST_DIR -- but pkg-config/qmake-based consumers do. Same
# technique Qt6/relocate.sh uses (derive the old prefix from an existing
# file's own content, don't assume it), but that script assumes the
# standard Qt6/build/$system/qt6 repo layout at the target, which this
# RPM's flat %{INSTALL_DIR} doesn't have -- so PERCENTinstall below is a
# self-contained equivalent instead of calling relocate.sh directly.
#
# Unlike Paraview/Visit's tar specs, this modulefile DOES set
# LD_LIBRARY_PATH: Qt6 is a shared dependency other packages (vtk) link
# against without bundling their own copy, relying on Qt6's own
# $ORIGIN-relative RPATH for Qt6's *own* binaries, but needing
# LD_LIBRARY_PATH for anyone *else's* binaries to find libQt6*.so at all
# (see VTK/vtk-tar.spec's modulefile, which load()s this module for
# exactly that reason).
#
# Build the tarball first:
#   cd TaccVisBuildSystem/Qt6 && bash build.sh   # if not already built
#   bash prep_for_rpm.sh
#   cp rpm-tarballs/qt6-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
#
# Typical Command-Line Example:
# ./build_rpm.sh qt6-tar.spec

Summary: Qt 6.8.3 install

# Give the package a base name
%define pkg_base_name qt6
%define MODULE_VAR    QT6

# Create some macros (spec file variables)
%define major_version 6
%define minor_version 8
%define micro_version 3

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc

# Deliberately NOT %include compiler-defines.inc, unlike Paraview/VTK's
# tar specs: that include is what causes comp_fam_ver to get defined,
# which name-defines-noreloc.inc uses to nest this package's modulefile
# under a specific compiler's MODULEPATH tier (e.g. gcc13_2/modulefiles/qt6).
# Qt6 needs to be reachable regardless of which compiler an application
# built against it (paraview: gcc13.2, visit on ls6/stampede3: intel19/
# intel240) currently has loaded, so it must sit at the top level
# (compiler-and-MPI-independent) instead. Its own compiler-runtime need
# is handled inside the modulefile body itself, not by tree placement --
# see the load(...) block below.

# Which TACC system this tarball/RPM is for -- defaults to the build host's
# own hostname (matching the hostname-sniffing already done at PERCENTinstall
# time in the osmesa/VisIt specs), overridable via --define 'tacc_system
# <system>' if building somewhere that doesn't self-identify cleanly, or
# deliberately packaging a tarball built on a different host.
%{!?tacc_system: %define tacc_system %(H=$(hostname -f 2>/dev/null || hostname); echo "$H" | grep -qi frontera && echo frontera || (echo "$H" | grep -qi ls6 && echo ls6 || (echo "$H" | grep -qi stampede3 && echo stampede3 || (echo "$H" | grep -qi vista && echo vista || echo unknown))))}

########################################
### Construct name based on includes ###
########################################

%include name-defines-noreloc.inc

########################################
############ Do Not Remove #############
########################################

############ Do Not Change #############
Name:      %{pkg_name}
Version:   %{pkg_version}
BuildRoot: /var/tmp/%{pkg_name}-%{pkg_version}-buildroot
########################################

%{!?release_num: %define release_num 0}
Release: %{release_num}%{?dist}
Packager: TACC -- gda@tacc.utexas.edu
License: LGPL-3.0
# Produced by Qt6/prep_for_rpm.sh from this repo's own qt6.bld output.
Source0: qt6-%{tacc_system}.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

# Suppress the standard rpm build-root-policy scripts except stripping --
# they're meant for typical "compile from source in this same rpmbuild run"
# workflows and can mangle a prebuilt binary tree (confirmed: brp-mangle-
# shebangs silently rewrote #!/bin/bash to #!/usr/bin/bash and
# #!/usr/bin/env python3 to #!/usr/bin/python3 throughout this install
# during testing). Matches vmd-1.9.4.spec's blessed convention.
%define __spec_install_post /usr/lib/rpm/brp-strip /bin/true

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: Qt 6.8.3 local binary install
Group: System Environment/Base
# xcb-util/xkbcommon-x11 runtime deps for Qt6's own xcb platform plugin
# (libqxcb.so) -- previously physically bundled into qt6/lib via a
# rpm2cpio-extracted copy in prep_for_rpm.sh (source of a whole session's
# worth of patchelf $ORIGIN-backfill alignment-corruption debugging on
# ls6, since these files start with zero RPATH). Switched to real package
# Requires: instead (2026-08-15): these are standard, stable-named
# AppStream/EPEL/PowerTools/CRB packages on every TACC system checked
# (el7 frontera via CENTOS7/EPEL7, el8 ls6/stampede3 via Rocky
# AppStream/EPEL, el9 vista via Rocky 9 AppStream/EPEL -- package *names*
# confirmed identical across all four, only versions differ, which RPM's
# unversioned Requires: doesn't need to care about). No longer bundled --
# see prep_for_rpm.sh, which no longer copies these in. Must be on this
# %{PACKAGE} subpackage specifically, not the (unused) base package -- RPM
# attaches bare tags to whichever %package block they textually follow.
Requires: xcb-util-cursor
Requires: xcb-util-image
Requires: xcb-util-keysyms
Requires: xcb-util-renderutil
Requires: xcb-util-wm
Requires: libxkbcommon-x11
%description package
Qt 6.8.3, built for use by ParaView/VTK's GUI variants and VisIt (promoted
Qt, not a private per-project copy — see TaccVisBuildSystem/Qt6/README.md).
Depends on the target system's own xcb-util/xkbcommon-x11 packages
(Requires: above) for Qt6's xcb platform plugin runtime deps, rather than
bundling private copies. Installed from a pre-built tarball, not rebuilt
here.

%package %{MODULEFILE}
Summary: Qt 6.8.3 modulefile
Group: System Environment/Base
%description modulefile
Qt 6.8.3 modulefile for TACC HPC systems.

%description
Qt 6.8.3 visualization-stack dependency for TACC HPC systems. Installed
from a pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./qt6/ (the tarball's own top-level dir, matching
# prep_for_rpm.sh's `tar -C "$STAGE_ROOT" -czf "$out" qt6`).
%setup -q -c -n qt6-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by qt6.bld and staged by prep_for_rpm.sh.

#---------------------------------------
%install
#---------------------------------------

#
# Set Up Installation Directory and tmp file system
#

mkdir -p %{INSTALL_DIR}

# Try to mount a scratch tmpfs over the install dir so building this RPM
# never touches the real host filesystem at %{INSTALL_DIR} -- discarded
# via umount below once BUILDROOT has its own copy. Only works as root;
# as an unprivileged user the mount silently fails and files just land
# directly in %{INSTALL_DIR} on real disk instead.
TVBS_MOUNTED_TMPFS=0
if ! mountpoint -q %{INSTALL_DIR} ; then
    if mount -t tmpfs tmpfs %{INSTALL_DIR} 2>/dev/null ; then
        TVBS_MOUNTED_TMPFS=1
    fi
fi

#######################################
##### Create TACC Canary Files ########
#######################################
touch %{INSTALL_DIR}/.tacc_install_canary
#######################################
########### Do Not Remove #############
#######################################

cp -a qt6/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

# cp -r .../* above uses a bash glob that doesn't match dotfiles, so the
# canary touched above into the live/tmpfs %{INSTALL_DIR} never actually
# made it into $RPM_BUILD_ROOT via that copy -- touch it directly into
# BUILDROOT too. post-defines.inc's PERCENTpost hard-fails at install time
# if this file is missing from the shipped RPM.
touch $RPM_BUILD_ROOT/%{INSTALL_DIR}/.tacc_install_canary

if [ "$TVBS_MOUNTED_TMPFS" = "1" ]; then
    umount %{INSTALL_DIR}
fi

# ── Fix up baked-in absolute paths (.pc/.prl/bootstrap cmake) ──────────
# See header comment above for why this can't just call Qt6/relocate.sh.
QT6_ROOT="$RPM_BUILD_ROOT/%{INSTALL_DIR}"
SAMPLE_PC="$(find "$QT6_ROOT/lib/pkgconfig" -maxdepth 1 -name '*.pc' -print -quit 2>/dev/null)"
OLD_PREFIX=""
[[ -n "$SAMPLE_PC" ]] && OLD_PREFIX="$(sed -n 's/^prefix=//p' "$SAMPLE_PC")"

SAMPLE_PRL="$(grep -lF 'deps/usr/lib64' "$QT6_ROOT"/lib/*.prl 2>/dev/null | head -1)"
OLD_DEPS_L=""
[[ -n "$SAMPLE_PRL" ]] && OLD_DEPS_L="$(grep -oE '\-L"[^"]*deps/usr/lib64"' "$SAMPLE_PRL" | head -1 | sed 's/^-L"//;s/"$//')"

if [[ -n "$OLD_PREFIX" ]]; then
    PC_PRL_LIST="$(mktemp)"
    find "$QT6_ROOT" \( -name '*.pc' -o -name '*.prl' \) -print0 > "$PC_PRL_LIST"
    while IFS= read -r -d '' f; do
        sed -i "s|$OLD_PREFIX|%{INSTALL_DIR}|g" "$f"
        [[ -n "$OLD_DEPS_L" ]] && sed -i "s|$OLD_DEPS_L|%{INSTALL_DIR}/lib|g" "$f"
    done < "$PC_PRL_LIST"
    rm -f "$PC_PRL_LIST"
    BOOTSTRAP_CMAKE="$QT6_ROOT/lib/cmake/Qt6BuildInternals/QtBuildInternalsExtra.cmake"
    [[ -f "$BOOTSTRAP_CMAKE" ]] && sed -i "s|$OLD_PREFIX|%{INSTALL_DIR}|g" "$BOOTSTRAP_CMAKE"
else
    echo "WARNING: could not determine old Qt6 prefix -- .pc/.prl files not fixed up"
fi

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}

#######################################
##### Create TACC Canary Files ########
#######################################
touch $RPM_BUILD_ROOT/%{MODULE_DIR}/.tacc_module_canary
#######################################
########### Do Not Remove #############
#######################################

# Per-system compiler Qt6 was actually built with, and what (if anything)
# already-loaded is known to satisfy that need without an explicit load()
# -- see Visit/{ls6,stampede3}/visit.bld for the full reasoning. Uniformly
# gcc/13.2.0 across all four systems -- stampede3 briefly moved to
# gcc/16.1.0 to exactly match its latest intel (intel/26.0)'s own gcc
# backend, then reverted (2026-08-15): gcc/16.1.0 is too new to compile
# the bundled LLVM ospray needs (real gcc-16-vs-old-LLVM incompatibility,
# confirmed live -- "class llvm::SmallVector<char, N> has no member named
# begin/end" even via `this->`, a known class of old-LLVM/new-gcc
# breakage; frontera/ls6/vista build this same bundled LLVM fine under
# gcc/13.2.0). The revert doesn't reopen the Lmod compiler-family
# conflict this isloaded() guard exists for: intel/26.0's gcc/16.1.0
# libstdc++ is a strict ABI superset of gcc/13.2.0's, so it still covers
# gcc/13.2.0-built Qt6 at runtime regardless of which gcc actually built
# it -- ls6/stampede3 each list the intel version VisIt itself load()s
# before this module for exactly that reason (confirmed 2026-08-15
# against both) -- frontera/vista never load intel at all (their VisIt
# stays gcc-direct), so there's nothing to guard against there. Shared
# with Paraview/paraview6(-osmesa)-tar.spec via vis-apps.inc instead of a
# hand-copied case statement. Sets $VISAPPS_COMPILER /
# $VISAPPS_COMPILER_ISLOADED_CHECK.
TACC_SYSTEM=%{tacc_system}
%include vis-apps.inc

# DejaVu's RPM installs its fonts under a different directory name
# depending on the OS family -- Rocky8 (ls6/vista) uses
# .../dejavu-sans-fonts, but Frontera's RHEL7-family image uses the
# shorter .../dejavu instead (that path doesn't exist there at all --
# confirmed 2026-08-11 on a real Frontera node). This was hardcoded to
# the Rocky8 path below with no Frontera override at all until hit live
# 2026-08-20 -- unlike Visit/visit-tar.spec's and Paraview/paraview6*
# -tar.spec's own copies of this exact fix, which already had it. Matters
# beyond qt6 itself: visit/paraview's own setenv() of this runs after
# their load("qt6") and overrides qt6's value when loaded through them,
# but anyone loading the qt6 module standalone on Frontera got the wrong
# value with nothing to correct it.
QT_FONTDIR="/usr/share/fonts/dejavu-sans-fonts"
[ "$TACC_SYSTEM" = "frontera" ] && QT_FONTDIR="/usr/share/fonts/dejavu"

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively.
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- Qt6 doesn't bundle its own compiler runtime (unlike Paraview/
-- paraview-osmesa, which do via fixup_bundle -- confirmed 2026-07-10:
-- neither libstdc++.so.6 nor libgcc_s.so.1 nor libssp.so.0 exist anywhere
-- under this install). Confirmed via env -i + ldd against a real built
-- libQt6Core.so.6: libssp.so.0 is completely absent system-wide, and the
-- system's own libstdc++.so.6/libgcc_s.so.1 exist but are too old
-- (GLIBCXX_3.4.30/GCC_12.0.0 not found) -- this genuinely needs
-- $VISAPPS_COMPILER loaded, not just at build time.
--
-- Guarded, not unconditional (2026-08-15): TACC compiler modules are
-- mutually exclusive via family("compiler"), so an unconditional load()
-- here would silently swap out an already-loaded, ABI-compatible Intel
-- compiler rather than add to it -- exactly the situation VisIt on
-- ls6/stampede3 runs under, since it load()s its own Intel compiler
-- before load()ing this module. Confirmed directly that those Intel
-- compilers already carry $VISAPPS_COMPILER's own lib dirs on
-- LD_LIBRARY_PATH internally, so no separate load is needed when one of
-- them is already active -- only load $VISAPPS_COMPILER when neither it
-- nor a known-compatible alternative is already loaded.
--
-- depends_on(), not load() (2026-09-23): load() always unloads its target
-- when qt6 itself is unloaded, even if the target was independently
-- loaded before qt6 ever ran -- Lmod doesn't reference-count load().
-- depends_on() does: it only unloads what it actually loaded on qt6's
-- behalf, leaving anything you loaded yourself alone.
if not ($VISAPPS_COMPILER_ISLOADED_CHECK) then
    depends_on("$VISAPPS_COMPILER")
end

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- Unlike Paraview/Visit's modulefiles, THIS one does set LD_LIBRARY_PATH
-- deliberately: qt6 is a shared dependency consumed by other packages
-- (vtk) that don't bundle their own copy of Qt and have no RPATH pointing
-- at it, so they rely entirely on this being set when qt6 is loaded. Qt6's
-- own binaries don't need it (their RUNPATH is \$ORIGIN-relative), but
-- downstream consumers do.
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "lib"))
-- Without this, Qt's font engine finds no fonts at all and renders text as
-- boxes/tofu instead of glyphs -- confirmed against a real install (see
-- Paraview/paraview6-tar.spec's modulefile for the same fix, needed there
-- too since that variant bundles its own Qt6 and doesn't load this
-- module). Same value this system's own Qt6/stampede3/stampede3.env
-- exports. Set here so every qt6-loading consumer (VTK's GUI variant)
-- inherits it transitively instead of each duplicating it.
setenv(          "QT_QPA_FONTDIR",       "$QT_FONTDIR")
prepend_path(    "MODULEPATH",         "%{MODULE_PREFIX}/%{pkg_base_name}%{pkg_version}/modulefiles")

setenv( "%{MODULE_VAR}_DIR",            pkg_dir)
setenv( "TACC_%{MODULE_VAR}_DIR",       pkg_dir)
setenv( "TACC_%{MODULE_VAR}_INC",       pathJoin(pkg_dir, "include"))
setenv( "TACC_%{MODULE_VAR}_LIB",       pathJoin(pkg_dir, "lib"))
setenv( "TACC_%{MODULE_VAR}_BIN",       pathJoin(pkg_dir, "bin"))
EOF

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/.version.%{version} << 'EOF'
#%Module3.1.1#################################################
##
## version file for %{pkg_base_name}%{version}
##

set     ModulesVersion      "%{version}"
EOF

%{SPEC_DIR}/checkModuleSyntax $RPM_BUILD_ROOT/%{MODULE_DIR}/%{version}.lua

%files %{PACKAGE}
  %defattr(-,root,install,)
  %{INSTALL_DIR}

%files %{MODULEFILE}
  %defattr(-,root,install,)
  %{MODULE_DIR}

%post %{PACKAGE}
export PACKAGE_POST=1
%include post-defines.inc

%post %{MODULEFILE}
export MODULEFILE_POST=1
%include post-defines.inc

%preun %{PACKAGE}
export PACKAGE_PREUN=1
%include post-defines.inc

%clean
rm -rf $RPM_BUILD_ROOT

%changelog
