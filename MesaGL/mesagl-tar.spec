#
# TaccVisBuildSystem
# 2026-09-03
#
# MesaGL: private Mesa 26.2.1 (GLX + llvmpipe + OSMesa API) + LLVM 22.1.8
# install for Frontera — tar-based, project-owned, first-class package.
#
# Why this exists: Frontera has no real 3D GPU (Matrox G200eW3, 2D console
# only). GLX-linked VTK/ParaView binaries fall back to the base-OS software
# Mesa, capped below the OpenGL 3.2 core / GLSL 150 VTK's OpenGL2 backend
# needs. TACC's own site `swr` module (/opt/apps/swr/) doesn't fix this
# reliably (its launcher only sets GALLIUM_DRIVER=swr, which this node's
# glvnd-based Mesa stack doesn't honor). ls6/stampede3/vista don't need any
# of this at all -- their system Mesa (Rocky 8/9-era) already clears
# GLSL 1.50 on its own; Frontera's problem is just an ancient RHEL7-era
# system Mesa. This package builds a current, latest-stable Mesa (llvmpipe,
# not OpenSWR -- see mesagl.bld's own header for why that swap) with a
# proper LD_PRELOAD wrapper (mesagl-preload, named after the package
# rather than after the site swr module, since this build uses llvmpipe,
# not OpenSWR) instead — see
# ../MesaGL/frontera/mesagl.bld for the full story and
# ../Paraview/frontera/paraview/pv.bld's own pv-swr for the sibling
# workaround this is meant to eventually let ParaView adopt instead of
# maintaining its own separate copy (not done yet — deliberately left as a
# follow-up, not bundled into this change).
#
# Installs a pre-built tarball produced by this repo's own mesagl.bld +
# prep_for_rpm.sh (see prep_for_rpm.sh's header for the $ORIGIN-RPATH
# backfill it already applied).
#
# Build the tarball first:
#   cd TaccVisBuildSystem/MesaGL && bash build.sh   # if not already built
#   bash prep_for_rpm.sh
#   cp rpm-tarballs/mesagl-<system>.tar.gz <rpmbuild>/SOURCES/
#
# Typical Command-Line Example:
# ./build_rpm.sh mesagl-tar.spec

Summary: MesaGL (private Mesa 26.2.1 GLX+llvmpipe+OSMesa, LLVM 22.1.8) install

# Give the package a base name
%define pkg_base_name mesagl
%define MODULE_VAR    MESAGL

# Create some macros (spec file variables)
%define major_version 26
%define minor_version 2
%define micro_version 1

%define pkg_version %{major_version}.%{minor_version}.%{micro_version}

%include rpm-dir.inc

# Deliberately NOT %include compiler-defines.inc, same reasoning as
# Qt6/qt6-tar.spec: that include is what causes comp_fam_ver to get
# defined, which name-defines-noreloc.inc uses to nest this package's
# modulefile under a specific compiler's MODULEPATH tier. MesaGL needs to
# be reachable by mesagl-preload regardless of which compiler the *consuming*
# binary (pvserver, cone_test, whatever) happened to be built with, so it
# sits at the top level too, not nested under gcc13_2/modulefiles/mesagl.
# Its own build-time compiler need (gcc/13.2.0) is handled inside the
# modulefile body itself, same as Qt6's.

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
License: MIT (Mesa) / Apache-2.0 with LLVM exceptions (LLVM)
# Produced by MesaGL/prep_for_rpm.sh from this repo's own mesagl.bld output.
Source0: mesagl-frontera.tar.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

# Suppress the standard rpm build-root-policy scripts except stripping --
# same reasoning as Qt6/qt6-tar.spec (a prebuilt binary tree, not a
# from-source rpmbuild run; brp-mangle-shebangs otherwise silently rewrites
# shebang lines throughout the install).
%define __spec_install_post /usr/lib/rpm/brp-strip /bin/true

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: MesaGL local binary install
Group: System Environment/Base
%description package
Private Mesa 26.2.1 (GLX via gallium-xlib, llvmpipe, and OSMesa Gallium
drivers; EGL explicitly disabled) built against a matching private
LLVM 22.1.8, for Frontera's no-GPU nodes. Provides mesagl-preload, a generic
LD_PRELOAD
launcher wrapper for GLX-linked binaries that need real OpenGL 3.2/GLSL
150+ support instead of the base-OS software Mesa fallback's much older
cap. Installed from a pre-built tarball, not rebuilt here.

%package %{MODULEFILE}
Summary: MesaGL modulefile
Group: System Environment/Base
%description modulefile
MesaGL modulefile for TACC HPC systems.

%description
MesaGL: private Mesa + LLVM for Frontera's GPU-less nodes. Installed from
a pre-built tarball, not rebuilt here.

#---------------------------------------
%prep
#---------------------------------------

# Extracts Source0 into ./mesagl/ (the tarball's own top-level dir,
# matching prep_for_rpm.sh's `tar -C "$STAGE_ROOT" -czf "$out" mesagl`).
%setup -q -c -n mesagl-src

#---------------------------------------
%build
#---------------------------------------

# Nothing to build — already built by mesagl.bld and staged by
# prep_for_rpm.sh.

#---------------------------------------
%install
#---------------------------------------

mkdir -p %{INSTALL_DIR}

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

cp -a mesagl/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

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

# Same guarded-compiler-load reasoning as VTK/vtk-tar.spec's modulefile:
# Mesa/LLVM's own .so files aren't statically linked against libstdc++/
# libgcc_s (confirmed nowhere in mesagl.bld's build -- no
# -static-libstdc++/-static-libgcc flags), so they need gcc/13.2.0's
# runtime, which Frontera's own base-OS libstdc++ is too old to satisfy.
# Guarded, not unconditional, for the same reason as every other guarded
# load() in this repo: gcc/13.2.0 and Intel compilers are mutually
# exclusive via Lmod's family("compiler"), so an unconditional load()
# would silently evict an already-loaded, ABI-compatible Intel compiler.
cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_BIN for
the location of the MesaGL distribution, libraries, and tools respectively.

Puts mesagl-preload on PATH -- a generic LD_PRELOAD launcher wrapper for
GLX-linked binaries on Frontera's GPU-less nodes:
    mesagl-preload <binary> [args...]
e.g.
    mesagl-preload pvserver
    mesagl-preload ./cone_test
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

if not (isloaded("gcc/13.2.0")) then
    load("gcc/13.2.0")
end

local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- No LD_LIBRARY_PATH/LD_PRELOAD set here, deliberately -- mesagl-preload is
-- an explicit, opt-in, process-scoped wrapper (LD_PRELOAD only for the one
-- process it launches), not something that should silently apply to every
-- process in a shell for as long as this module stays loaded. Same
-- "explicit and operator-driven" reasoning as pv-swr's own comment in
-- Paraview/frontera/paraview/pv.bld. Mesa's own .so files find each other
-- via \$ORIGIN-relative RPATH (prep_for_rpm.sh's clean_rpaths backfill),
-- so LD_LIBRARY_PATH isn't needed for that either.
prepend_path(    "MODULEPATH",         "%{MODULE_PREFIX}/%{pkg_base_name}%{pkg_version}/modulefiles")

setenv( "%{MODULE_VAR}_DIR",            pkg_dir)
setenv( "TACC_%{MODULE_VAR}_DIR",       pkg_dir)
setenv( "TACC_%{MODULE_VAR}_LIB",       pathJoin(pkg_dir, "mesa/%{pkg_version}/lib"))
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
