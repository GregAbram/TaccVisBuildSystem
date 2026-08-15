#
# Greg Abram
# 2026-07-10
#
# VTK 9.5 OSMesa/MPI install (headless, no Qt) for TACC systems — tar-based.
#
# Installs a pre-built tarball produced by this repo's own vtko.bld +
# prep_for_rpm.sh. Like vtk-tar.spec's GUI variant, VTK's own install is
# already fully $ORIGIN-relocatable as built (one legitimate exception:
# lib64/python3.12/site-packages/mpi4py/*.so has a real absolute RUNPATH
# to the site MPI install, correct HPC practice, left untouched by
# prep_for_rpm.sh's /work-only strip rule).
#
# Two things this variant needs that the GUI one doesn't:
#
#   1. libOSMesa.so is dlopen'd by VTK at runtime, not linked — so no
#      RPATH mechanism can cover it regardless of how clean the rest of
#      the install is. Provided by VisIt's own private Mesa/LLVM build
#      (17.3.9/6.0.1 — see VTK/NOTES.md), bundled directly into this
#      tarball's own mesagl/,llvm/ by prep_for_rpm.sh rather than
#      depending on VisIt being separately installed. The modulefile below
#      sets LD_LIBRARY_PATH for these two dirs specifically — this is a
#      genuine runtime necessity for dlopen resolution, not the kind of
#      redundant/risky LD_LIBRARY_PATH the other tar specs deliberately
#      avoid for RUNPATH-resolved dependencies.
#   2. ibrun/SLURM PMI integration needs a matching MPI module loaded,
#      even though pvserver-style library resolution doesn't (the mpi4py
#      RUNPATH above already has the absolute path) — same reasoning as
#      Paraview/paraview6-osmesa-tar.spec's modulefile.
#
# Build the tarball first:
#   cd TaccVisBuildSystem/VTK && bash build.sh vtk-osmesa   # if not already built
#   bash prep_for_rpm.sh vtk-osmesa
#   cp rpm-tarballs/vtk-osmesa-install-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
#
# Typical Command-Line Example:
# ./build_rpm.sh vtk-osmesa-tar.spec

Summary: VTK 9.5 OSMesa/MPI install

# Give the package a base name
%define pkg_base_name vtk-osmesa
%define MODULE_VAR    VTK_OSMESA

# Create some macros (spec file variables)
%define major_version 9
%define minor_version 5
%define micro_version 0

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc
%include compiler-defines.inc
%include mpi-defines.inc

# Which TACC system this tarball/RPM is for -- defaults to the build host's
# own hostname (matching the hostname-sniffing already done at PERCENTinstall
# time below), overridable via --define 'tacc_system <system>' if building
# somewhere that doesn't self-identify cleanly, or deliberately packaging a
# tarball built on a different host.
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
# Produced by VTK/prep_for_rpm.sh from this repo's own vtko.bld output.
Source0: vtk-osmesa-install-%{tacc_system}.tar.gz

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
Summary: VTK 9.5 OSMesa/MPI local binary install
Group: System Environment/Base
%description package
VTK 9.5 visualization toolkit, headless/OSMesa + MPI variant (no Qt).
Bundles VisIt's private Mesa/LLVM build for libOSMesa.so (dlopen'd at
runtime). Installed from a pre-built tarball, not rebuilt here.

%package %{MODULEFILE}
Summary: VTK 9.5 OSMesa/MPI modulefile
%description modulefile
VTK 9.5 OSMesa/MPI modulefile for TACC HPC systems.

