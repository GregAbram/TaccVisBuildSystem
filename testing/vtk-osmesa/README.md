# vtk-osmesa — headless VTK smoke test

Minimal VTK app: renders a cone entirely offscreen (no X display, no Qt)
and writes it to a PNG. Exists to confirm the `vtk-osmesa` build actually
resolves and renders through `libOSMesa.so` at runtime — not a real
application. Companion to `testing/qt6-vtk`, which covers the GUI variant
instead.

## Build

```bash
cd <wherever you extracted the vtk-osmesa RPM>
source local-modules.sh vtk-osmesa   # exports VTK_OSMESA_DIR, and sets
                                      # LD_LIBRARY_PATH to VisIt's private
                                      # Mesa/LLVM build that provides
                                      # libOSMesa.so at runtime

cd <TaccVisBuildSystem>/testing/vtk-osmesa
mkdir -p build && cd build
cmake .. -DCMAKE_PREFIX_PATH="$VTK_OSMESA_DIR"
make -j4
./cone_osmesa_test out.png
```

Or point `CMAKE_PREFIX_PATH` directly at a `build.sh`-produced install
tree instead, e.g. `VTK/build/$SYSTEM/vtk-osmesa-install` — but you'll
need to set `LD_LIBRARY_PATH` to VisIt's Mesa/LLVM build yourself in that
case, since that's normally `local-modules.sh`'s job (see
`VTK/NOTES.md`'s notes on `vtk-osmesa`'s runtime OSMesa provider).

## Note

No `DISPLAY` needed at all — that's the point of this variant. If it
fails to render, the first thing to check is whether `libOSMesa.so`
actually resolved (`ldd` on the built `cone_osmesa_test` binary won't show
it directly, since it's `dlopen()`'d at runtime, not linked — check
`LD_LIBRARY_PATH` includes the Mesa/LLVM lib dirs instead).
