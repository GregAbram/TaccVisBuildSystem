#
# Greg Abram
# 2026-07-10
#
# ParaView 6.1 OSMesa/MPI install (superbuild) for TACC systems — tar-based.
# Server-side rendering variant — no GUI, no Qt, with MPI.
#
# Unlike paraview6-osmesa.spec, this does NOT rebuild from source. It
# installs a pre-built, already patchelf-cleaned tarball produced by this
# repo's own pvo.bld + prep_for_rpm.sh (see ../RPM-PACKAGING-NOTES.md).
# One difference from the GUI variant's tar spec: the MPI dependency is
# baked into pvserver/pvbatch/etc.'s own RUNPATH as an absolute path
# already (not LD_LIBRARY_PATH — see RPM-PACKAGING-NOTES.md's relocatability
# table), so nothing is needed there for library resolution. But ibrun and
# SLURM's PMI integration still need a matching MPI module loaded in the
# user's environment, so the modulefile loads it explicitly, picked per the
# TACC system this particular RPM was built for.
#
# Build the tarball first:
#   cd TaccVisBuildSystem && bash build.sh paraview   # if not already built
#   cd Paraview && bash prep_for_rpm.sh paraview-osmesa
#   cp rpm-tarballs/paraview-osmesa-install-<system>.tar.gz <rpmbuild>/SOURCES/paraview-osmesa-install.tar.gz
#
# Typical Command-Line Example:
# ./build_rpm.sh paraview6-osmesa-tar.spec

Summary: ParaView 6.1 OSMesa/MPI install

# Give the package a base name
%define pkg_base_name paraview_osmesa
%define MODULE_VAR    PARAVIEW_OSMESA

# Create some macros (spec file variables)
%define major_version 6
%define minor_version 1
%define micro_version 0

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc
%include compiler-defines.inc
%include mpi-defines.inc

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
License: BSD
# Produced by Paraview/prep_for_rpm.sh from this repo's own pvo.bld output —
# see ../RPM-PACKAGING-NOTES.md. Rename whichever
# paraview-osmesa-install-<system>.tar.gz prep_for_rpm.sh produced to
# paraview-osmesa-install.tar.gz in SOURCES/.
Source0: paraview-osmesa-install.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: ParaView 6.1 OSMesa/MPI local binary install
Group: System Environment/Base
%description package
ParaView 6.1 visualization software built via the paraview-superbuild.
OSMesa/MPI variant (no GUI, no Qt). Includes OSPRay, embree, ISPC,
OpenImageDenoise, adios2, catalyst, netcdf. For server-side rendering
with pvserver/pvbatch. Installed from a pre-built tarball (see
TaccVisBuildSystem/Paraview/pvo.bld + prep_for_rpm.sh), not rebuilt here.

%package %{MODULEFILE}
Summary: ParaView 6.1 OSMesa/MPI modulefile
%description modulefile
ParaView 6.1 OSMesa/MPI modulefile for TACC HPC systems.

%description
ParaView 6.1 visualization software built via the paraview-superbuild.
OSMesa/MPI variant for server-side rendering on TACC HPC systems. Installed
from a pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./paraview-osmesa-install/ (the tarball's own
# top-level dir, matching prep_for_rpm.sh's
# `tar -C "$STAGE_ROOT" -czf "$out" "$name"` where $name=paraview-osmesa-install).
%setup -q -c -n paraview-osmesa-install-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by pvo.bld and cleaned by prep_for_rpm.sh.

#---------------------------------------
%install
#---------------------------------------

# Needed only to pick which MPI module the generated modulefile should load
# (ibrun/SLURM PMI, not library resolution — see header comment above).
HN=$(hostname -f 2>/dev/null || hostname)
if   echo "$HN" | grep -qi frontera;  then TACC_SYSTEM=frontera
elif echo "$HN" | grep -qi ls6;       then TACC_SYSTEM=ls6
elif echo "$HN" | grep -qi stampede3; then TACC_SYSTEM=stampede3
elif echo "$HN" | grep -qi vista;     then TACC_SYSTEM=vista
else echo "ERROR: unknown TACC system"; exit 1
fi

# Matches whichever MPI module TREE/$TACC_SYSTEM/stampede3.env (etc.) built
# pvserver against — keep in sync with Paraview/$TACC_SYSTEM/$TACC_SYSTEM.env.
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

cp -a paraview-osmesa-install-src/paraview-osmesa-install/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

umount %{INSTALL_DIR}

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}
cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. Loading this module also loads
$MPI_MODULE, needed for ibrun/SLURM PMI (pvserver's own library resolution
does not need it -- see RPM-PACKAGING-NOTES.md).
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- pvserver/pvbatch/etc. were linked against this MPI (absolute RUNPATH
-- entry already resolves the library itself) -- load it anyway for
-- ibrun/SLURM PMI integration.
load("$MPI_MODULE")

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- No LD_LIBRARY_PATH here, deliberately -- see paraview6-tar.spec's
-- modulefile comment / ../RPM-PACKAGING-NOTES.md, "Modulefile: don't set
-- LD_LIBRARY_PATH".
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
