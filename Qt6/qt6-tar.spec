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
# there's no clean_rpaths() step needed here at %install time.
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
# RPM's flat %{INSTALL_DIR} doesn't have -- so %install below is a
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
#   cp rpm-tarballs/qt6-<system>.tar.gz <rpmbuild>/SOURCES/qt6.tar.gz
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
%include compiler-defines.inc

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

Release: 1%{?dist}
Packager: TACC -- gda@tacc.utexas.edu
License: LGPL-3.0
# Produced by Qt6/prep_for_rpm.sh from this repo's own qt6.bld output.
Source0: qt6.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: Qt 6.8.3 local binary install
Group: System Environment/Base
%description package
Qt 6.8.3, built for use by ParaView/VTK's GUI variants and VisIt (promoted
Qt, not a private per-project copy — see TaccVisBuildSystem/Qt6/README.md).
Includes the bundled xcb-util/xkbcommon-x11 libraries Qt6's own xcb
platform plugin needs but doesn't ship itself. Installed from a pre-built
tarball, not rebuilt here.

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

if ! mountpoint -q %{INSTALL_DIR} ; then
   mount -t tmpfs tmpfs %{INSTALL_DIR}
fi

#######################################
##### Create TACC Canary Files ########
#######################################
touch %{INSTALL_DIR}/.tacc_install_canary
#######################################
########### Do Not Remove #############
#######################################

cp -a qt6-src/qt6/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

umount %{INSTALL_DIR}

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
    find "$QT6_ROOT" \( -name '*.pc' -o -name '*.prl' \) -print0 | while IFS= read -r -d '' f; do
        sed -i "s|$OLD_PREFIX|%{INSTALL_DIR}|g" "$f"
        [[ -n "$OLD_DEPS_L" ]] && sed -i "s|$OLD_DEPS_L|%{INSTALL_DIR}/lib|g" "$f"
    done
    BOOTSTRAP_CMAKE="$QT6_ROOT/lib/cmake/Qt6BuildInternals/QtBuildInternalsExtra.cmake"
    [[ -f "$BOOTSTRAP_CMAKE" ]] && sed -i "s|$OLD_PREFIX|%{INSTALL_DIR}|g" "$BOOTSTRAP_CMAKE"
else
    echo "WARNING: could not determine old Qt6 prefix -- .pc/.prl files not fixed up"
fi

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}
cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << 'EOF'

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
-- gcc/13.2.0 loaded, not just at build time. Uniform across all four TACC
-- systems for Qt6 specifically (confirmed against each system's own
-- Qt6/<system>/<system>.env).
load("gcc/13.2.0")

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- Unlike Paraview/Visit's modulefiles, THIS one does set LD_LIBRARY_PATH
-- deliberately: qt6 is a shared dependency consumed by other packages
-- (vtk) that don't bundle their own copy of Qt and have no RPATH pointing
-- at it, so they rely entirely on this being set when qt6 is loaded. Qt6's
-- own binaries don't need it (their RUNPATH is $ORIGIN-relative), but
-- downstream consumers do.
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "lib"))
prepend_path(    "MODULEPATH",         "%{MODULE_PREFIX}/%{pkg_base_name}%{pkg_version}/modulefiles")

setenv( "%{MODULE_VAR}_DIR",            pkg_dir)
setenv( "TACC_%{MODULE_VAR}_DIR",       pkg_dir)
setenv( "TACC_%{MODULE_VAR}_INC",       pathJoin(pkg_dir, "include"))
setenv( "TACC_%{MODULE_VAR}_LIB",       pathJoin(pkg_dir, "lib"))
setenv( "TACC_%{MODULE_VAR}_BIN",       pathJoin(pkg_dir, "bin"))
EOF

%{SPEC_DIR}/checkModuleSyntax $RPM_BUILD_ROOT/%{MODULE_DIR}/%{version}.lua

%files %{PACKAGE}
  %defattr(-,root,install,)
  %{INSTALL_DIR}

%files %{MODULEFILE}
  %defattr(-,root,install,)
  %{MODULE_DIR}

%clean
rm -rf $RPM_BUILD_ROOT

%changelog
