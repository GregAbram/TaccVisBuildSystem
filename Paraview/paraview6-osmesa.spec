#
# Greg Abram
# 2026-06-29
#
# ParaView 6.1 OSMesa/MPI build (superbuild) for TACC systems
# Server-side rendering variant — no GUI, no Qt, with MPI.
#
# Typical Command-Line Example:
# ./build_rpm.sh paraview6-osmesa.spec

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
Source: %{pkg_base_name}_%{pkg_version}.gz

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
with pvserver/pvbatch.

%package %{MODULEFILE}
Summary: ParaView 6.1 OSMesa/MPI modulefile
%description modulefile
ParaView 6.1 OSMesa/MPI modulefile for TACC HPC systems.

%description
ParaView 6.1 visualization software built via the paraview-superbuild.
OSMesa/MPI variant for server-side rendering on TACC HPC systems.

%prep

git clone --depth 1 https://gitlab.kitware.com/paraview/paraview-superbuild.git paraview-osmesa
cd paraview-osmesa
git submodule update --init --recursive

#---------------------------------------
%build
#---------------------------------------

echo ======================= `pwd` BUILD

# Setup modules

%include system-load.inc
%include compiler-defines.inc
%include mpi-defines.inc

module purge

%include compiler-load.inc
%include mpi-load.inc

# ── Detect TACC system ──────────────────────────────────────────────────
HN=$(hostname -f 2>/dev/null || hostname)
if   echo "$HN" | grep -qi frontera;  then TACC_SYSTEM=frontera
elif echo "$HN" | grep -qi ls6;       then TACC_SYSTEM=ls6
elif echo "$HN" | grep -qi stampede3; then TACC_SYSTEM=stampede3
elif echo "$HN" | grep -qi vista;     then TACC_SYSTEM=vista
else echo "ERROR: unknown TACC system"; exit 1
fi
echo "Detected TACC system: $TACC_SYSTEM"

# ── Load system-specific modules ──────────────────────────────────────
case $TACC_SYSTEM in
  frontera)
    module load gcc/13.2.0 cmake/3.29.5 impi/21.9.0
    export LD_LIBRARY_PATH=/home1/apps/gcc/13.2.0/lib64:/home1/apps/gcc/13.2.0/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
    ;;
  ls6)
    module load gcc/13.2.0 cmake/3.31.5 impi/21.12 python/3.12.11
    ;;
  stampede3)
    module load gcc/13.2.0 cmake/3.31.9 openmpi/5.0.8 python/3.12.11
    ;;
  vista)
    module load gcc/13.2.0 cmake/3.31.5 openmpi/5.0.5
    ;;
esac

export CC=gcc CXX=g++

# ── nproc limiter (prevent OOM on compute nodes) ─────────────────────
mkdir -p /tmp/nproc-wrapper
printf '#!/bin/bash\necho 32\n' > /tmp/nproc-wrapper/nproc
chmod +x /tmp/nproc-wrapper/nproc
export PATH=/tmp/nproc-wrapper:$PATH

# ── SameFileError fix (/work and /work2 are the same Lustre inode) ───
mkdir -p /tmp/py-fixup
cat > /tmp/py-fixup/sitecustomize.py <<'PYEOF'
import shutil as _shutil
_orig = _shutil.copyfile
def _safe(src, dst, **kw):
    try: return _orig(src, dst, **kw)
    except _shutil.SameFileError: pass
_shutil.copyfile = _safe
PYEOF
export PYTHONPATH=/tmp/py-fixup${PYTHONPATH:+:$PYTHONPATH}

# ── ldconfig/find wrappers for ls6 (filter Dell srvadmin stderr) ─────
case $TACC_SYSTEM in
  ls6)
    mkdir -p /tmp/fixup-wrapper
    cat > /tmp/fixup-wrapper/ldconfig <<'WEOF'
#!/bin/bash
exec /sbin/ldconfig "$@" 2> >(grep -vE -e "Can't stat" -e "given more than once" -e "srvadmin" >&2)
WEOF
    cat > /tmp/fixup-wrapper/find <<'WEOF'
#!/bin/bash
exec /usr/bin/find "$@" 2> >(grep -vE -e "Too many levels of symbolic links" >&2)
WEOF
    chmod +x /tmp/fixup-wrapper/ldconfig /tmp/fixup-wrapper/find
    export PATH=/tmp/fixup-wrapper:$PATH
    ;;
esac

cd paraview-osmesa

# ── Patch: OSPRay denoiser follows OIDN setting ──────────────────────
OSPRAY_CMAKE=superbuild/projects/ospray.cmake
if grep -q 'OSPRAY_MODULE_DENOISER:BOOL=OFF' "$OSPRAY_CMAKE" 2>/dev/null; then
  sed -i 's|OSPRAY_MODULE_DENOISER:BOOL=OFF|OSPRAY_MODULE_DENOISER:BOOL=${openimagedenoise_enabled}|' "$OSPRAY_CMAKE"
  echo "Patched ospray.cmake: OSPRAY_MODULE_DENOISER follows openimagedenoise_enabled"
fi

# ── Vista aarch64 patches ────────────────────────────────────────────
if [[ "$TACC_SYSTEM" == "vista" ]]; then
  echo "Vista: apply aarch64 patches if needed"
fi

mkdir -p build
cd build

