cmake_minimum_required(VERSION 3.16)
project(cone_test LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

# Point CMAKE_PREFIX_PATH at the promoted Qt6 install and the VTK install,
# e.g. after `source local-modules.sh vtk`:
#   cmake .. -DCMAKE_PREFIX_PATH="$QT6_DIR;$VTK_DIR"
find_package(Qt6 REQUIRED COMPONENTS Widgets)
find_package(VTK REQUIRED COMPONENTS
    CommonColor
    CommonCore
    FiltersSources
    GUISupportQt
    InteractionStyle
    RenderingCore
    RenderingOpenGL2
    RenderingQt
)

add_executable(cone_test main.cpp)
target_link_libraries(cone_test PRIVATE Qt6::Widgets ${VTK_LIBRARIES})

# VTK 9's module system needs this to register the OpenGL2 rendering
# backend (and other autoinit-dependent factories) at runtime.
vtk_module_autoinit(TARGETS cone_test MODULES ${VTK_LIBRARIES})
