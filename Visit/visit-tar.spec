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
#   cp rpm-tarballs/visit-install-<system>.tar.gz <rpmbuild>/SOURCES/
# (no rename needed -- Source0 below is system-tagged too, and must match
# whatever %{tacc_system} resolves to: the host's own hostname by default,
# or --define 'tacc_system <system>' to build against a different one)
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
# VisIt links against the site's own MPI module (loaded in each system's
# visit.bld/*.env, e.g. vista.env's "module load ... openmpi/5.0.5", passed
# to build_visit via --parallel) rather than bundling a private one the way
# it does for Qt6/Mesa/LLVM -- so, same as paraview6-osmesa-tar.spec, the
# install path/package name should carry the MPI version. Confirmed
# 2026-08-11: this was simply missing here (not intentionally omitted the
# way paraview6-tar.spec's non-osmesa variant comments it out), which is why
# the actual installed path landed at opt/apps/gcc13/visit instead of
# including an MPI layer like the real production TACC visit module does
# (e.g. /home1/apps/gcc9_1/impi19_0/visit/3.3.3).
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
# Produced by Visit/prep_for_rpm.sh from this repo's own visit.bld output.
Source0: visit-install-%{tacc_system}.tar.gz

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
Summary: VisIt 3.5.0 local binary install
Group: System Environment/Base
# xcb-util/xkbcommon-x11 runtime deps for the bundled Qt6 xcb platform
# plugin (lib/qtplugins/platforms/libqxcb.so, which IS still bundled --
# genuinely built by this project's own Qt6, proper $ORIGIN RPATH already,
# unlike these raw AppStream/EPEL files). Same fix as Qt6/qt6-tar.spec and
# Paraview/paraview6-tar.spec: switched from bundling (rpm2cpio-extracted,
# zero-RPATH copies -- the actual trigger for a whole session's worth of
# patchelf alignment-corruption debugging on ls6) to Requires: on the
# target system's own packages. This comment claimed "prep_for_rpm.sh no
# longer copies these in" for a long time before that was actually true --
# only libQt6*.so* was ever stripped there; the full xcb/xkbcommon family
# (base libxcb + every xcb-* extension lib it bundles, plain xcb-util, and
# plain libxkbcommon) rode along uncorrected and kept hitting the same
# corruption bug. Actually fixed 2026-08-19, plus the two Requires: below
# that were missing even for what WAS already declared as system-provided.
Requires: xcb-util-cursor
Requires: xcb-util-image
Requires: xcb-util-keysyms
Requires: xcb-util-renderutil
Requires: xcb-util-wm
Requires: xcb-util
Requires: libxcb
Requires: libxkbcommon
Requires: libxkbcommon-x11
# ICU (libicui18n/libicuuc/libicudata) -- identical bug, identical fix.
# Confirmed live 2026-08-19 on ls6: the bundled copies hit the same
# patchelf $ORIGIN-backfill alignment corruption as the xcb family above,
# and ls6 already has real `libicu`/`libicu-devel` RPMs installed
# providing these exact libraries -- prep_for_rpm.sh now strips the
# bundled copies to match. Pinned to the exact installed version rather
# than a range: this spec targets ls6 specifically, not general
# portability across systems/versions (confirmed via `rpm -qf
# /usr/lib64/libicui18n.so.60` -> libicu-60.3-2.el8_1.x86_64), and ICU
# deliberately breaks ABI across versions (its SONAME embeds the version
# for exactly that reason), so an unversioned Requires: would silently
# accept a future libicu upgrade with a different, incompatible SONAME.
# Per-system (2026-09-29): vista (Rocky 9) has libicu-67.1-10.el9_6, and
# its promoted Qt6's libQt6Core NEEDs libicu*.so.67 -- pinned there by
# SONAME provide instead of exact version, so an el9 libicu errata rebuild
# (same SONAME) doesn't block installs. stampede3 not yet checked -- no
# ICU Requires: until it is.
%if "%{tacc_system}" == "ls6"
Requires: libicu = 60.3-2.el8_1
%endif
%if "%{tacc_system}" == "vista"
Requires: libicuuc.so.67()(64bit)
Requires: libicui18n.so.67()(64bit)
Requires: libicudata.so.67()(64bit)
%endif
%description package
VisIt 3.5.0 visualization software, built via build_visit against the
promoted Qt6 (TaccVisBuildSystem/Qt6/). Depends on the qt6 module
(load("qt6") in the modulefile) and the target system's own xcb-util/
xkbcommon-x11 packages (Requires: above) rather than bundling private
copies. Includes VisIt's own private Mesa/LLVM build (used by
vtk-osmesa's runtime OSMesa provider — see VTK/prep_for_rpm.sh). Installed
from a pre-built tarball, not rebuilt here.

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
# Reuses %{tacc_system} (defined above, near the includes) instead of
# re-deriving it from hostname here -- keeps this in lockstep with which
# Source0 tarball was actually selected, rather than two independent
# hostname sniffs that could in principle disagree.
TACC_SYSTEM=%{tacc_system}
if [ "$TACC_SYSTEM" = "unknown" ]; then
  echo "ERROR: unknown TACC system"; exit 1
