# qt6-vtk — Qt6 + VTK smoke test

Minimal Qt6 + VTK app: a cone in a `QVTKOpenGLNativeWidget`, tumbled with
the mouse via VTK's standard trackball-camera interactor style
(left-click-drag). Exists to confirm the promoted Qt6 build and a VTK
build actually link and run together at runtime — not a real application.

## Build

Point `CMAKE_PREFIX_PATH` at both installs. After extracting/testing an
RPM via `local-modules.sh` (see the top-level `README.md`'s "Usage —
testing a built RPM without installing it"), the env vars it exports work
directly:

```bash
cd <wherever you extracted the RPMs>
source local-modules.sh vtk   # pulls in qt6 too, exports QT6_DIR/VTK_DIR

cd <TaccVisBuildSystem>/testing/qt6-vtk
mkdir -p build && cd build
cmake .. -DCMAKE_PREFIX_PATH="$QT6_DIR;$VTK_DIR"
make -j4
./cone_test
```

Or point `CMAKE_PREFIX_PATH` directly at a `build.sh`-produced install
tree instead, e.g. `Qt6/build/$SYSTEM/qt6;VTK/build/$SYSTEM/vtk-install`.

## Note

Needs a real `DISPLAY` (X11 forwarding, VNC, or a console session) — this
is a GUI app, not an offscreen/OSMesa one. On a plain SSH session with no
`DISPLAY` set, Qt fails to open the window rather than silently rendering
nothing.
