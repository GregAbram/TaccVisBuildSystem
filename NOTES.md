# TaccVtkBuildTree — Planning Notes

**Status: placeholder only.** No build scripts exist yet. This directory holds the
per-system skeleton (`frontera/`, `ls6/`, `stampede3/`, `vista/`) reserved for a future
build system for standalone VTK on TACC systems, mirroring the conventions of
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) (TPBS) and
[TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem) (TVBS). Deliberately not started
yet — see "Why this is tabled" below.

---

## Why this is tabled

Both a standalone VTK build and VisIt's Frontera build (see TVBS's
`RPM-PACKAGING-NOTES.md`) currently have, or would have, a Qt dependency that points at
**TPBS's own private Qt6 build** (`TaccParaviewBuildSystem/build/frontera/qt6`) rather
than a proper system module — that's the `EXTERNAL_QT_DIR` pattern VisIt's
`frontera/visit.bld` already uses, and building VTK against the same private tree would
introduce a third project depending on it.

The plan is to get a proper, admin-managed `qt6` TACC module prepared and installed
instead. Once that exists, both VisIt-on-Frontera and a new VTK build should point at
`module load qt6` directly rather than at anyone's private build tree. Starting either
effort now would mean building on a foundation known to be temporary, and paying for
an HPC-scale rebuild a second time once the module lands. **Decision: wait for the
`qt6` module, then build straightforwardly against it.**

---

## VTK's dependency model — the key difference from the ParaView superbuild

VTK is not a superbuild. It has one global toggle, `VTK_USE_EXTERNAL` (default `OFF` —
vendor everything), plus a per-module override
(`VTK_MODULE_USE_EXTERNAL_VTK_<name>`) for each of ~40 `ThirdParty/` modules. So the
design question isn't "build everything vs. use system" the way the superbuild frames
it — it's "which of ~40 individual libraries get pointed at system/module-provided
copies, and which stay vendored."

**"VTK-vendored" means built with VTK, literally** — confirmed by inspecting VTK
9.5.0's actual source (the copy under
`TaccVisitBuildSystem/build/frontera/VTK-9.5.0`, unpacked there by `build_visit`).
`ThirdParty/zlib/vtkzlib/` contains real upstream zlib `.c`/`.h` source checked
directly into VTK's repo, and VTK's own `CMakeLists.txt` compiles it directly
(`add_library(zlib SHARED ...)`) — no external dependency at all in that mode. Same
pattern for every `ThirdParty/` module.

## Planned dependency strategy

**From existing TACC modules (no build needed):**
- `hdf5`, `netcdf`, `pnetcdf` — standard HPC infrastructure, already available
- MPI — site-provided (`impi`/`openmpi` depending on system), same as `pvserver`
- Python — system/module Python + numpy, for `VTK_WRAP_PYTHON`
- Qt — **once the `qt6` module exists** (see above); not started until then

**Commodity libs — candidates for system, same category as TPBS's XCB RPM extraction:**
`zlib`, `png`, `jpeg`, `tiff`, `expat`, `sqlite`, `freetype`, `lz4`, `lzma`,
`jsoncpp`, `libxml2`, `eigen`. May need the same `rpm2cpio` treatment TPBS already
does for XCB if a given system's base image lacks the `-devel` package or has too old
a version — check per-system when this gets picked up.

**Stay VTK-vendored — vis-domain-specific, no system/EPEL package will exist:**
`cgns`, `exodusII`, `ioss`, `xdmf2`, `xdmf3`, `fides`, `h5part`, `libproj`,
`libharu`, `gl2ps`, `verdict`, `vpic`, `vtkm`, `viskores`, `kissfft`, `pegtl`, `scn`,
`token`, `exprtk`, `cli11`, `diy2`, `loguru`, `mpi4py`, `nlohmannjson`, `fast_float`,
`doubleconversion`, `pugixml`, `glad`, `ogg`, `theora`.

## Build variants

Mirror TPBS's split exactly:
- **GUI variant** — `VTK_USE_X` (GLX/X11) + Qt (`GUISupport/Qt`, once available),
  interactive rendering.
- **OSMesa variant** — `VTK_OPENGL_HAS_OSMESA=ON`, headless, MPI, no Qt/GUI —
  same shape as `paraview-osmesa`.

Open question, not decided: whether a VTK-alone OSMesa build should build its own
Mesa/OSMesa or reuse one already built elsewhere (TVBS's `visit.bld --mesagl` already
builds Mesa 17.3.9) rather than building a third copy across three sibling projects.
Worth resolving before writing `setup_deps.sh`, not urgent now.

## When this gets picked back up

1. Confirm the `qt6` module exists and is loadable (`module load qt6`,
   `$TACC_QT6_DIR` or equivalent set).
2. Re-point `TaccVisitBuildSystem/frontera/visit.bld`'s `EXTERNAL_QT_DIR` at the
   module instead of TPBS's private build tree; drop the `bv_qt.sh` patches if the
   module makes them unnecessary, or confirm they're still needed.
3. Start this build system for real: `setup_deps.sh` per system (RPM extraction for
   whichever commodity libs need it), then GUI/OSMesa `.bld` scripts per system,
   following the same structural conventions as TPBS/TVBS.