fi

# ls6/stampede3 (2026-08-15): bumped to each system's actual latest Intel
# (intel/24.1, intel/26.0) -- the old intel/19.1.1/intel/24.0 backed onto
# gcc/9.4.0/an unconfirmed-but-older gcc respectively, too old for the
# promoted Qt6's GCC-13.2(+)-ABI need and the root cause of a whole
# session's worth of patchelf alignment-corruption debugging on ls6. See
# Visit/{ls6,stampede3}/visit.bld for the full reasoning.
#
# stampede3's impi/python pairing CONFIRMED against a real interactive
# check (2026-08-15): impi/21.18 is the one intel/26.0 actually needs (NOT
# impi/21.11, the old intel/24.0-era value this was first carried over
# from); python/3.12.11 replaces the old python/3.9.18 -- see
# Visit/stampede3/stampede3.env's own comment.
#
# ls6's impi/python pairing CONFIRMED against a real interactive check
# (2026-08-16): the old (impi/19.0.9, python3/3.9.7) pairing, carried over
# unchanged from the pre-2026-08-15 intel/19.1.1 build, doesn't resolve
# under intel/24.1 (Lmod rejects the load) -- `module purge; module load
# intel/24 impi/21.12 python; ml` confirms intel/24.1 + impi/21.12 +
# python/3.12.11 (the newer "python" namespace, not "python3") load
# together cleanly -- see Visit/ls6/ls6.env's own comment.
case $TACC_SYSTEM in
  frontera)  RUNTIME_MODULES='"gcc/13.2.0", "impi/21.9.0"' ;;
  ls6)       RUNTIME_MODULES='"intel/24.1", "impi/21.12", "python/3.12.11"' ;;
  stampede3) RUNTIME_MODULES='"intel/26.0", "impi/21.18", "python/3.12.11"' ;;
  # vista (2026-09-30): none. VisIt installs into gcc14/openmpi5, which
  # is only on MODULEPATH once a gcc (13.2/14.2/15.1 -- all provide the
  # libstdc++/libssp this gcc/13.2.0 build needs) and the gcc14 tree's
  # openmpi/5.0.5 (plain or CUDA) are loaded, so the tree placement
  # already guarantees both. Pinning gcc/13.2.0 here swapped the compiler
  # out from under gcc/14.2.0 users; the old ucc/ucx pins could clash with
  # the ucx openmpi's own module pulls in.
  vista)     RUNTIME_MODULES='' ;;
esac
if [ -n "$RUNTIME_MODULES" ]; then
  RUNTIME_DEPENDS="depends_on($RUNTIME_MODULES)"
  RUNTIME_HELP="Loading this module also loads $RUNTIME_MODULES -- VisIt's own compiler runtime and MPI, since this install doesn't bundle either."
else
  RUNTIME_DEPENDS="-- (none on this system: see RUNTIME_MODULES in the spec)"
  RUNTIME_HELP="Requires a gcc module and openmpi/5.0.5 already loaded -- this module is only visible once they are."
fi

# DejaVu's RPM installs its fonts under a different directory name depending
# on the OS family -- Rocky8 (ls6/vista) uses .../dejavu-sans-fonts, but
# Frontera's RHEL7-family image uses the shorter .../dejavu instead (that
# path doesn't exist there at all -- confirmed 2026-08-11 on a real Frontera
# node). stampede3 is grouped with frontera elsewhere in this repo (see
# tools/setup_deps.sh) as being on the same older OS family, so it likely
# has the same short name, but that's unverified -- only frontera has
# actually been checked, so only it is special-cased here.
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

