#
# Greg Abram
# 2026-07-10
#
# VTK 9.5 install for TACC systems -- tar-based. The single, serial VTK
# package (2026-09-25 redesign; replaces the separate vtk-osmesa variant --
# see VTK/NOTES.md): X11/GLX + Qt6, plus EGL and OSMesa render windows
# selected at runtime. No MPI.
#
# Installs a pre-built tarball produced by this repo's own vtk.bld +
# prep_for_rpm.sh. VTK's install is fully $ORIGIN-relocatable as built
# (readelf-checked), so the same tarball is packaged into several
# compiler trees -- see "Compiler-tree placement" below.
#
# Self-contained apart from the compiler runtime and Qt6:
#   - hdf5/netcdf/eigen are VTK-vendored (symbol-mangled vtkhdf5_* etc.),
#     so no hdf5/netcdf module is needed and any user-loaded hdf5 version
#     coexists with it.
#   - libOSMesa (VisIt's private Mesa 17.3.9 build) is bundled into lib64/
#     by prep_for_rpm.sh, where VTK's own $ORIGIN RPATH finds it when it
#     dlopen()s it -- no LD_LIBRARY_PATH needed. Headless users get EGL or
#     OSMesa automatically when there's no X display, or can force OSMesa
#     with VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow.
#   - Qt6 is NOT bundled: VTK's Qt-linked libs have no RPATH pointing at
#     it and rely on the qt6 module's LD_LIBRARY_PATH -- depends_on("qt6")
#     in the modulefile. (`import vtk` loads the Qt modules, so even
#     headless Python use needs it.)
#
# Compiler-tree placement: VTK is built once with gcc/13.2.0 and needs
# libstdc++ >= gcc 13.2 at runtime. Lmod's hierarchy has no notion of ABI
# compatibility, so the same tarball is RPM-built once per compiler tree
# whose gcc backend is >= 13.2 (on ls6: gcc13_2, intel24, intel26 -- both
# intel/24.1 and intel/26.1 sit on /scratch/tacc/apps/gcc/13.2.0).
# build-vis-rpms.sh loops over the per-system tree list, passing a
# different is_* compiler flag each time. Because the modulefile is only
# visible when its tree's compiler is loaded, it needs no compiler load or
# guard of its own.
#
# Build the tarball first:
#   cd TaccVisBuildSystem/VTK && bash build.sh vtk   # if not already built
#   bash prep_for_rpm.sh vtk        # needs VisIt built first (for libOSMesa)
#   cd .. && bash stage-rpm.sh vtk && bash copyout.sh
#
# Typical Command-Line Example (from the real RPM tree's SPECS/):
# bash build-vis-rpms.sh vtk

Summary: VTK 9.5 install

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
# Empty, as in TACC's spec template: the modulefile's whatis Version line
# appends dbg, and while it was undefined the raw macro text showed up there.
%define dbg           %{nil}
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
# No automatic Requires/Provides (2026-09-30). The payload's dependencies
# come from the module tree (compiler, MPI, qt6) plus the explicit
# Requires: listed here. Auto-generated ones made vista's VisIt/ParaView
# RPMs uninstallable: the build-tree python3.13 from pip3's shebang,
# /bin/ksh, x86-64 glibc versions from VisIt's prebuilt makemili_driver_ser,
# and bundled libs (libispcrt, libQt6*) that rpm never counts as provided
# because they're mode 644. AutoProv off also keeps bundled copies of
# system libs (libz, libpng, ...) from being offered to dnf as providers.
# Must be in this subpackage's own header -- the main preamble's tag doesn't
# reach subpackages (checked with rpmbuild 4.16).
AutoReqProv: no
Summary: VTK 9.5 local binary install
Group: System Environment/Base
%description package
VTK 9.5 visualization toolkit, built via a standalone (non-superbuild)
CMake configure. Serial; X11/GLX + Qt6, with EGL and bundled OSMesa for
headless rendering. HDF5/NetCDF/Eigen vendored. Requires the qt6 module
(loaded automatically by this package's own modulefile). Installed from a
pre-built tarball, not rebuilt here.

%package %{MODULEFILE}
Summary: VTK 9.5 modulefile
Group: System Environment/Base
%description modulefile
VTK 9.5 modulefile for TACC HPC systems.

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

# The tarball carries whatever modes the build account's umask produced
# (077 on ls6 -> every file 600/700), and %defattr(-,...) below keeps file
# modes as-is -- so without this the installed tree is unreadable to
# users. Make everything world-readable, directories/executables
# world-searchable/executable.
chmod -R u+rwX,go+rX,go-w $RPM_BUILD_ROOT/%{INSTALL_DIR}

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

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << 'EOF'

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. It also adds the install to
CMAKE_PREFIX_PATH, so find_package(VTK) works in CMake projects, and loads
the qt6 module, which VTK needs at runtime.

Rendering: with an X display VTK uses X11/GLX. Without one it falls back
to EGL automatically. To force the bundled OSMesa software renderer (e.g.
on nodes with no GPU/EGL), set
    export VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow
This build is serial (no MPI); for parallel rendering use paraview-osmesa.
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- No compiler load/guard: this modulefile lives in a compiler tree
-- (%{comp_fam_ver}), so it is only visible when a compiler with a
-- gcc >= 13.2 runtime is already loaded -- see this spec's header.

-- VTK's Qt-linked libs have no RPATH pointing at Qt6 -- they rely on the
-- qt6 module's LD_LIBRARY_PATH. depends_on(), not load(): Lmod
-- reference-counts depends_on(), so unloading vtk won't unload a qt6
-- that something else (paraview, visit, the user) also needs.
-- Pinned to the Qt this was built against, so a newer qt6 installed
-- alongside never becomes what this loads by default.
depends_on("qt6/6.8.3")

local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- No LD_LIBRARY_PATH for VTK's own libs (incl. the bundled libOSMesa):
-- their RPATH is $ORIGIN-relative throughout.
-- CMAKE_PREFIX_PATH (not just VTK_DIR) so find_package(VTK) works; CMake
-- searches <prefix>/lib64/cmake/vtk-9.5.
prepend_path(    "CMAKE_PREFIX_PATH",   pkg_dir)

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