%description
VTK 9.5 headless/OSMesa+MPI visualization toolkit for TACC HPC systems.
Installed from a pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./vtk-osmesa-install/ (the tarball's own top-level
# dir, matching prep_for_rpm.sh's
# `tar -C "$STAGE_ROOT" -czf "$out" vtk-osmesa-install`, which also
# includes the bundled mesagl/,llvm/ subdirs at that same top level).
%setup -q -c -n vtk-osmesa-install-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by vtko.bld and staged by prep_for_rpm.sh.

#---------------------------------------
%install
#---------------------------------------

# Needed only to pick which MPI module the generated modulefile should load
# (ibrun/SLURM PMI, not library resolution — see header comment above).
# Reuses %{tacc_system} (defined above, near the includes) instead of
# re-deriving it from hostname here -- keeps this in lockstep with which
# Source0 tarball was actually selected, rather than two independent
# hostname sniffs that could in principle disagree.
TACC_SYSTEM=%{tacc_system}
if [ "$TACC_SYSTEM" = "unknown" ]; then
  echo "ERROR: unknown TACC system"; exit 1
fi

# Matches whichever MPI module <system>.env built pvserver/vtkpython
# against — keep in sync with Paraview/$TACC_SYSTEM/$TACC_SYSTEM.env
# (vtko.bld sources the same file VTK/$TACC_SYSTEM's own build scripts do).
case $TACC_SYSTEM in
  frontera) MPI_MODULE="impi/21.9.0"    ;;
  ls6)      MPI_MODULE="impi/21.12"     ;;
  stampede3) MPI_MODULE="impi/21.9"     ;;
  vista)    MPI_MODULE="openmpi/5.0.5"  ;;
esac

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

# NOTE: mesagl/ and llvm/ are nested *inside* vtk-osmesa-install/ (siblings
# of bin/,lib64/), not top-level siblings of it in the tarball — confirmed
# via `tar tzf`. A single cp -a of everything under vtk-osmesa-install/
# lands them directly under %{INSTALL_DIR}/mesagl, %{INSTALL_DIR}/llvm.
cp -a vtk-osmesa-install/* %{INSTALL_DIR}/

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

# Per-system compiler this variant was actually built with -- same
# values/reasoning as vtk-tar.spec's own guard (kept in sync).
case $TACC_SYSTEM in
  frontera)  VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
  ls6)       VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0") or isloaded("intel/24.1")' ;;
  stampede3) VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0") or isloaded("intel/26.0")' ;;
  vista)     VTK_COMPILER="gcc/13.2.0"; VTK_COMPILER_ISLOADED_CHECK='isloaded("gcc/13.2.0")' ;;
esac

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. Loading this module also loads
$MPI_MODULE, needed for ibrun/SLURM PMI (library resolution itself does
not need it -- see RPM-PACKAGING-NOTES.md).
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- vtkpython/etc. were linked against this MPI (absolute RUNPATH entry
-- already resolves the library itself) -- load it anyway for ibrun/SLURM
-- PMI integration.
load("$MPI_MODULE")

-- Same compiler-runtime gap as vtk-tar.spec's GUI variant (confirmed
-- 2026-07-10: no libstdc++/libgcc_s/libssp bundled here either) -- no
-- qt6 dependency to inherit it from transitively this time, so this is
-- the only place it's declared for this variant. Guarded the same way as
-- vtk-tar.spec's own load() (2026-08-15, was unconditional) to avoid
-- swapping out an already-loaded, ABI-compatible Intel compiler.
if not ($VTK_COMPILER_ISLOADED_CHECK) then
    load("$VTK_COMPILER")
end

-- Create environment variables. bin/,lib64/,mesagl/,llvm/ are all direct
-- children of pkg_dir -- see the PERCENTinstall cp -a note above.
local pkg_dir           = "%{INSTALL_DIR}"

-- Deliberately shares "vtk"'s family, not this package's own pkg_base_name
-- ("vtk-osmesa") -- same reasoning as Paraview/paraview6-osmesa-tar.spec:
-- loading vtk-osmesa should supplant an already-loaded vtk (GUI) module and
-- vice versa. Applied by analogy with paraview/paraview-osmesa's confirmed
-- site convention (Stampede3's legacy paraview-osmesa-5.12.0.spec hardcodes
-- family("paraview")) -- no equivalent legacy vtk-osmesa spec found to
-- confirm directly, so double check this is actually the desired behavior.
family("vtk")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- libOSMesa.so is dlopen'd at runtime, not linked -- no RPATH mechanism
-- can cover it regardless of how clean the rest of this install is, so
-- unlike this module's own lib64/ (which doesn't need LD_LIBRARY_PATH,
-- RUNPATH is already \$ORIGIN-relative throughout), the bundled Mesa/LLVM
-- genuinely does.
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "mesagl/lib"))
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "llvm/lib"))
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
