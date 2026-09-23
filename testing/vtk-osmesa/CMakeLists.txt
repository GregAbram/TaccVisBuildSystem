cmake_minimum_required(VERSION 3.16)
project(cone_osmesa_test LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Point CMAKE_PREFIX_PATH at the vtk-osmesa install, e.g. after
# `source local-modules.sh vtk-osmesa`:
#   cmake .. -DCMAKE_PREFIX_PATH="$VTK_OSMESA_DIR"
# No Qt6 needed -- vtk-osmesa is the headless/MPI variant, no GUI toolkit
# linked at all.
find_package(VTK REQUIRED COMPONENTS
    CommonColor
    CommonCore
    FiltersSources
    IOImage
    RenderingCore
    RenderingOpenGL2
)

add_executable(cone_osmesa_test main.cpp)
target_link_libraries(cone_osmesa_test PRIVATE ${VTK_LIBRARIES})

# VTK 9's module system needs this to register the OpenGL2/OSMesa rendering
# backend at runtime.
vtk_module_autoinit(TARGETS cone_osmesa_test MODULES ${VTK_LIBRARIES})
