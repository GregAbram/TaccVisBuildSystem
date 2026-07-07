Summary: Paraview install

# Give the package a base name
%define pkg_base_name paraview
%define MODULE_VAR    PARAVIEW

# Create some macros (spec file variables)
%define major_version 5
%define minor_version 13
%define micro_version 3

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

Release: 0%{?dist}
Packager: TACC -- gda@tacc.utexas.edu
License: GPL
Source: %{pkg_base_name}_%{pkg_version}.gz

Group: System Environment/Base

%define debug_package %{nil}
%define _build_id_links none

%global _python_bytecompile_errors_terminate_build 0

%package %{PACKAGE}
Summary: PARAVIEW local binary install
Group: System Environment/Base
%description package
The paraview package contains the paraview visualization software from Kitware. The package
contains the precompiled binary and any libraries needed to support the various
third party components

%package %{MODULEFILE}
Summary: PARAVIEW local binary install
Group: System Environment/Base
%description modulefile
The paraview package contains the paraview visualization software from Kitware. The package
contains the precompiled binary and any libraries needed to support the various
sthird party components

%description
The paraview package contains the paraview visualization software from Kitware. The package
contains the precompiled binary and any libraries needed to support the various
sthird party components

%prep

git clone https://gitlab.kitware.com/paraview/paraview-superbuild.git paraview
cd paraview
git checkout v%{major_version}.%{minor_version}.%{micro_version}
git submodule update --init --recursive

#---------------------------------------
%build
#---------------------------------------

# Setup modules

%include system-load.inc
%include compiler-defines.inc

module purge

%include compiler-load.inc

module load gcc/11.2.0 python3/3.9.7 cmake/3.31.5 qt5/5.14.2 boost
export CC=gcc CXX=g++

cd paraview
mkdir -p build
cd build

cmake .. \
  -DCMAKE_INSTALL_PREFIX=%{INSTALL_DIR} \
  -DBUILD_TESTING=OFF \
  -DENABLE_adios2=ON \
  -DENABLE_catalyst=ON \
  -DENABLE_cinemaexport=OFF \
  -DENABLE_cosmotools=ON \
  -DENABLE_gdal=ON \
  -DENABLE_ospray=ON \
  -DENABLE_embree=ON \
  -DENABLE_ispc=ON \
  -DENABLE_qt5=ON \
  -DENABLE_visitbridge=ON \
  -DENABLE_vortexfinder2=ON \
  -DENABLE_hdf5=ON \
  -DENABLE_netcdf=ON \
  -Dqt5_ENABLE_MULTIMEDIA=OFF \
  -DUSE_SYSTEM_boost=ON \
  -DUSE_SYSTEM_qt5=ON \
  -DUSE_SYSTEM_mpi=ON \
  -DUSE_SYSTEM_bzip2=ON \
  -DUSE_SYSTEM_numpy=ON \
  -DUSE_SYSTEM_pkgconf=ON \
  -DUSE_SYSTEM_python3=ON \
  -DUSE_SYSTEM_qt5=ON \
  -DUSE_SYSTEM_zlib=ON

test -e superbuild/sb-paraview-configure.cmake && \
  sed -i 's/\(CMAKE_CXX_STANDARD:STRING=\)11/\117/' superbuild/sb-paraview-configure.cmake

make download-all

test -e superbuild/tbb/src/cmake/compilers/GNU.cmake && \
  sed -i 's/-fstack-protector-strong//' superbuild/tbb/src/cmake/compilers/GNU.cmake

test -e superbuild/boost/src/libs/filesystem/src/unique_path.cpp && \
  sed -i "28i#define BOOST_FILESYSTEM_DISABLE_GETRANDOM" superbuild/boost/src/libs/filesystem/src/unique_path.cpp

for i in superbuild/sb-*cmake ; do
        sed -i  's/gmake;-j[0-9][0-9]*")/gmake;-j5")/' $i
        sed -i  's/USE_MPI:STRING=TRUE/USE_MPI:STRING=FALSE/g' $i
        sed -i  's/USE_MPI:BOOL=TRUE/USE_MPI:BOOL=FALSE/g' $i
        sed -i  's/ENABLE_PARALLEL:BOOL=ON/ENABLE_PARALLEL:BOOL=FALSE/g' $i
done


#---------------------------------------
%install
#---------------------------------------

# Setup modules

%include system-load.inc
%include compiler-defines.inc

module purge

%include compiler-load.inc

module load gcc/11.2.0 python3/3.9.7 cmake/3.31.5 qt5/5.14.2 boost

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


cd paraview/build
make install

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
prepend_path(    "LD_LIBRARY_PATH",     pathJoin(pkg_dir, "lib"))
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

