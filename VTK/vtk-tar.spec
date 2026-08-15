#
# Greg Abram
# 2026-07-10
#
# VTK 9.5 GUI install (X11/GLX + Qt6, no MPI) for TACC systems — tar-based.
#
# Installs a pre-built tarball produced by this repo's own vtk.bld +
# prep_for_rpm.sh. VTK's install is already fully $ORIGIN-relocatable as
# built (checked 2026-07-10 via readelf — 0 files with no $ORIGIN entry,
# 0 /work-tainted absolute entries), unlike Paraview/Visit — no RPATH
# fixups landed here from packaging, prep_for_rpm.sh's clean_rpaths() pass
# is defensive only.
#
# One thing VTK does NOT do that ParaView does: bundle its own copy of Qt6
# into its install tree. VTK's Qt-linked libs (libvtkGUISupportQt etc.)
# have no RPATH pointing at Qt6 at all — confirmed via the same readelf
# check — so unlike ParaView (where a leftover absolute RPATH to Qt6 is
# just harmless dead weight), VTK relies *entirely* on LD_LIBRARY_PATH to
# find Qt6's libraries at runtime. Handled below by load()ing the qt6
# module rather than bundling Qt a second time — qt6 is already its own
# separately-packaged shared dependency (see Qt6/qt6-tar.spec), and its
# own modulefile sets LD_LIBRARY_PATH for exactly this purpose.
#
# Build the tarball first:
#   cd TaccVisBuildSystem/VTK && bash build.sh vtk   # if not already built
#   bash prep_for_rpm.sh vtk
#   cp rpm-tarballs/vtk-install-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
#
# Typical Command-Line Example:
# ./build_rpm.sh vtk-tar.spec

Summary: VTK 9.5 GUI install

# Give the package a base name
%define pkg_base_name vtk
%define MODULE_VAR    VTK

# Create some macros (spec file variables)
%define major_version 9
%define minor_version 5
%define micro_version 0

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc
%include compiler-defines.inc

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
License: BSD
# Produced by VTK/prep_for_rpm.sh from this repo's own vtk.bld output.
Source0: vtk-install-%{tacc_system}.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

# Suppress the standard rpm build-root-policy scripts except stripping --
# they're meant for typical "compile from source in this same rpmbuild run"
# workflows and can mangle a prebuilt binary tree (confirmed on Qt6's own
# spec: brp-mangle-shebangs silently rewrote #!/bin/bash to #!/usr/bin/bash
# and #!/usr/bin/env python3 to #!/usr/bin/python3). Matches vmd-1.9.4.spec's
# blessed convention.
%define __spec_install_post /usr/lib/rpm/brp-strip /bin/true

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: VTK 9.5 GUI local binary install
Group: System Environment/Base
%description package
VTK 9.5 visualization toolkit, built via a standalone (non-superbuild)
CMake configure. GUI variant (X11/GLX + Qt6, no MPI). Requires the qt6
module (loaded automatically by this package's own modulefile). Installed
from a pre-built tarball, not rebuilt here.

%package %{MODULEFILE}
Summary: VTK 9.5 GUI modulefile
Group: System Environment/Base
%description modulefile
VTK 9.5 GUI modulefile for TACC HPC systems.

%description
VTK 9.5 visualization toolkit for TACC HPC systems. Installed from a
pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./vtk-install/ (the tarball's own top-level dir,
# matching prep_for_rpm.sh's `tar -C "$STAGE_ROOT" -czf "$out" vtk-install`).
%setup -q -c -n vtk-install-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by vtk.bld and staged by prep_for_rpm.sh.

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

cp -a vtk-install/* %{INSTALL_DIR}/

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

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}

#######################################
##### Create TACC Canary Files ########
#######################################
touch $RPM_BUILD_ROOT/%{MODULE_DIR}/.tacc_module_canary
#######################################
########### Do Not Remove #############
#######################################

# Per-system compiler VTK was actually built with, and what (if anything)
# already-loaded is known to satisfy that need without an explicit load()
# -- same values/reasoning as Qt6/qt6-tar.spec and paraview6-tar.spec
# (kept in sync).
TACC_SYSTEM=%{tacc_system}
case $TACC_SYSTEM in
  frontera)  VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
  ls6)       VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0") or isloaded("intel/24.1")' ;;
  stampede3) VTK_COMPILER="gcc/16.1.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/16.1.0") or isloaded("intel/26.0")' ;;
  vista)     VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
esac

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. Loading this module also loads
qt6, since VTK's GUI variant has no RPATH pointing at Qt6 at all -- it
relies entirely on qt6's own LD_LIBRARY_PATH.
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- VTK's Qt-linked libs (libvtkGUISupportQt etc.) have no RPATH pointing at
-- Qt6 -- load it for its LD_LIBRARY_PATH, this module's own binaries have
-- nothing to find Qt6's libraries otherwise.
load("qt6")

-- VTK also doesn't bundle its own compiler runtime (unlike Paraview),
-- confirmed 2026-07-10 the same way as qt6-tar.spec: no libstdc++/
-- libgcc_s/libssp anywhere in this install, and readelf NEEDED confirms
-- libvtkCommonCore-9.5.so.9.5 genuinely requires all three. load("qt6")
-- above already pulls this in transitively (qt6's own modulefile loads
-- it too, itself guarded the same way), but declared explicitly here too
-- since it's VTK's own direct need, not just a side effect of the Qt6
-- dependency. Guarded (2026-08-15, was unconditional) for the same reason
-- as Qt6/qt6-tar.spec's own load(): an unconditional load() here would
-- risk swapping out an already-loaded, ABI-compatible Intel compiler
-- (e.g. if VTK is loaded alongside VisIt, which loads its own Intel
-- compiler first on ls6/stampede3) via Lmod's family("compiler")
-- exclusivity.
if not ($VTK_COMPILER_ISLOADED_CHECK) then
    load("$VTK_COMPILER")
end

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- lib64/, not lib/ -- see VTK's actual install layout. No LD_LIBRARY_PATH
-- for VTK's *own* libraries deliberately -- its RUNPATH is already
-- \$ORIGIN-relative throughout (confirmed via readelf, unlike
-- Paraview/Visit which needed prep_for_rpm.sh's backfill). Only Qt6 needs
-- LD_LIBRARY_PATH, handled by load("qt6") above.
prepend_path(    "MODULEPATH",         "%{MODULE_PREFIX}/%{pkg_base_name}%{pkg_version}/modulefiles")

setenv( "%{MODULE_VAR}_DIR",            pkg_dir)
setenv( "TACC_%{MODULE_VAR}_DIR",       pkg_dir)
setenv( "TACC_%{MODULE_VAR}_INC",       pathJoin(pkg_dir, "include"))
setenv( "TACC_%{MODULE_VAR}_LIB",       pathJoin(pkg_dir, "lib64"))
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
