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
#   cp rpm-tarballs/paraview-install-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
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
# The build itself has always been pinned to paraview_SOURCE_SELECTION=6.1.1
# (see every system's pv.bld/pvo.bld) -- 6.1.0 here was a leftover from when
# this macro was first bumped off the old 5.13.3 versioning and never
# updated to track the later 6.1.1 pin, which every RPM built from this
# spec has actually contained since. Confirmed 2026-08-14.
%define micro_version 1

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc
%include compiler-defines.inc
# %include mpi-defines.inc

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
# Produced by Paraview/prep_for_rpm.sh from this repo's own pv.bld output —
# see ../RPM-PACKAGING-NOTES.md. Rename whichever <name>-<system>.tar.gz
# prep_for_rpm.sh produced to paraview-install.tar.gz in SOURCES/.
Source0: paraview-install-%{tacc_system}.tar.gz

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
Summary: ParaView 6.1 GUI local binary install
Group: System Environment/Base
# xcb-util/xkbcommon-x11 runtime deps for the bundled Qt6 xcb platform
# plugin (libqxcb.so, which IS still bundled -- it's genuinely built by
# this project's own Qt6, with a proper $ORIGIN RPATH already, unlike
# these raw AppStream/EPEL files). Switched from bundling (rpm2cpio-
# extracted, zero-RPATH copies -- the trigger for a session's worth of
# patchelf alignment-corruption debugging) to Requires: on the target
# system's own packages, same fix as Qt6/qt6-tar.spec. prep_for_rpm.sh no
# longer copies these in (see its unbundle_shared_deps()).
Requires: xcb-util-cursor
Requires: xcb-util-image
Requires: xcb-util-keysyms
Requires: xcb-util-renderutil
Requires: xcb-util-wm
Requires: libxkbcommon-x11
%description package
ParaView 6.1 visualization software built via the paraview-superbuild.
GUI variant (Qt6, no MPI). Includes OSPRay, embree, ISPC, OpenImageDenoise,
adios2, catalyst, netcdf. Depends on the qt6 module (load("qt6") in the
modulefile) and the target system's own xcb-util/xkbcommon-x11 packages
(Requires: above) rather than bundling private copies. Installed from a
pre-built tarball (see TaccVisBuildSystem/Paraview/pv.bld +
prep_for_rpm.sh), not rebuilt here.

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