# ── System-specific cmake flags ──────────────────────────────────────
EXTRA_CMAKE_ARGS=""
case $TACC_SYSTEM in
  frontera)
    EXTRA_CMAKE_ARGS="-DENABLE_adios2=OFF"
    ;;
  vista)
    EXTRA_CMAKE_ARGS="-DENABLE_openimagedenoise=OFF"
    ;;
esac

cmake .. \
  -G"Unix Makefiles" \
  -DCMAKE_INSTALL_PREFIX=%{INSTALL_DIR} \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER=gcc \
  -DCMAKE_CXX_COMPILER=g++ \
  -DCMAKE_PREFIX_PATH=%{INSTALL_DIR} \
  -DCMAKE_C_FLAGS="-fno-stack-protector" \
  -DCMAKE_CXX_FLAGS="-fno-stack-protector" \
  -DCMAKE_EXE_LINKER_FLAGS="-lssp -no-pie" \
  -DCMAKE_SHARED_LINKER_FLAGS="-lssp" \
  -DCMAKE_MODULE_LINKER_FLAGS="-lssp" \
  -DENABLE_osmesa=ON \
  -DENABLE_qt=OFF \
  -DENABLE_mpi=ON \
  -DUSE_SYSTEM_mpi=ON \
  -DENABLE_ospray=ON \
  -DENABLE_ispc=ON \
  -DENABLE_embree=ON \
  -DENABLE_openimagedenoise=ON \
  -DENABLE_catalyst=ON \
  -DENABLE_adios2=ON \
  -DENABLE_netcdf=ON \
  -DPARAVIEW_EXTRA_CMAKE_ARGUMENTS="-DPARAVIEW_USE_QT=OFF;-DPARAVIEW_USE_MPI=ON;-DVTK_USE_X=OFF;-DVTK_USE_WAYLAND=OFF;-DVTK_USE_Wayland=OFF;-DVTK_OPENGL_HAS_OSMESA=ON;-DVTK_DEFAULT_RENDER_WINDOW_HEADLESS=ON" \
  $EXTRA_CMAKE_ARGS

make -j10

echo ============ BUILD DONE

#---------------------------------------
%install
#---------------------------------------

echo ================= INSTALL ENTRY

# Setup modules

%include system-load.inc
%include compiler-defines.inc
%include mpi-defines.inc

module purge

%include compiler-load.inc
%include mpi-load.inc

# ── Detect TACC system ──────────────────────────────────────────────────
HN=$(hostname -f 2>/dev/null || hostname)
if   echo "$HN" | grep -qi frontera;  then TACC_SYSTEM=frontera
elif echo "$HN" | grep -qi ls6;       then TACC_SYSTEM=ls6
elif echo "$HN" | grep -qi stampede3; then TACC_SYSTEM=stampede3
elif echo "$HN" | grep -qi vista;     then TACC_SYSTEM=vista
else echo "ERROR: unknown TACC system"; exit 1
fi

case $TACC_SYSTEM in
  frontera)
    module load gcc/13.2.0 cmake/3.29.5 impi/21.9.0
    export LD_LIBRARY_PATH=/home1/apps/gcc/13.2.0/lib64:/home1/apps/gcc/13.2.0/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
    ;;
  ls6)
    module load gcc/13.2.0 cmake/3.31.5 impi/21.12 python/3.12.11
    ;;
  stampede3)
    module load gcc/13.2.0 cmake/3.31.9 openmpi/5.0.8 python/3.12.11
    ;;
  vista)
    module load gcc/13.2.0 cmake/3.31.5 openmpi/5.0.5
    ;;
esac

export CC=gcc CXX=g++

# ── SameFileError fix ────────────────────────────────────────────────
mkdir -p /tmp/py-fixup
cat > /tmp/py-fixup/sitecustomize.py <<'PYEOF'
import shutil as _shutil
_orig = _shutil.copyfile
def _safe(src, dst, **kw):
    try: return _orig(src, dst, **kw)
    except _shutil.SameFileError: pass
_shutil.copyfile = _safe
PYEOF
export PYTHONPATH=/tmp/py-fixup${PYTHONPATH:+:$PYTHONPATH}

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

echo ========== INSTALL 1

cd paraview-osmesa/build
make install

echo ========== INSTALL 2

mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -r %{INSTALL_DIR}/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/

echo ========== INSTALL 3

umount %{INSTALL_DIR}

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
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "lib"))
prepend_path(    "MODULEPATH",         "%{MODULE_PREFIX}/%{pkg_base_name}%{pkg_version}/modulefiles")

setenv( "%{MODULE_VAR}_DIR",            pkg_dir)
setenv( "TACC_%{MODULE_VAR}_DIR",       pkg_dir)
setenv( "TACC_%{MODULE_VAR}_INC",       pathJoin(pkg_dir, "include"))
setenv( "TACC_%{MODULE_VAR}_LIB",       pathJoin(pkg_dir, "lib"))
setenv( "TACC_%{MODULE_VAR}_BIN",       pathJoin(pkg_dir, "bin"))
EOF

%{SPEC_DIR}/checkModuleSyntax $RPM_BUILD_ROOT/%{MODULE_DIR}/%{version}.lua

echo ============================== INSTALL EXIT

%files %{PACKAGE}
  %defattr(-,root,install,)
  %{INSTALL_DIR}

%files %{MODULEFILE}
  %defattr(-,root,install,)
  %{MODULE_DIR}

%clean
rm -rf $RPM_BUILD_ROOT

%changelog
