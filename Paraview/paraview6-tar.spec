#
# Greg Abram
# 2026-07-10
#
# ParaView 6.1 GUI install (superbuild, no MPI) for TACC systems — tar-based.
#
# Unlike paraview6.spec, this does NOT rebuild from source. It installs a
# pre-built, already patchelf-cleaned tarball produced by this repo's own
# pv.bld + prep_for_rpm.sh (see ../RPM-PACKAGING-NOTES.md for the
# relocatability investigation this relies on: RUNPATH is $ORIGIN-relative
# throughout after prep_for_rpm.sh's clean_rpaths fix, so no module loads or
# LD_LIBRARY_PATH are needed at install or runtime).
#
# Build the tarball first:
#   cd TaccVisBuildSystem && bash build.sh paraview   # if not already built
#   cd Paraview && bash prep_for_rpm.sh paraview
#   cp rpm-tarballs/paraview-install-<system>.tar.gz <rpmbuild>/SOURCES/paraview-install.tar.gz
#
# Typical Command-Line Example:
# ./build_rpm.sh paraview6-tar.spec

Summary: ParaView 6.1 GUI install

# Give the package a base name
%define pkg_base_name paraview
%define MODULE_VAR    PARAVIEW

# Create some macros (spec file variables)
%define major_version 6
%define minor_version 1
%define micro_version 0

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc
%include compiler-defines.inc
# %include mpi-defines.inc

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
# Produced by Paraview/prep_for_rpm.sh from this repo's own pv.bld output —
# see ../RPM-PACKAGING-NOTES.md. Rename whichever <name>-<system>.tar.gz
# prep_for_rpm.sh produced to paraview-install.tar.gz in SOURCES/.
Source0: paraview-install.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: ParaView 6.1 GUI local binary install
Group: System Environment/Base
%description package
ParaView 6.1 visualization software built via the paraview-superbuild.
GUI variant (Qt6, no MPI). Includes OSPRay, embree, ISPC, OpenImageDenoise,
adios2, catalyst, netcdf. Installed from a pre-built tarball (see
TaccVisBuildSystem/Paraview/pv.bld + prep_for_rpm.sh), not rebuilt here.

%package %{MODULEFILE}
Summary: ParaView 6.1 GUI modulefile
Group: System Environment/Base
%description modulefile
ParaView 6.1 GUI modulefile for TACC HPC systems.

%description
ParaView 6.1 visualization software built via the paraview-superbuild.
GUI variant (Qt6, no MPI) for TACC HPC systems. Installed from a pre-built
tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./paraview-install/ (the tarball's own top-level
# dir, matching prep_for_rpm.sh's `tar -C "$STAGE_ROOT" -czf "$out" "$name"`
# where $name=paraview-install).
%setup -q -c -n paraview-install-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by pv.bld and cleaned by prep_for_rpm.sh.
# In particular: none of the old spec's build-time workarounds (nproc
# limiter, SameFileError shim, OSPRay denoiser patch, qt6/compiler module
# loads) apply here — they existed to work around problems during
# compilation, and there's no compilation happening in this spec.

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

cp -a paraview-install-src/paraview-install/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

umount %{INSTALL_DIR}

cat > $RPM_BUILD_ROOT/%{INSTALL_DIR}/bin/default_servers.pvsc << 'EOF'
<Servers>
  <Server name="auto" configuration="" resource="cs://localhost:11111">
    <CommandStartup>
      <Command exec="pv-parallel-startup" timeout="0" delay="10">
        <Arguments/>
      </Command>
    </CommandStartup>
  </Server>
</Servers>
EOF

cat > $RPM_BUILD_ROOT/%{INSTALL_DIR}/bin/pv-parallel-startup << 'EOF'
#! /bin/bash
module load paraview_osmesa > /dev/null 2>&1
ibrun pvserver > /dev/null 2>&1
EOF
chmod a+rx  $RPM_BUILD_ROOT/%{INSTALL_DIR}/bin/pv-parallel-startup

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

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- No LD_LIBRARY_PATH here, deliberately -- every bundled library's RUNPATH
-- is $ORIGIN-relative (prep_for_rpm.sh's clean_rpaths backfill), so it's
-- unneeded, and setting it risks two-way shadowing against other loaded
-- modules' own LD_LIBRARY_PATH. See ../RPM-PACKAGING-NOTES.md, "Modulefile:
-- don't set LD_LIBRARY_PATH".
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
