#
# Greg Abram
# 2026-07-10
#
# VisIt 3.5.0 install for TACC systems — tar-based.
#
# Installs a pre-built, patchelf-cleaned tarball produced by this repo's
# own visit.bld + prep_for_rpm.sh (see RPM-PACKAGING-NOTES.md for the
# relocatability investigation this relies on: VisIt hit the identical
# missing-RPATH bug ParaView had — libvisitcommon.so, bundled
# libpython3.13.so.1.0, bundled libQt6Core.so.6 all had no RPATH at all,
# cascading to 998/1029 ELF files once isolated from LD_LIBRARY_PATH.
# prep_for_rpm.sh's clean_rpaths() backfill fixes this the same way
# Paraview/prep_for_rpm.sh's does, adjusted for VisIt's extra nesting
# level — verified via a real relocation test through the actual bin/visit
# launcher, not just raw binaries).
#
# Only verified for ls6/stampede3/vista, which build their own bundled Qt
# 6.4.2 in-tree via build_visit. Frontera's visit.bld instead points
# EXTERNAL_QT_DIR at Paraview's separately-built Qt6 (a cross-repo
# dependency, see Visit/README.md's "Known Quirks" and
# RPM-PACKAGING-NOTES.md point 2) — untested here, don't assume this spec
# works unmodified for a Frontera-built tarball yet.
#
# Preserves VisIt's install/{bin,current,data,<version>/} layout exactly
# as prep_for_rpm.sh staged it — bin/visit's own version detection needs
# the install/bin + install/<version>/bin + install/<version>/linux-x86_64
# + install/current symlink structure intact, don't flatten it.
#
# Build the tarball first:
#   cd TaccVisBuildSystem/Visit && bash build.sh   # if not already built
#   bash prep_for_rpm.sh
#   cp rpm-tarballs/visit-install-<system>.tar.gz <rpmbuild>/SOURCES/visit-install.tar.gz
#
# Typical Command-Line Example:
# ./build_rpm.sh visit-tar.spec

Summary: VisIt 3.5.0 install

# Give the package a base name
%define pkg_base_name visit
%define MODULE_VAR    VISIT

# Create some macros (spec file variables)
%define major_version 3
%define minor_version 5
%define micro_version 0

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
License: BSD
# Produced by Visit/prep_for_rpm.sh from this repo's own visit.bld output.
Source0: visit-install.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: VisIt 3.5.0 local binary install
Group: System Environment/Base
%description package
VisIt 3.5.0 visualization software, built via build_visit against the
promoted Qt6 (TaccVisBuildSystem/Qt6/). Includes VisIt's own private
Mesa/LLVM build (used by vtk-osmesa's runtime OSMesa provider — see
VTK/prep_for_rpm.sh). Installed from a pre-built tarball, not rebuilt
here.

%package %{MODULEFILE}
Summary: VisIt 3.5.0 modulefile
Group: System Environment/Base
%description modulefile
VisIt 3.5.0 modulefile for TACC HPC systems.

%description
VisIt 3.5.0 visualization software for TACC HPC systems. Installed from a
pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./install/ (the tarball's own top-level dir,
# matching prep_for_rpm.sh's `tar -C "$STAGE_ROOT" -czf "$out" install`).
%setup -q -c -n visit-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by visit.bld and cleaned by prep_for_rpm.sh.

#---------------------------------------
%install
#---------------------------------------

# Needed only to pick which runtime modules the generated modulefile
# should load. VisIt doesn't bundle its own compiler runtime (unlike
# Paraview/paraview-osmesa, which do via fixup_bundle) -- confirmed
# 2026-07-10 via objdump against the real completed builds: stampede3's
# libvisitcommon.so needs GLIBCXX_3.4.32 (only satisfied by gcc/13.2.0,
# not the base OS's own libstdc++, confirmed via env -i + ldd), while
# ls6's completed build only needs up to GLIBCXX_3.4.26 -- a genuinely
# different requirement, consistent with its much older intel/19.1.1 build
# env. VisIt's build env varies far more across systems than
# Paraview/VTK/Qt6's (a single "gcc/13.2.0" isn't uniform here the way it
# is for those), so rather than deriving a minimal per-system module set
# ourselves, load exactly what each system's own Visit/<system>/<system>.env
# used to build it -- that's proven sufficient by construction.
HN=$(hostname -f 2>/dev/null || hostname)
if   echo "$HN" | grep -qi frontera;  then TACC_SYSTEM=frontera
elif echo "$HN" | grep -qi ls6;       then TACC_SYSTEM=ls6
elif echo "$HN" | grep -qi stampede3; then TACC_SYSTEM=stampede3
elif echo "$HN" | grep -qi vista;     then TACC_SYSTEM=vista
else echo "ERROR: unknown TACC system"; exit 1
fi

case $TACC_SYSTEM in
  frontera)  RUNTIME_MODULES='"gcc/13.2.0", "impi/21.9.0"' ;;
  ls6)       RUNTIME_MODULES='"intel/19.1.1", "impi/19.0.9", "python3/3.9.7"' ;;
  stampede3) RUNTIME_MODULES='"intel/24.0", "impi/21.11", "python/3.9.18"' ;;
  vista)     RUNTIME_MODULES='"ucc/1.7.0", "ucx/1.20.0", "xalt/3.1", "gcc/13.2.0", "openmpi/5.0.5"' ;;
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

# cp -a, not cp -r: install/current is a symlink (-> <version>/), must be
# preserved as a symlink, not followed/flattened. bin/visit's own version
# detection depends on it.
cp -a visit-src/install/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -a %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

umount %{INSTALL_DIR}

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}
cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. Loading this module also loads
$RUNTIME_MODULES -- VisIt's own compiler runtime and MPI, since this
install doesn't bundle either (see the %install section for why this
list is system-specific).
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- Not bundled here (unlike Paraview's fixup_bundle) -- see %install above
-- for the per-system derivation and the objdump/ldd evidence.
load($RUNTIME_MODULES)

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- No LD_LIBRARY_PATH here, deliberately -- prep_for_rpm.sh's RPATH
-- backfill already makes it unneeded, and setting it risks two-way
-- shadowing against other loaded modules' own LD_LIBRARY_PATH. See
-- Paraview/RPM-PACKAGING-NOTES.md, "Modulefile: don't set
-- LD_LIBRARY_PATH", and this project's own RPM-PACKAGING-NOTES.md point 4.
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
