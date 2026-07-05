Summary: Paraview_OSMesa install

# Give the package a base name
%define pkg_base_name paraview_osmesa
%define MODULE_VAR    PARAVIEW_OSMESA

# Create some macros (spec file variables)
%define major_version 5
%define minor_version 13
%define micro_version 3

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
License: GPL
Source: %{pkg_base_name}_%{pkg_version}.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

## global _missing_build_ids_terminate_build 0
%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: PARAVIEW_OSMESA local binary install
Group: System Environment/Base
%description package
The paraview package contains the paraview visualization software from Kitware. The packagecontains the precompiled binary and any libraries needed to support the various third party components

%package %{MODULEFILE}
Summary: PARAVIEW_OSMESA local binary install
%description modulefile
The paraview package contains the paraview visualization software from Kitware. The package
contains the precompiled binary and any libraries needed to support the various
sthird party components
%description
The paraview package contains the paraview visualization software from Kitware. The package
contains the precompiled binary and any libraries needed to support the various
sthird party components

%prep

%if 1 == 1

git clone https://gitlab.kitware.com/paraview/paraview-superbuild.git paraview-osmesa
cd paraview-osmesa
git checkout v%{major_version}.%{minor_version}.%{micro_version}
git submodule update --init --recursive


%else

echo SKIPPING PREP

%endif

#---------------------------------------
%build
#---------------------------------------

%if 1 == 1

echo ======================= `pwd` BUILD

# Setup modules

%include system-load.inc
%include compiler-defines.inc
%include mpi-defines.inc

module purge

%include compiler-load.inc
%include mpi-load.inc

module load \
        python3/3.11.8 \
        boost/1.86.0 \
        ucx/1.18.1 \
        qt5/5.14.2 \
        cmake/3.31.5 

export CC=gcc CXX=g++

cd paraview-osmesa
mkdir -p build
cd build

cmake .. \
  -DCMAKE_INSTALL_PREFIX=%{INSTALL_DIR} \
  -DBUILD_TESTING=OFF \
  -DENABLE_osmesa=ON \
  -DENABLE_adios2=ON \
  -DENABLE_catalyst=ON \
  -DENABLE_cinemaexport=OFF \
  -DENABLE_cosmotools=ON \
  -DENABLE_gdal=ON \
  -DENABLE_ospray=OFF \
  -DENABLE_embree=OFF \
  -DENABLE_ispc=OFF \
  -DENABLE_hdf5=ON \
  -DENABLE_netcdf=ON \
  -DENABLE_visitbridge=ON \
  -DENABLE_vortexfinder2=ON \
  -Dqt5_ENABLE_MULTIMEDIA=OFF \
  -DUSE_SYSTEM_boost=ON \
  -DUSE_SYSTEM_mpi=ON \
  -DUSE_SYSTEM_bzip2=ON \
  -DUSE_SYSTEM_mpi=ON \
  -DUSE_SYSTEM_numpy=ON \
  -DUSE_SYSTEM_pkgconf=ON \
  -DUSE_SYSTEM_python3=ON \
  -DUSE_SYSTEM_zlib=ON

make download-all 

test -e superbuild/adios2/src/thirdparty/yaml-cpp/yaml-cpp/src/emitterutils.cpp && sed -i '1i#include <cstdint>' superbuild/adios2/src/thirdparty/yaml-cpp/yaml-cpp/src/emitterutils.cpp
test -e superbuild/paraview/src/VTK/ThirdParty/netcdf/vtknetcdf/CMakeLists.txt && sed -i '1iinclude(CheckTypeSize)' superbuild/paraview/src/VTK/ThirdParty/netcdf/vtknetcdf/CMakeLists.txt
test -e superbuild/cdf/CMakeLists.txt && sed -i '1iinclude(CheckTypeSize)' superbuild/paraview/src/VTK/ThirdParty/netcdf/vtknetcdf/CMakeLists.txt
test -e superbuild/llvm/src/llvm/include/llvm/ADT/SmallVector.h && sed -i '1i#include <cstdint>' superbuild/llvm/src/llvm/include/llvm/ADT/SmallVector.h
test -e superbuild/sb-pythonwheel-install.cmake && sed -i 's/\/bin\/pip-3/pip3/' superbuild/sb-pythonwheel-install.cmake

for i in superbuild/sb-*cmake ; do sed -i  's/gmake;-j[0-9][0-9]*")/gmake;-j5")/' $i  ; done

make

echo ============ BUILD DONE

%else

echo SKIPPING BUILD

%endif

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

module load \
        python3/3.11.8 \
        boost/1.86.0 \
        ucx/1.18.1 \
        qt5/5.14.2 \
        cmake/3.31.5 

export CC=gcc CXX=g++

# export PATH=/root/gda/cmake/install/bin:$PATH

export CC=gcc CXX=g++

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

# mount -t tmpfs tmpfs %{INSTALL_DIR}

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