cp -a paraview-install/* %{INSTALL_DIR}/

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

# pv-parallel-startup below needs the matching MPI module explicitly loaded
# for ibrun -- same per-system derivation as paraview6-osmesa-tar.spec's own
# modulefile (keep in sync with that spec's MPI_MODULE case and with
# Paraview/$TACC_SYSTEM/$TACC_SYSTEM.env, which is what pvserver was
# actually built against).
TACC_SYSTEM=%{tacc_system}
if [ "$TACC_SYSTEM" = "unknown" ]; then
  echo "ERROR: unknown TACC system"; exit 1
fi

case $TACC_SYSTEM in
  frontera) MPI_MODULE="impi/21.9.0"    ;;
  ls6)      MPI_MODULE="impi/21.12"     ;;
  # stampede3: impi/21.11 under intel/24.0 (2026-10-23) -- the gcc13
  # impi/21.9 module exists only in the staff-node image.
  stampede3) MPI_MODULE="impi/21.11"    ;;
  vista)    MPI_MODULE="openmpi/5.0.5"  ;;
esac

# DejaVu's RPM installs its fonts under a different directory name depending
# on the OS family -- Rocky8 (ls6/vista) uses .../dejavu-sans-fonts, but
# Frontera's RHEL7-family image uses the shorter .../dejavu instead (that
# path doesn't exist there at all -- confirmed 2026-08-11 on a real Frontera
# node). Only frontera has actually been checked, so only it is
# special-cased here -- see Visit/visit-tar.spec's copy of this same fix.
QT_FONTDIR="/usr/share/fonts/dejavu-sans-fonts"
[ "$TACC_SYSTEM" = "frontera" ] && QT_FONTDIR="/usr/share/fonts/dejavu"

# mesagl module needed on Frontera only -- Frontera has no real 3D GPU,
# and the site `swr` module's own GALLIUM_DRIVER=swr mechanism doesn't
# work on this node's glvnd-based Mesa stack. pvserver hits the identical
# GLX issue paraview/pvpython/pvbatch do, despite launching here via the
# paraview-osmesa module -- confirmed live against a real Frontera
# parallel-engine launch. MesaGL's own `mesagl` wrapper (project-owned
# Mesa 26.2.1/llvmpipe, see ../MesaGL/README.md) replaces the old
# pv-swr/site-swr-module approach (2026-09-04) -- `mesagl` resolves
# `pvserver` via PATH itself (paraview-osmesa's own module load below
# already put it there), so no relative-path trick is needed the way
# pv-swr's own bin/-sibling resolution required.
MESAGL_LOAD=""
PVSERVER_CMD="pvserver"
if [ "$TACC_SYSTEM" = "frontera" ]; then
  MESAGL_LOAD="module load mesagl > /dev/null 2>&1"
  PVSERVER_CMD="mesagl pvserver"
fi

cat > $RPM_BUILD_ROOT/%{INSTALL_DIR}/bin/pv-parallel-startup << EOF
#! /bin/bash
# Confirmed 2026-07-28 against a real launch on Stampede3: paraview-osmesa's
# own modulefile load()s \$MPI_MODULE too, but that alone isn't reliable
# enough in this script's context -- explicitly unload paraview (the GUI
# module this script ships inside of may already be loaded in the calling
# shell) and load the matching MPI module before paraview-osmesa, rather
# than relying on Lmod's family-swap or paraview-osmesa's own load() alone.
module unload paraview > /dev/null 2>&1
module load $MPI_MODULE > /dev/null 2>&1
module load paraview-osmesa > /dev/null 2>&1
$MESAGL_LOAD
ibrun $PVSERVER_CMD > /dev/null 2>&1
EOF
chmod a+rx  $RPM_BUILD_ROOT/%{INSTALL_DIR}/bin/pv-parallel-startup

mkdir -p  $RPM_BUILD_ROOT/%{MODULE_DIR}

#######################################
##### Create TACC Canary Files ########
#######################################
touch $RPM_BUILD_ROOT/%{MODULE_DIR}/.tacc_module_canary
#######################################
########### Do Not Remove #############
#######################################

# Per-system compiler ParaView was actually built with, and what (if
# anything) already-loaded is known to satisfy that need without an
# explicit load() -- shared with Qt6/qt6-tar.spec and
# paraview6-osmesa-tar.spec via vis-apps.inc instead of a hand-copied case
# statement (ParaView's GUI variant doesn't use MPI so ls6/stampede3's
# guard is only against a compiler-family conflict with VisIt's own Intel
# compiler, which this GUI variant's own build never touches). Sets
# $VISAPPS_COMPILER / $VISAPPS_COMPILER_ISLOADED_CHECK.
%include vis-apps.inc

# vista (2026-10-06): installed into gcc14 (build-vis-rpms.sh's
# PV_COMPILER_DEFINE), only on MODULEPATH once gcc/13.2.0, 14.2.0 or 15.1.0
# is loaded -- all enough for this gcc/13.2.0 build's libstdc++/libssp --
# so skip the compiler guard, which would swap gcc/14.2.0 users to 13.2.0.
# Same as paraview6-osmesa-tar.spec's vista modulefile.
if [ "$TACC_SYSTEM" = "vista" ]; then
  PV_COMPILER_DEPENDS="-- (no compiler dependency on this system: the gcc14 tree is only visible with a gcc loaded)"
else
  PV_COMPILER_DEPENDS="if not ($VISAPPS_COMPILER_ISLOADED_CHECK) then
    depends_on(\"$VISAPPS_COMPILER\")
end"
fi

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively.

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

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

-- Qt6 core libs (libQt6*.so*) are no longer bundled (see prep_for_rpm.sh's
-- unbundle_shared_deps()) -- load the shared qt6 module instead, same
-- pattern VTK's own modulefile already uses. Guarded, not unconditional
-- (2026-08-15): see Qt6/qt6-tar.spec's own comment for why an
-- unconditional load() here would risk swapping out an already-loaded,
-- ABI-compatible Intel compiler via Lmod's family("compiler") exclusivity.
--
-- depends_on(), not load() (2026-09-23): load() always unloads its target
-- when paraview itself is unloaded, even if the target was independently
-- loaded before paraview ever ran -- Lmod doesn't reference-count load().
-- depends_on() does: it only unloads what it actually loaded on paraview's
-- behalf, leaving anything you loaded yourself alone. See
-- Paraview/RPM-PACKAGING-NOTES.md.
$PV_COMPILER_DEPENDS
-- Pinned to the Qt this was built against, so a newer qt6 installed
-- alongside never becomes what this loads by default.
depends_on("qt6/6.8.3")

family("%{pkg_base_name}")
-- priority: bin/ stays ahead of the python module's bin whatever the load
-- order, so python3 is always ParaView's own while this module is loaded
-- (see ../RPM-PACKAGING-NOTES.md, "Bundled python3 and RPATH").
prepend_path{"PATH", pathJoin(pkg_dir, "bin"), priority=100}
-- Still no direct LD_LIBRARY_PATH prepend_path here -- genuinely-built
-- ParaView/VTK libraries keep their own \$ORIGIN-relative RUNPATH
-- (prep_for_rpm.sh's clean_rpaths backfill), so it's unneeded for those,
-- and setting it risks two-way shadowing against other loaded modules'
-- own LD_LIBRARY_PATH. See ../RPM-PACKAGING-NOTES.md, "Modulefile: don't
-- set LD_LIBRARY_PATH". Qt6's own core libs (no longer bundled) get their
-- LD_LIBRARY_PATH from load("qt6") above instead, same as VTK.
-- Without this, Qt's font engine finds no fonts at all and renders text as
-- boxes/tofu instead of glyphs -- confirmed against a real install. Same
-- value this system's own Paraview/stampede3/stampede3.env exports; the
-- older stage.sh staging approach carried this into its generated wrapper,
-- but this RPM modulefile never did.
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
