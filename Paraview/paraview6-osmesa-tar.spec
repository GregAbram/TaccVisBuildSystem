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
#   cp rpm-tarballs/paraview-osmesa-install-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
#
# Typical Command-Line Example:
# ./build_rpm.sh paraview6-osmesa-tar.spec

Summary: ParaView 6.1 OSMesa/MPI install

# Give the package a base name
%define pkg_base_name paraview-osmesa
%define MODULE_VAR    PARAVIEW_OSMESA

# Create some macros (spec file variables)
%define major_version 6
%define minor_version 1
# The build itself has always been pinned to paraview_SOURCE_SELECTION=6.1.1
# (see every system's pv.bld/pvo.bld) -- 6.1.0 here was a leftover from when
# this macro was first bumped off the old 5.13.3 versioning and never
# updated to track the later 6.1.1 pin, which every RPM built from this
# spec has actually contained since. Confirmed 2026-08-14.
%define micro_version 1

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
# Produced by Paraview/prep_for_rpm.sh from this repo's own pvo.bld output —
# see ../RPM-PACKAGING-NOTES.md. Rename whichever
# paraview-osmesa-install-<system>.tar.gz prep_for_rpm.sh produced to
# paraview-osmesa-install.tar.gz in SOURCES/.
Source0: paraview-osmesa-install-%{tacc_system}.tar.gz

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
# Reuses %{tacc_system} (defined above, near the includes) instead of
# re-deriving it from hostname here -- keeps this in lockstep with which
# Source0 tarball was actually selected, rather than two independent
# hostname sniffs that could in principle disagree.
TACC_SYSTEM=%{tacc_system}
if [ "$TACC_SYSTEM" = "unknown" ]; then
  echo "ERROR: unknown TACC system"; exit 1
fi

# Matches whichever MPI module TREE/$TACC_SYSTEM/stampede3.env (etc.) built
# pvserver against — keep in sync with Paraview/$TACC_SYSTEM/$TACC_SYSTEM.env.
case $TACC_SYSTEM in
  frontera) MPI_MODULE="impi/21.9.0"    ;;
  ls6)      MPI_MODULE="impi/21.12"     ;;
  # stampede3: impi/21.11 under intel/24.0 (2026-10-23) -- the gcc13
  # impi/21.9 module exists only in the staff-node image.
  stampede3) MPI_MODULE="impi/21.11"    ;;
  # vista (2026-09-30): none -- installed into gcc14/openmpi5, only on
  # MODULEPATH once a gcc (13.2/14.2/15.1, all enough for this gcc/13.2.0
  # build's libstdc++/libssp) and the gcc14 tree's openmpi/5.0.5 (plain or
  # CUDA) are loaded, so the tree already guarantees both; the compiler
  # guard below is skipped too (it would swap gcc/14.2.0 users to 13.2.0).
  vista)    MPI_MODULE=""  ;;
esac

# DejaVu's RPM installs its fonts under a different directory name depending
# on the OS family -- Rocky8 (ls6/vista) uses .../dejavu-sans-fonts, but
# Frontera's RHEL7-family image uses the shorter .../dejavu instead (that
# path doesn't exist there at all -- confirmed 2026-08-11 on a real Frontera
# node). Only frontera has actually been checked, so only it is
# special-cased here -- see Visit/visit-tar.spec's copy of this same fix.
QT_FONTDIR="/usr/share/fonts/dejavu-sans-fonts"
[ "$TACC_SYSTEM" = "frontera" ] && QT_FONTDIR="/usr/share/fonts/dejavu"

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

cp -a paraview-osmesa-install/* %{INSTALL_DIR}/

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

# Per-system compiler runtime this variant was actually built with -- no
# longer bundled (see prep_for_rpm.sh's unbundle_shared_deps(), shared with
# the GUI variant), so it needs an explicit load() now. This variant has
# no Qt/GUI dependency at all, so unlike paraview6-tar.spec there's no
# load("qt6") here -- just the compiler. Guarded the same way (isloaded()
# check) since on ls6/stampede3 this could otherwise clobber VisIt's own
# already-loaded Intel compiler via Lmod's family("compiler") exclusivity.
# Shared with Paraview/paraview6-tar.spec and Qt6/qt6-tar.spec via
# vis-apps.inc instead of a hand-copied case statement. Sets
# $VISAPPS_COMPILER / $VISAPPS_COMPILER_ISLOADED_CHECK.
%include vis-apps.inc

if [ -n "$MPI_MODULE" ]; then
  PVO_HELP="Loading this module also loads $MPI_MODULE, needed for ibrun/SLURM PMI (pvserver's own library resolution does not need it -- see RPM-PACKAGING-NOTES.md)."
  PVO_DEPENDS="-- pvserver/pvbatch/etc. were linked against this MPI -- load it
-- anyway for ibrun/SLURM PMI integration. depends_on(), not load()
-- (2026-09-23): load() always unloads it when paraview-osmesa itself is
-- unloaded, even if you'd loaded it yourself beforehand -- Lmod doesn't
-- reference-count load(). depends_on() does.
depends_on(\"$MPI_MODULE\")

-- Compiler runtime (libstdc++/libgcc_s/libssp) isn't bundled; load it,
-- guarded against an already-loaded ABI-compatible compiler (vis-apps.inc).
if not ($VISAPPS_COMPILER_ISLOADED_CHECK) then
    depends_on(\"$VISAPPS_COMPILER\")
end"
else
  PVO_HELP="Requires a gcc module and openmpi/5.0.5 already loaded -- this module is only visible once they are."
  PVO_DEPENDS="-- (no compiler/MPI dependencies on this system: see MPI_MODULE in the spec)"
fi

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. $PVO_HELP

Python: while this module is loaded, python3 is ParaView's own Python 3.12, with
paraview (and, where built, numpy/scipy/matplotlib/pandas) importable. To add
packages, make a venv that also sees ParaView's, install into it, and start
ParaView with --venv:
  python3 -m venv --system-site-packages ~/pvenv
  ~/pvenv/bin/pip install <package>
  pvpython --venv ~/pvenv      (also pvbatch)
Avoid pip install --user: ~/.local/lib/python3.12 takes priority over ParaView's
bundled packages and is shared with other Python 3.12 installations.
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

$PVO_DEPENDS

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

-- Deliberately shares "paraview"'s family, not this package's own
-- pkg_base_name ("paraview-osmesa") -- loading paraview-osmesa should
-- supplant an already-loaded paraview (GUI) module and vice versa, same as
-- the prior hand-maintained paraview-osmesa-5.12.0.spec on Stampede3 did
-- (confirmed 2026-07-28: its modulefile hardcodes family("paraview") too).
family("paraview")
-- priority: bin/ stays ahead of the python module's bin whatever the load
-- order, so python3 is always ParaView's own while this module is loaded
-- (see ../RPM-PACKAGING-NOTES.md, "Bundled python3 and RPATH").
prepend_path{"PATH", pathJoin(pkg_dir, "bin"), priority=100}
-- No LD_LIBRARY_PATH here, deliberately -- see paraview6-tar.spec's
-- modulefile comment / ../RPM-PACKAGING-NOTES.md, "Modulefile: don't set
-- LD_LIBRARY_PATH".
-- Same font-rendering fix as paraview6-tar.spec's modulefile (boxes/tofu
-- instead of glyphs without it) -- harmless here even for headless
-- server-side rendering, and cheap to keep consistent.
setenv(          "QT_QPA_FONTDIR",       "$QT_FONTDIR")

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