# cp -a, not cp -r: install/current is a symlink (-> <version>/), must be
# preserved as a symlink, not followed/flattened. bin/visit's own version
# detection depends on it.
cp -a install/* %{INSTALL_DIR}/

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -a %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

# cp -a .../* above uses a bash glob that doesn't match dotfiles, so the
# canary touched above into the live/tmpfs %{INSTALL_DIR} never actually
# made it into $RPM_BUILD_ROOT via that copy -- touch it directly into
# BUILDROOT too. post-defines.inc's PERCENTpost hard-fails at install time
# if this file is missing from the shipped RPM.
touch $RPM_BUILD_ROOT/%{INSTALL_DIR}/.tacc_install_canary

# The tarball carries whatever modes the build account's umask produced --
# on ls6 (2026-09-27) 32 directories incl. install/, 3.5.0/, bin/, lib/,
# plugins/ came through as drwx------, and %defattr(-,...) below keeps
# modes as-is, so the installed tree would be unusable by anyone but
# root. Make everything world-readable, directories/executables
# world-searchable/executable, nothing group/world-writable.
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

cat > $RPM_BUILD_ROOT/%{MODULE_DIR}/%{MODULE_FILENAME} << EOF

local help_msg=[[
The %{MODULE_VAR} module defines the following environment variables:
TACC_%{MODULE_VAR}_DIR, TACC_%{MODULE_VAR}_LIB, TACC_%{MODULE_VAR}_INC and
TACC_%{MODULE_VAR}_BIN for the location of the %{MODULE_VAR} distribution, libraries,
include files, and tools respectively. $RUNTIME_HELP
]]

--help(help_msg)
help(help_msg)

whatis("Name: %{pkg_base_name}")
whatis("Version: %{pkg_version}%{dbg}")

%if "%{is_debug}" == "1"
setenv("TACC_%{MODULE_VAR}_DEBUG","1")
%endif

-- Not bundled here (unlike Paraview's fixup_bundle) -- see PERCENTinstall above
-- for the per-system derivation and the objdump/ldd evidence.
--
-- depends_on(), not load() (2026-09-23): load() always unloads every
-- module named here when visit itself is unloaded, even ones you'd
-- loaded yourself beforehand for unrelated work -- Lmod doesn't
-- reference-count load(). depends_on() does, and accepts the same
-- multi-module-name form load() does. Note this list still has no
-- isloaded() guard against an already-loaded, ABI-compatible alternate
-- compiler the way Qt6/Paraview's does -- VisIt's own per-system build
-- toolchain genuinely varies (see PERCENTinstall above), so an
-- alternate-compatible check would need different logic than
-- vis-apps.inc's, not a copy of it. Left as a follow-up.
$RUNTIME_DEPENDS

-- Qt6 core libs (libQt6*.so*) are no longer bundled either (2026-08-15 --
-- see prep_for_rpm.sh, which now deletes them from the staged copy) --
-- load the shared qt6 module instead, same pattern VTK's own modulefile
-- already uses. Not guarded with isloaded() the way Qt6/Paraview's own
-- load() of the compiler is: this is loading qt6 itself, not a compiler,
-- so there's no family("compiler") exclusivity risk here -- qt6 loading
-- cleanly coexists with whichever Intel/gcc compiler $RUNTIME_MODULES
-- above already loaded. Since 2026-09-25 qt6 is RPM-built into each
-- compiler tree (see Qt6/qt6-tar.spec), so this resolves to the qt6 in
-- VisIt's own compiler tree (intel24 on ls6). depends_on(), not load(),
-- for the same independently-loaded-module reason as $RUNTIME_MODULES
-- above.
-- Pinned to the Qt this was built against, so a newer qt6 installed
-- alongside never becomes what this loads by default.
depends_on("qt6/6.8.3")

-- Create environment variables.
local pkg_dir           = "%{INSTALL_DIR}"

family("%{pkg_base_name}")
prepend_path(    "PATH",                pathJoin(pkg_dir, "bin"))
-- Without this, Qt's font engine finds no fonts at all and renders text as
-- boxes/tofu instead of glyphs -- confirmed 2026-07-28 against a real
-- install. Same fix as Qt6/paraview6(-osmesa)-tar.spec's modulefiles --
-- set explicitly here too (harmless duplicate of qt6's own setenv of the
-- same variable/value, now that load("qt6") above pulls that in too)
-- rather than relying on load order.
setenv(          "QT_QPA_FONTDIR",       "$QT_FONTDIR")
-- Still no direct LD_LIBRARY_PATH prepend_path here -- genuinely-built
-- VisIt libraries keep their own \$ORIGIN-relative RUNPATH
-- (prep_for_rpm.sh's clean_rpaths backfill), so it's unneeded for those,
-- and setting it risks two-way shadowing against other loaded modules'
-- own LD_LIBRARY_PATH. See Paraview/RPM-PACKAGING-NOTES.md, "Modulefile:
-- don't set LD_LIBRARY_PATH", and this project's own RPM-PACKAGING-
-- NOTES.md point 4. Qt6's own core libs (no longer bundled) get their
-- LD_LIBRARY_PATH from load("qt6") above instead, same as VTK/ParaView.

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

# ── Site host profile (VisIt parallel launch via ibrun) ──────────────────
# VisIt looks for host profiles in <version>/.visit/hosts/, alongside the
# install, in addition to the user's own ~/.visit/hosts/ -- this is how
# TACC's existing production VisIt installs (e.g. Frontera's real
# gcc9_1/impi19_0/visit/3.3.3 module) ship a working parallel-launch
# profile with zero per-user setup. Confirmed 2026-08-05 by inspecting
# that real install directly, then verified end-to-end on a fresh Vista
# build/test tree before folding the fix in here.
#
# hostAliases (and, as of 2026-08-11, the host field itself -- see below)
# use the compute-node hostname prefix, not the whole *.{system}.tacc.utexas.edu
# domain. All four systems' compute nodes are "c*" (confirmed 2026-08-11
# against two real, different Vista node allocations -- c610-121 and
# c619-092 -- after an earlier claim that vista used "i*" turned out to be
# wrong).
case "%{tacc_system}" in
    frontera)  HOST_NICKNAME="TACC Frontera"  ;;
    ls6)       HOST_NICKNAME="TACC LS6"       ;;
    stampede3) HOST_NICKNAME="TACC Stampede3" ;;
    vista)     HOST_NICKNAME="TACC Vista"     ;;
    *)         HOST_NICKNAME="TACC %{tacc_system}" ;;
esac
# Vista special-cased (2026-09-03): unlike frontera/ls6/stampede3 (confirmed
# "c*"-only), Vista has multiple compute-node hostname prefixes -- "c*" was
# confirmed 2026-08-11 against c610-121/c619-092, but a real Grace-Grace
# (GG) allocation was confirmed live 2026-09-03 as "i614-062" instead,
# which "c*" doesn't match, causing clientHostDetermination="MachineName"
# to fail its self-match silently and fall back to a local serial launch
# regardless of activeProfile. Tried "[ci]*" first -- confirmed VisIt's
# glob matcher does NOT support bracket character classes (that pattern
# didn't match "i*" real hostnames at all); dropping the prefix constraint
# entirely instead ("*.vista...", no leading literal character) covers
# both known prefixes (and any other Vista node type not yet seen) with a
# plain wildcard, which is confirmed to work. No risk of over-matching
# another system's node -- each system has its own domain suffix.
case "%{tacc_system}" in
    vista)  HOST_ALIASES="*.vista.tacc.utexas.edu" ;;
    *)      HOST_ALIASES="c*.%{tacc_system}.tacc.utexas.edu" ;;
esac

# host field itself (not just hostAliases): confirmed 2026-08-11 on a real
# Vista node that VisIt's clientHostDetermination="MachineName" self-match
# accepts a glob pattern here, not just an exact hostname. A profile whose
# host is the exact compute-node name (e.g. "c619-092.vista.tacc.utexas.edu")
# gets recognized as "this is me" and launched directly (no SSH); a static
# name like "vista.tacc.utexas.edu" never matches any real compute node and
# always goes through SSH, which was hanging/erroring in practice. Using the
# same wildcard here as HOST_ALIASES gets the no-SSH local-launch behavior
# for whichever node a job actually lands on, without per-user/per-job setup
# -- confirmed working end-to-end (parallel engine_par launch, ibrun) against
# a live install with this exact pattern before folding it in here.
HOST_PATTERN="$HOST_ALIASES"

# Schema note (2026-08-11): this used to match the *old* production host
# profile format (verified 2026-08-05 against Frontera's real
# gcc9_1/impi19_0/visit/3.3.3 module) -- but that reference predates VisIt
# 3.5.0's own host-profile schema, which turns out to have grown a batch of
# new fields (userName, sshCommand*, useGateway/gatewayHost, maximumNodes*/
# maximumProcessors* at the machine level; GPUsPerNode, XArguments,
# launchXServers, XDisplay, numThreads, constrainNodeProcs, allowableNodes,
# allowableProcs per LaunchProfile) that the old-schema file was missing.
# Confirmed 2026-08-11 on a real Vista node: a profile missing these new
# fields doesn't error -- mdserver just silently never launches, no matter
# what host/launchMethod it specifies, which is a much nastier failure mode
# than a clean parse error. Reference for the corrected schema below: VisIt
# 3.5.0's own Host Profiles GUI editor, used to build a working parallel
# localhost profile on Vista, then exported and diffed against the old file
# to find what was missing (see SESSION-HANDOFF.md).
# NESTED under %{pkg_version}, not directly in %{INSTALL_DIR} -- confirmed
# live 2026-08-19 (RPM-relocation test on stampede3) that VisIt's own
# host_profile.py globs $VISITHOME/.visit/hosts/*.xml where $VISITHOME
# resolves one level *below* %{INSTALL_DIR} (matching where `current` ->
# %{pkg_version} points and where bin/'s own frontendlauncher-relative
# lookup lands), not %{INSTALL_DIR} itself -- this comment block already
# said "in <version>/.visit/hosts/" above, but the code below it was
# actually writing straight to %{INSTALL_DIR}/.visit/hosts/, missing that
# path component entirely. That means every real RPM install shipped
# before this fix has its correct, spec-generated profile sitting
# somewhere VisIt never looks, while visit.bld's own build-time profile
# (directory=$INSTALL, the *build machine's* local build path -- see
# Visit/{system}/visit.bld's own host-profile block) survives untouched at
# the path that's actually consulted, silently breaking parallel engine
# launch for any real end user. Writing here, after visit.bld's copy of
# install/* landed in %{INSTALL_DIR} above, overwrites that stale one in
# place rather than leaving both to coexist confusingly.
mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}/%{pkg_version}/.visit/hosts
cat > $RPM_BUILD_ROOT/%{INSTALL_DIR}/%{pkg_version}/.visit/hosts/host_tacc_%{tacc_system}.xml << EOF
<?xml version="1.0"?>
<Object name="MachineProfile">
    <Field name="hostNickname" type="string">"$HOST_NICKNAME"</Field>
    <Field name="host" type="string">"$HOST_PATTERN"</Field>
    <Field name="userName" type="string"></Field>
    <Field name="hostAliases" type="string">"$HOST_ALIASES"</Field>
    <Field name="directory" type="string">"%{INSTALL_DIR}"</Field>
    <Field name="shareOneBatchJob" type="bool">false</Field>
    <Field name="sshPortSpecified" type="bool">false</Field>
    <Field name="sshPort" type="int">22</Field>
    <Field name="sshCommandSpecified" type="bool">false</Field>
    <Field name="sshCommand" type="stringVector">"ssh" </Field>
    <Field name="useGateway" type="bool">false</Field>
    <Field name="gatewayHost" type="string"></Field>
    <Field name="clientHostDetermination" type="string">"MachineName"</Field>
    <Field name="manualClientHostName" type="string">""</Field>
    <Field name="tunnelSSH" type="bool">false</Field>
    <Field name="maximumNodesValid" type="bool">false</Field>
    <Field name="maximumNodes" type="int">1</Field>
    <Field name="maximumProcessorsValid" type="bool">false</Field>
    <Field name="maximumProcessors" type="int">1</Field>
    <Object name="LaunchProfile">
        <Field name="timeout" type="int">480</Field>
        <Field name="numProcessors" type="int">1</Field>
        <Field name="numNodesSet" type="bool">false</Field>
        <Field name="numNodes" type="int">1</Field>
        <Field name="partitionSet" type="bool">false</Field>
        <Field name="partition" type="string"></Field>
        <Field name="bankSet" type="bool">false</Field>
        <Field name="bank" type="string"></Field>
        <Field name="timeLimitSet" type="bool">false</Field>
        <Field name="timeLimit" type="string"></Field>
        <Field name="launchMethodSet" type="bool">false</Field>
        <Field name="launchMethod" type="string"></Field>
        <Field name="forceStatic" type="bool">true</Field>
        <Field name="forceDynamic" type="bool">false</Field>
        <Field name="active" type="bool">false</Field>
        <Field name="arguments" type="stringVector"></Field>
        <Field name="parallel" type="bool">false</Field>
        <Field name="launchArgsSet" type="bool">false</Field>
        <Field name="launchArgs" type="string">""</Field>
        <Field name="sublaunchArgsSet" type="bool">false</Field>
        <Field name="sublaunchArgs" type="string">""</Field>
        <Field name="sublaunchPreCmdSet" type="bool">false</Field>
        <Field name="sublaunchPreCmd" type="string">""</Field>
        <Field name="sublaunchPostCmdSet" type="bool">false</Field>
        <Field name="sublaunchPostCmd" type="string">""</Field>
        <Field name="machinefileSet" type="bool">false</Field>
        <Field name="machinefile" type="string">""</Field>
        <Field name="visitSetsUpEnv" type="bool">false</Field>
        <Field name="canDoHWAccel" type="bool">false</Field>
        <Field name="GPUsPerNode" type="int">1</Field>
        <Field name="XArguments" type="string"></Field>
        <Field name="launchXServers" type="bool">false</Field>
        <Field name="XDisplay" type="string">:%%l</Field>
        <Field name="numThreads" type="int">0</Field>
        <Field name="constrainNodeProcs" type="bool">false</Field>
        <Field name="allowableNodes" type="intVector"></Field>
        <Field name="allowableProcs" type="intVector"></Field>
        <Field name="profileName" type="string">"serial"</Field>
    </Object>
    <Object name="LaunchProfile">
        <Field name="timeout" type="int">480</Field>
        <Field name="numProcessors" type="int">32</Field>
        <Field name="numNodesSet" type="bool">true</Field>
        <Field name="numNodes" type="int">1</Field>
        <Field name="partitionSet" type="bool">false</Field>
        <Field name="partition" type="string"></Field>
        <Field name="bankSet" type="bool">false</Field>
        <Field name="bank" type="string"></Field>
        <Field name="timeLimitSet" type="bool">false</Field>
        <Field name="timeLimit" type="string"></Field>
        <Field name="launchMethodSet" type="bool">true</Field>
        <Field name="launchMethod" type="string">"ibrun"</Field>
        <Field name="forceStatic" type="bool">true</Field>
        <Field name="forceDynamic" type="bool">false</Field>
        <Field name="active" type="bool">false</Field>
        <Field name="arguments" type="stringVector"></Field>
        <Field name="parallel" type="bool">true</Field>
        <Field name="launchArgsSet" type="bool">false</Field>
        <Field name="launchArgs" type="string">""</Field>
        <Field name="sublaunchArgsSet" type="bool">false</Field>
        <Field name="sublaunchArgs" type="string">""</Field>
        <Field name="sublaunchPreCmdSet" type="bool">false</Field>
        <Field name="sublaunchPreCmd" type="string">""</Field>
        <Field name="sublaunchPostCmdSet" type="bool">false</Field>
        <Field name="sublaunchPostCmd" type="string">""</Field>
        <Field name="machinefileSet" type="bool">false</Field>
        <Field name="machinefile" type="string">""</Field>
        <Field name="visitSetsUpEnv" type="bool">true</Field>
        <Field name="canDoHWAccel" type="bool">false</Field>
        <Field name="GPUsPerNode" type="int">1</Field>
        <Field name="XArguments" type="string"></Field>
        <Field name="launchXServers" type="bool">false</Field>
        <Field name="XDisplay" type="string">:%%l</Field>
        <Field name="numThreads" type="int">0</Field>
        <Field name="constrainNodeProcs" type="bool">false</Field>
        <Field name="allowableNodes" type="intVector"></Field>
        <Field name="allowableProcs" type="intVector"></Field>
        <Field name="profileName" type="string">"parallel"</Field>
    </Object>
    <Field name="activeProfile" type="int">1</Field>
</Object>
EOF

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
