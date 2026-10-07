# TaccVtkBuildTree — Planning Notes

**Status: build scripts exist for all four systems (2026-07-06).** `{system}/setup_deps.sh`,
`{system}/vtk/vtk.bld` (GUI variant), and `{system}/vtk-osmesa/vtko.bld` (headless/MPI
variant) are all in place, plus a `build.sh` dispatcher, mirroring the conventions of
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) (TPBS) and
[TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem) (TVBS). Not yet actually run/tested
end-to-end on any system — see "Open items" at the bottom.

---

## 2026-09-25 redesign — ls6 first; TODO when porting to stampede3 / vista

**Decided (ls6 in progress):** one serial VTK package per system, no separate
`vtk-osmesa`. The GUI build already contains `vtkXOpenGLRenderWindow`,
`vtkEGLRenderWindow` and `vtkOSOpenGLRenderWindow` and picks one at runtime
(falls back X → EGL automatically; force OSMesa with
`VTK_DEFAULT_OPENGL_WINDOW=vtkOSOpenGLRenderWindow`) — confirmed on ls6 with the
old GUI tarball + VisIt's bundled libOSMesa. MPI dropped (parallel users →
paraview-osmesa). hdf5/netcdf/eigen switched to VTK-vendored, so the install
has no runtime module dependencies beyond the compiler and `qt6`. Installed
into **every compiler tree whose gcc backend is ≥ 13.2** (same tarball, one
RPM per tree via `build-vis-rpms.sh`), not the core tree. **Frontera is being
retired — not porting there.**

**ls6 status (2026-09-27):** VTK rebuilt with vendored hdf5/netcdf/eigen and
verified: no external libhdf5/libnetcdf references, `ldd` clean with only
gcc/13.2.0 + qt6, `import vtk` headless with no hdf5 module (no
`QT_QPA_PLATFORM` needed), vtkHDF write/read-back with `hdf5/2.0.0` loaded,
`find_package(VTK COMPONENTS GUISupportQt IOHDF)`, EGL fallback render, and
forced-OSMesa render from the staged tarball (bundled libOSMesa + private
libglapi). qt6/vtk/visit staged via `stage-rpm.sh`; next: `copyout.sh` then
`build-vis-rpms.sh {qt6,vtk,visit}` in the system RPM tree. Qt6 and VisIt
now also go into compiler trees (qt6: same list as vtk; VisIt:
`is_intel241` → `intel24/impi21`). vtk/qt6/visit specs now
`chmod -R go+rX` the payload (umask 077 made the tarballs 600/700 —
VisIt's top-level dirs were `drwx------`). **Follow-up:** ParaView's
`paraview6{,-osmesa}-tar.spec` need the same chmod; `stage.sh` (dev
pseudo-modules) still knows about vtk-osmesa and the old tree layout
(`local-modules.sh` updated 2026-09-29).

**ls6 status (2026-09-29):** RPMs built in the system tree
(`/admin/build/admin/rpms/ls6/RPMS/x86_64/`): qt6 and vtk × {gcc13_2,
intel24, intel26} + VisIt intel24/impi21 (package + modulefile each).
Checked unpacked, pre-install: payload modes 644/755, install paths and
modulefile dirs match each compiler/MPI's MODULEPATH, modulefiles valid
Lua; vtk under intel/24.1 (EGL + OSMesa render, vtkHDF round-trip,
`find_package` with icpx); VisIt GUI + parallel `engine_par` via `ibrun`
on a compute node. Don't install the older `tacc-qt6-{package,modulefile}`
(core tree) or `tacc-vtk-osmesa-*` RPMs in the same dir; remove any Aug 20
intel19 VisIt install.

- **System RPMs needed on ls6: just `xcb-util-cursor`** (EPEL 8), on the
  compute image and any login node running the Qt GUIs. It provides
  `libxcb-cursor.so.0` for Qt's X11 platform plugin (`libQt6XcbQpa`,
  `platforms/libqxcb.so`); qt6 and visit list it as `Requires:`, so their
  RPMs won't install without it. Found by `ldd`-scanning every ELF in the
  unpacked qt6/vtk/visit RPMs with none of the temporary
  `rpm-test/{lib64,deps}` copies on the path; everything else they use
  (xcb-util{,-image,-keysyms,-renderutil,-wm}, libxcb, libxkbcommon{,-x11},
  libicu 60.3-2.el8_1, dejavu-sans-fonts, fontconfig, freetype,
  libglvnd-egl/mesa-libEGL, libglvnd-glx/mesa-libGL) is already installed
  on both staff.ls6 and the compute image (compute confirmed with `rpm -q`
  on a compute node). ldd also flags VisIt's own Python modules
  (vtkmodules/visitmodule) — false positives: VisIt's launcher puts its
  own `lib/` on LD_LIBRARY_PATH at runtime.
- **Testing VisIt from an unpacked (not installed) RPM:** the shipped host
  profile (`3.5.0/.visit/hosts/host_tacc_ls6.xml`) hardcodes `directory` =
  the installed `/opt/apps/intel24/impi21/visit/3.5.0`, and every engine
  launch (serial or parallel) goes through that path — so from an unpacked
  copy the engine fails with `CouldNotConnectException` and no engine logs.
  Point that field at the unpacked tree for testing; no change needed for
  the real install.

**stampede3 status (2026-10-07):** checklist steps 1–6a done in the repo,
not yet rebuilt. vtk.bld vendors hdf5/netcdf/eigen; setup_deps.sh's
hdf5-shared symlinks and `stampede3/vtk-osmesa/` are gone. `prep_for_rpm.sh`
already pointed at VisIt's `mesagl/17.3.9/linux-x86_64_gcc-16.1` (VisIt is
intel/26.0 → gcc 16.1); that libOSMesa needs at most `GLIBCXX_3.4.29`, so the
gcc/13.2.0 libstdc++ already loaded by VTK satisfies it, and its other NEEDED
(libunwind, libtinfo, libxml2, libz) are in `/usr/lib64` on staff.stampede3
(compute node not checked yet). `VIS_TREES`/`_LM_TREES`: `is_gcc132` + `is_intel260` only. Every
stampede3 compiler has a gcc ≥ 13.2 backend, but gcc/15.1.0 and gcc/16.1.0
already put `/opt/apps/gcc13/modulefiles` on MODULEPATH, so the gcc13 RPM
covers them; intel/26.0 is the latest intel and VisIt's own. Deliberately
not covered: gcc/14.2.0 (sees only gcc14) and intel/23.1, 24.0, 25.1 (each
sees only its own tree). VisIt: `is_intel260` → `intel26/impi21`
(impi/21.18). Still to do: 6b (system RPMs, libicu Requires), rebuild vtk,
step 7.

When bringing **stampede3** and **vista** over, repeat what was done for ls6:

1. `{system}/vtk/vtk.bld`: `VTK_MODULE_USE_EXTERNAL_VTK_{hdf5,netcdf,eigen}=OFF`,
   drop `hdf5`/`netcdf`/`eigen` from `module load`, drop the
   `-L$VTK_DEPSDIR/lib64` linker flags (only there for the hdf5-shared
   symlinks — on vista double-check nothing else extracted into `VTK_DEPSDIR`
   relied on it; jpeg/lz4 are passed by full path).
2. `{system}/setup_deps.sh`: remove the `libhdf5-shared.so` symlink block.
3. `prep_for_rpm.sh`: bundle **only** `libOSMesa` + `libglapi` + the LLVM libs
   they need (never Mesa's `libGL`/`libGLU`/`libswr*` — would shadow the vendor
   libGL on GPU nodes). Needs a Mesa/LLVM build for that system — **vista is
   aarch64**.
4. `build-vis-rpms.sh` + `package.sh` + `local-modules.sh` `VIS_TREES`/
   `_LM_TREES` (used for both vtk and qt6): get that system's own `compiler-defines.inc`
   (`/admin/build/admin/rpms/<system>/SPECS/`, admin-owned) and list the
   `is_*` flag for every compiler whose gcc backend is ≥ 13.2 — check each
   Intel module with `module show intel/<v> | grep gcc` (stampede3's
   intel/26.0 is gcc 16.1, fine; ls6's intel/24.1 and 26.1 are both gcc 13.2).
5. qt6 is no longer in the core tree and has no compiler guard (2026-09-25)
   — it's built into the same trees as vtk via the list in step 4, and
   VisIt's `depends_on("qt6")` needs a qt6 in VisIt's own tree too
   (stampede3: VisIt is intel/26.0, so its intel tree must be in the list).
6. Retire `{system}/vtk-osmesa/`.
6a. VisIt's compiler flag in `build-vis-rpms.sh`/`package.sh`
   (`VISIT_COMPILER_DEFINE`): stampede3's `is_intel240` is stale (VisIt is
   intel/26.0 there). Vista passes `is_openmpi` — ls6's `mpi-defines.inc`
   has no openmpi section, so confirm vista's own copy does.
6b. System RPMs: `rpm -q xcb-util xcb-util-cursor xcb-util-image
   xcb-util-keysyms xcb-util-renderutil xcb-util-wm libxcb libxkbcommon
   libxkbcommon-x11 libicu dejavu-sans-fonts libglvnd-egl mesa-libEGL` on a
   login *and* a compute node (Rocky 9 there; ls6 only lacked
   xcb-util-cursor). VisIt's `Requires: libicu = 60.3-2.el8_1` is ls6-exact
   — fix per system.
7. Re-run the ls6 verification list (ldd clean with only vtk loaded;
   `import vtk` without hdf5 modules; `find_package(VTK)` under each tree;
   headless on a GPU-less compute node; GLX on a GPU node uses vendor libGL).

---

## Qt dependency — resolved, no longer "tabled"

This used to wait on a proper, admin-managed `qt6` TACC module (see git history for the
original reasoning) rather than depend on anyone's private Qt6 build. That's superseded:
Paraview and Visit both already point at the **promoted `Qt6/` submodule** in this same
`TaccVisBuildSystem` checkout instead of an admin module or a private per-project build
(see `Qt6/README.md`), and VTK's own `vtk.bld` (GUI variant) now does exactly the same —
`QT6DIR="$(realpath "$HERE/../../../Qt6")/build/$SYSTEM/qt6"`. No third private copy, no
more waiting on an admin module that was never guaranteed to land.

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

**Checked on all four systems (2026-07-06)** via `survey-deps.sh`, which sources each
system's `Paraview/{system}/{system}.env` first so `module avail` reflects the actual
build compiler/MPI stack, not every toolchain ever built on the machine — a bare
`module spider hdf5` on Frontera lists 9 versions, but only 5 are loadable once
gcc/13.2.0+impi/21.9.0 (the real build stack) is loaded; the rest need a different
compiler entirely. (The script also caught its own bug during testing: naive substring
greps mislabeled versions because `pnetcdf/1.13.0` contains `netcdf/1.13.0` as a literal
substring, same for `phdf5`/`hdf5` — fixed by matching the exact `name/version` field.)

**Bottom line: nothing needs a from-source build outside VTK itself.** Every gap is
covered by either a TACC module or a small `rpm2cpio` extraction (see below) — no
system needs a manually-built third-party library.

**From existing TACC modules (loadable on all four systems, though not always the same
version string — see caveat below):**
- `hdf5`/`phdf5` (serial/parallel), `netcdf`/`pnetcdf` — standard HPC infrastructure
- `eigen` — no `eigen3-devel` RPM anywhere, so always use the module
- `proj` — common version `9.3.1` works on all four
- `gdal` — **optional**, only matters if `VTK::IOGDAL` gets enabled. **Plan change from
  the original version of this doc:** `libproj`/`gdal` were previously bucketed as "stay
  vendored" below — real modules exist on all four systems, prefer them instead.
- `boost` — **optional**, only if a specific reader/filter needs it. Common version
  `1.86.0` works on all four.
- MPI — site-provided (`impi`/`openmpi` depending on system), same as `pvserver`
- Qt — **once the `qt6` module exists** (see above); not started until then

**Caveat — no single version works everywhere for `netcdf`/`pnetcdf`/`gdal`:**
`netcdf/4.9.2` is common to all four, but `pnetcdf` is 1.14.1-only on ls6 and
1.14.0-only on stampede3 — no version is loadable on all four simultaneously. `gdal`
similarly has no version in common between vista (3.11.3 only) and Frontera/stampede3
(no 3.11.3 there). Not a blocker — each system's own env/setup script just needs to pin
its own locally-available version rather than one repo-wide constant.

**Python — Frontera is a real problem, the other three are fine:**
- **ls6 / stampede3:** clean. Their own env files load `python/3.12.11`
  (numpy 2.4.1), which resolves correctly.
- **vista:** works, but isn't module-based — falls through to system `/usr/bin/python3`
  (3.9.25, numpy 1.23.5). Fine, just not module-controlled. (A `python3_mpi/3.11.8`
  module also exists if an MPI-aware Python is ever needed.)
- **Frontera:** genuinely broken. `python3` only exists as a module under `gcc/9.1.0` or
  `intel/19.x` — **never under `gcc/13.2.0`**, the toolchain this whole repo actually
  builds with. Worse, `python3` still resolves on Frontera's `PATH` under the real build
  stack — to `/opt/apps/intel19/python3/3.7.0/bin/python3`, a broken leftover
  (`error while loading shared libraries: libpython3.7m.so.1.0`). Confirmed working
  fallback: plain `/usr/bin/python3` (RHEL7 stock 3.6.8, numpy 1.12.1) runs cleanly.
  **This isn't Python-wrapping-specific either:** the ParaView superbuild's own
  `python3` project is hardcoded `MUST_USE_SYSTEM` (`superbuild/projects/python3.cmake`
  — it never vendors Python, only ever does `find_package(Python3 ... REQUIRED)`), so
  Frontera's ParaView build was exposed to this exact same broken-interpreter pickup.
  **Fixed 2026-07-06:** `Paraview/frontera/paraview/pv.bld` and
  `paraview-osmesa/pvo.bld` now both pass `-DPython3_EXECUTABLE=/usr/bin/python3`
  explicitly. VTK's own Frontera build should do the same rather than relying on
  `PATH` resolution.

**Commodity libs — system RPM `-devel` packages:**

| Package | Frontera | ls6 | stampede3 | vista |
|---|---|---|---|---|
| `zlib`/`libpng`/`libtiff`/`expat`/`sqlite`/`freetype`/`xz`/`libxml2` | ✓ | ✓ | ✓ | ✓ |
| `libjpeg-turbo` | ✓ | ✓ | ✓ | **devel missing** |
| `lz4` | ✓ | **missing entirely** | **missing entirely** | **missing entirely** |

`rpm2cpio` extraction needed:
- **`lz4`/`lz4-devel`** — ls6, stampede3, vista (all three Rocky systems lack it
  completely; Frontera's RHEL7 has it natively). Done in each system's
  `setup_deps.sh` (see below).
- **`libjpeg-turbo-devel`** — vista only (aarch64); ls6/stampede3 (also Rocky) have it
  fine, so this is vista-specific, not a Rocky-wide gap. Also done in vista's
  `setup_deps.sh`.

Repo layout differs by OS version even within "Rocky x86_64": on Rocky 8 (ls6), both
`lz4` and `lz4-devel` are in BaseOS; on Rocky 9 (stampede3, vista), `lz4` stayed in
BaseOS but `lz4-devel` moved to AppStream. Confirmed via direct mirror-listing probes,
not assumed.

**OS version discrepancy worth flagging separately:** `Paraview/README.md` and
`DEBUG-BOOTSTRAP.md` document Stampede3 as Rocky 8, and
`Paraview/stampede3/setup_deps.sh` fetches its XCB RPMs from Rocky 8 repos accordingly.
But the actual installed RPM versions this survey found on stampede3 are all `el9_*`
(e.g. `libxml2-2.9.13-14.el9_7`) — stampede3 is actually running Rocky 9 now. VTK's own
`stampede3/setup_deps.sh` (below) correctly uses Rocky 9 repos to match the real system;
Paraview's existing script was not touched — separate issue, not resolved here.

**Gap on all four — no module, no RPM anywhere:**
- `jsoncpp` — stays VTK-vendored; too small to justify `rpm2cpio` machinery for one
  library.

**Stay VTK-vendored — vis-domain-specific, no system/EPEL package will exist:**
`cgns`, `exodusII`, `ioss`, `xdmf2`, `xdmf3`, `fides`, `h5part`,
`libharu`, `gl2ps`, `verdict`, `vpic`, `vtkm`, `viskores`, `kissfft`, `pegtl`, `scn`,
`token`, `exprtk`, `cli11`, `diy2`, `loguru`, `mpi4py`, `nlohmannjson`, `fast_float`,
`doubleconversion`, `pugixml`, `glad`, `ogg`, `theora`.

## Per-system survey — done; `setup_deps.sh` exists for all four systems

`survey-deps.sh` (same directory) has now been run on all four systems; findings are
folded into the buckets above. `ls6/setup_deps.sh`, `stampede3/setup_deps.sh`, and
`vista/setup_deps.sh` extract exactly the `lz4`/`libjpeg-turbo-devel` gaps found above
(and nothing else — no XCB extraction needed here, since that's already handled by the
Qt6/Paraview projects) and clone the shared VTK source. `frontera/setup_deps.sh` needs
no RPM work at all — everything it needs is already present as a module or system RPM —
but still clones the shared VTK source the same way.

## Build variants — implemented in `{system}/vtk/vtk.bld` and `vtk-osmesa/vtko.bld`

- **GUI variant** (`vtk.bld`) — `VTK_USE_X=ON`, `VTK_GROUP_ENABLE_Qt=YES` +
  `VTK_MODULE_ENABLE_VTK_GUISupportQt=YES` against the promoted Qt6, no MPI
  (`VTK_GROUP_ENABLE_MPI=NO`, matching ParaView's own GUI-variant convention).
- **OSMesa/MPI variant** (`vtko.bld`) — `VTK_USE_X=OFF`,
  `VTK_DEFAULT_RENDER_WINDOW_HEADLESS=ON`, `VTK_GROUP_ENABLE_MPI=YES`, no Qt.

**The Mesa/OSMesa open question from the original version of this doc is resolved, and
differently than expected:** checked VTK 9.5.0's actual source
(`Rendering/OpenGL2/CMakeLists.txt`) — **`VTK_OPENGL_HAS_OSMESA` isn't a real CMake
option in this VTK version at all.** It only appears as a stale leftover flag inside
ParaView's own `pvo.bld` (via `PARAVIEW_EXTRA_CMAKE_ARGUMENTS`), which is presumably
either a no-op there too or a holdover from an older VTK/ParaView convention — not
verified, not touched. What actually happens: `vtkOSOpenGLRenderWindow` (VTK's
offscreen render window) becomes the default `vtkRenderWindow` factory override purely
from `VTK_DEFAULT_RENDER_WINDOW_HEADLESS=ON` + `VTK_USE_X=OFF`, and it resolves
`libOSMesa.so` via `vtkDynamicLoader` (`dlopen`) **at runtime**, not at compile time —
no `find_package(OSMesa)` anywhere in the CMake, no OSMesa headers/libs needed to build
VTK itself. So there's no "build our own Mesa a third time" question to resolve for the
*build* step. The only real question is what provides `libOSMesa.so` for anyone
*running* the installed OSMesa-variant binaries — `vtko.bld` currently does
`module load swr` (OpenSWR software rasterizer, confirmed present and loadable under
Frontera's actual build stack: `swr/19.0.6`, `20.0.5`, `21.2.5`) rather than depending
on TVBS's private Mesa 17.3.9 (`visit.bld --mesagl`) or vendoring a build of our own.
**Not yet confirmed whether `swr` exists on ls6/stampede3/vista** — flagged inline in
each system's `vtko.bld`. Vista in particular is aarch64 and `swr`/OpenSWR is an
x86_64 SIMD-oriented project, so it may need a different runtime OSMesa source there
(system Mesa's llvmpipe, most likely) — check `module spider swr` on vista before
relying on this.

**VTK version:** `v9.5.0`, matching what VisIt already builds successfully on these
same four systems (proven track record) rather than picking an untested newer release.

**Module version pins used in the `.bld` scripts:** `hdf5`/`phdf5` → `1.14.6` (common to
all four), `netcdf` → `4.9.2` (common to all four), `eigen` → `3.4.0` (common to all
four), `pnetcdf` → per-system (`1.14.1` on frontera/ls6/vista, `1.14.0` on stampede3 —
see the "Caveat" above; no version is common to all four). `proj`/`gdal`/`boost` are not
enabled by default (all optional — see the module-availability table above); add
`-DVTK_MODULE_USE_EXTERNAL_VTK_libproj=ON` etc. if a specific downstream need for
`VTK::IOGDAL` or Boost-dependent readers comes up later.

## Open items — not yet run/tested

**Vista is the first system with both VTK variants fully built (2026-07-07)**
— `vtk` (GUI) completed at 15:04, `vtk-osmesa` at 16:14, after working
through the JPEG (item 1), HDF5/netCDF (item 2), `lz4-libs` (item 3), and
`VTK_USE_MPI` (item 4) issues below. ls6/stampede3/frontera haven't been
re-run against these fixes yet.

1. **First real test build (stampede3, 2026-07-06) found a real gap, now fixed:**
   `VTK_MODULE_USE_EXTERNAL_VTK_lz4=ON` failed configure —
   `Could NOT find LZ4 (missing: LZ4_LIBRARY LZ4_INCLUDE_DIR)`. Root cause: VTK's
   own `CMake/FindLZ4.cmake` (and CMake's bundled `FindJPEG.cmake`) do a plain
   `find_path`/`find_library` with **no pkg-config fallback and no default search
   of a custom prefix** — so the `PKG_CONFIG_PATH`/`LD_LIBRARY_PATH` entries every
   `.bld` sets for `VTK_DEPSDIR` are invisible to them. Fixed in `ls6`/`stampede3`/
   `vista`'s `vtk.bld` and `vtk-osmesa/vtko.bld` (the only three with any
   `VTK_DEPSDIR` extraction) by adding `-DCMAKE_PREFIX_PATH="$VTK_DEPSDIR"` as a
   general safety net plus explicit `-DLZ4_LIBRARY`/`-DLZ4_INCLUDE_DIR` (all three)
   and `-DJPEG_LIBRARY`/`-DJPEG_INCLUDE_DIR` (vista only, for its extracted
   `libjpeg-turbo-devel`). **Tested end-to-end on an actual vista build
   (2026-07-07) and hit a second, different JPEG failure**: configure succeeded
   but Generate failed — `IMPORTED_LOCATION not set for imported target
   JPEG::JPEG configuration Release`. Tried two hinting variants (plain
   `-DJPEG_LIBRARY`, then config-qualified `-DJPEG_LIBRARY_RELEASE`/`_DEBUG`
   only, per `select_library_configurations()`'s documented convention) —
   **both hit the identical error, including after a fully clean rebuild**
   (ruling out stale cache). Root cause in VTK's own module wrapping vs. this
   CMake version's `FindJPEG.cmake` was never conclusively identified (no
   local access to the actual cmake 3.31.5 `FindJPEG.cmake` source to verify
   either theory against). **Resolved by giving up on external JPEG for
   vista**: `VTK_MODULE_USE_EXTERNAL_VTK_jpeg=OFF` in both `vista/vtk/vtk.bld`
   and `vista/vtk-osmesa/vtko.bld` — VTK vendors its own libjpeg there, same
   as ~25 other libraries already do (see the vendored-libs list above). LZ4
   stays external (confirmed working, never hit this issue — its Find module
   doesn't use `select_library_configurations`). If other custom-extracted
   deps hit the same "Could NOT find X" shape, try the same
   `-DX_LIBRARY=`/`-DX_INCLUDE_DIR=` hint first, but don't sink more than one
   or two attempts into it before just vendoring — not every external dep is
   worth the fight. **Correction: "LZ4 stays external (confirmed working)"
   below turned out to be wrong** — see item 3, `liblz4.so` was actually a
   dangling symlink the whole time; it just hadn't been exercised by an
   actual link step yet when that claim was written.
2. **HDF5/netCDF link failure on an actual vista build (2026-07-07), past the
   JPEG fix above:** got through Configure/Generate and well into compiling
   (`CommonCore` built fine), then failed linking the vendored `exodusII`
   module — `ld: cannot find -lhdf5_hl-shared` / `-lhdf5-shared`. The real
   HDF5 libraries were already linking fine by full absolute path right next
   to these flags (`/home1/apps/gcc14/hdf5/1.14.6/lib/libhdf5.so.310.5.1`,
   `libhdf5_hl.so.310.0.6`) — these two extra flags are redundant. Root
   cause: netCDF's own CMake package lists HDF5's un-namespaced target names
   (`hdf5-shared`/`hdf5_hl-shared` — HDF5's own CMake package's convention)
   in its `INTERFACE_LINK_LIBRARIES`, but VTK never creates a target by that
   exact name in its own build (it finds HDF5 through a different path), so
   CMake passes the name through as a literal, unresolvable `-l` flag. Fixed
   without touching VTK/netCDF CMake internals: symlinked
   `libhdf5-shared.so`/`libhdf5_hl-shared.so` onto the real files inside
   `VTK/sources/vista/deps/usr/lib64/` (done in `vista/setup_deps.sh`, so a
   fresh checkout reproduces it) and added `-L$VTK_DEPSDIR/lib64` to
   `CMAKE_EXE_LINKER_FLAGS`/`CMAKE_SHARED_LINKER_FLAGS`/
   `CMAKE_MODULE_LINKER_FLAGS` in both `vista/vtk/vtk.bld` and
   `vista/vtk-osmesa/vtko.bld` so the linker actually searches that
   directory. Pinned to hdf5/1.14.6's exact installed filenames. **Confirmed
   working** — the next vista build attempt got past this point cleanly.

   **Also hit on stampede3, confirmed via a from-scratch build attempt
   (2026-07-08):** identical failure shape, different module path
   (`/home1/apps/gcc13/hdf5/1.14.6/lib/` there vs `gcc14` on vista — same
   `hdf5/1.14.6` SONAME versions though, `libhdf5.so.310.5.1`/
   `libhdf5_hl.so.310.0.6`). Fixed the same way in
   `stampede3/setup_deps.sh`/`stampede3/vtk/vtk.bld`/
   `stampede3/vtk-osmesa/vtko.bld`. Also confirms (by getting well past
   Configure/Generate into actual compiling before hitting this) that
   stampede3 does **not** hit the JPEG CMake bug from item 1 above — makes
   sense, since stampede3 finds `libjpeg-turbo-devel` as a real system
   package via normal `find_package` resolution, never pre-seeding
   `JPEG_LIBRARY` the way vista's custom extraction needed to. Not yet
   checked whether the HDF5 fix itself is confirmed working end-to-end on
   stampede3 (found via log inspection, not yet re-run). Frontera still
   unchecked.

   **ls6 hit the identical failure on an actual build (2026-07-10)** —
   same `-lhdf5_hl-shared`/`-lhdf5-shared` shape, different module path
   again (`/scratch/tacc/apps/gcc11_2/hdf5/1.14.6/lib`, confirmed via
   `module load hdf5/1.14.6; echo $TACC_HDF5_LIB` on ls6 directly — could
   not be derived from Stampede3, since neither `/home1/apps` nor
   `/scratch/tacc/apps` are shared across TACC systems the way `/work`/
   `/work2` are, despite superficially similar path structure). Same exact
   SONAME versions as vista/stampede3 (`libhdf5.so.310.5.1`/
   `libhdf5_hl.so.310.0.6`) despite the different toolchain prefix. Fixed
   the same way in `ls6/setup_deps.sh`/`ls6/vtk/vtk.bld`/
   `ls6/vtk-osmesa/vtko.bld`. **Confirmed fixed** — ran `setup_deps.sh`
   directly from Stampede3 against the shared deps dir and verified the
   symlink resolves; ls6's own rebuild past this point pending.

   **Frontera hit it too (2026-07-11)**, and had no `deps/` dir at all
   before this (its `setup_deps.sh` previously only cloned VTK source —
   "every ThirdParty candidate is module- or system-provided" was true for
   everything except this). Module path yet again different
   (`/home1/apps/intel19/hdf5/1.14.6/lib`, confirmed via the same `module
   load hdf5/1.14.6; echo $TACC_HDF5_LIB` check run on Frontera directly),
   same SONAME versions as everywhere else. Fixed in `frontera/setup_deps.sh`
   (now creates its own `deps/usr/lib64/` just for these two symlinks) and
   `frontera/vtk/vtk.bld`/`frontera/vtk-osmesa/vtko.bld`. **Not yet
   re-verified end-to-end** — fix applied, Frontera's rebuild pending.
3. **`liblz4.so` was a dangling symlink on both vista and stampede3 (Rocky 9),
   discovered on a vista build past the HDF5 fix above (2026-07-07):**
   `make: *** No rule to make target '.../liblz4.so', needed by
   libvtkIOCore-9.5.so'`. Root cause, confirmed directly against the actual
   Rocky 9 BaseOS repo listing (not guessed): Rocky 9 splits `lz4` into
   **three** packages — `lz4` (CLI tools), `lz4-devel` (headers + the
   `liblz4.so → liblz4.so.1` dev symlink), and a separate `lz4-libs`
   (the actual `liblz4.so.1` payload) — `lz4-libs` was never fetched, so the
   symlink pointed nowhere on both Rocky 9 systems. Fixed by adding
   `fetch_pkg "$BASEOS" l lz4-libs` to both `vista/setup_deps.sh` and
   `stampede3/setup_deps.sh`. Couldn't extract it directly from this session
   to verify immediately — frontera's own `rpm2cpio`/`cpio` can't unpack
   these Rocky 9 zstd-payload RPMs at all (confirmed: even the
   already-known-good `lz4-devel` RPM fails the same way from here), so
   fetching/extracting has to happen on the actual target system via
   `setup_deps.sh`. **Confirmed fixed** on vista — a subsequent build
   completed the GUI variant successfully.

   **Correction (2026-07-11): ls6 hits this too, despite being Rocky 8** —
   originally assumed not affected ("lz4 doesn't split this way" there),
   but a real ls6 build hit the identical failure. Root cause: this specific
   Rocky 8 point release (`el8_10`) splits `lz4` the same three-way as
   Rocky 9 — confirmed directly against the real Rocky 8 BaseOS repo
   listing, `lz4-libs-1.8.3-5.el8_10.x86_64.rpm` exists there, same version
   as the `lz4`/`lz4-devel` already being fetched. The original "not
   affected" note was based on the repo-existence check done 2026-07-06;
   either that check missed `lz4-libs` specifically or the Rocky 8 repos
   changed since. Fixed the same way in `ls6/setup_deps.sh`, and the guard
   condition changed from checking the symlink (`liblz4.so`, which reports
   as existing even when dangling under some check patterns) to checking
   the real payload file (`liblz4.so.1.8.3`) directly. **Confirmed fixed**
   — ran `setup_deps.sh` directly (from Stampede3, against the shared
   `/work2` deps dir — this script only needs internet access, not
   ls6-specific execution) and verified the symlink resolves.
4. **`vtk-osmesa` fails Configure on all four systems (template-wide gap, not
   vista-specific) — confirmed via an actual vista build (2026-07-07) once it
   got past the GUI variant's own issues:** `VTK_GROUP_ENABLE_MPI=YES`
   enables `VTK::ParallelMPI4Py`, which itself requires `VTK::mpi` — but that
   module is gated on `VTK_USE_MPI`, which defaults off and was never set.
   CMake Error: "The VTK::ParallelMPI4Py module ... requires the disabled
   module VTK::mpi (disabled via VTK_USE_MPI)." Fixed by adding
   `-DVTK_USE_MPI=ON` next to `-DVTK_GROUP_ENABLE_MPI=YES` in all four
   systems' `vtk-osmesa/vtko.bld`. **Confirmed fixed** — vista's
   `vtk-osmesa` build completed successfully (2026-07-07 16:14). Not yet
   re-verified on ls6/stampede3/frontera.
5. **`swr` (OpenSWR) module dropped entirely — standardized all four systems on
   VisIt's own private Mesa build instead (2026-07-08).** History: `swr` was
   only ever actually confirmed working on Frontera (swr/19.0.6, 20.0.5,
   21.2.5). NOTES.md previously claimed it was "confirmed working" on
   stampede3 too (2026-07-06, based on partial evidence from a test build
   that got partway through before hitting an unrelated LZ4 error) — **did
   not reproduce on an actual full rerun (2026-07-08)**: `module load swr`
   hard-failed with "module(s) are unknown: 'swr'" under `set -euo pipefail`,
   the same failure mode already confirmed on vista (aarch64 — swr/OpenSWR
   is x86_64-only there, so that part of the story was expected). ls6 was
   fixed pre-emptively on the same pattern before actually testing it there —
   two-for-two on the same module missing on every non-Frontera system
   actually tested is a pattern, not a coincidence.

   Since VTK just `dlopen`s `libOSMesa.so` at runtime and doesn't care which
   implementation provides it (no `VTK_OPENGL_HAS_OSMESA` option exists in
   VTK 9.5.0 at all — checked the actual source), there's no real reason for
   Frontera to be the odd one out just because its `swr` happens to work.
   **Removed `module load swr` from all four systems'
   `vtk-osmesa/vtko.bld`**, Frontera included, standardizing on one
   mechanism: `set.env` now unconditionally points every system at its own
   copy of VisIt's private Mesa 17.3.9 llvmpipe build for `libOSMesa.so`
   (plus its LLVM 6.0.1 sibling dir, which llvmpipe links against) —
   `Visit/build/$SYSTEM/third_party/{mesagl,llvm}/17.3.9|6.0.1/<arch>/`,
   arch being `linux-aarch64_gcc-13.2` on vista and `linux-x86_64_gcc-13.2`
   elsewhere. This is a runtime-only concern (doesn't affect whether
   `vtk-osmesa` *builds*), and depends on VisIt having actually been built on
   that system already — `set.env`'s `_set_env_add` just warns rather than
   erroring if the path isn't there yet, e.g. on ls6/Frontera where VisIt
   hadn't been built as of this writing (the top-level `build.sh` runs Visit
   before VTK, so an overnight `-c` restart of everything should produce it
   in time). If Frontera's `swr` turns out meaningfully faster than llvmpipe
   in practice, this can be revisited — correctness-wise both are equivalent.
6. **Frontera's promoted Qt6 build status should be re-checked** — as of the
   2026-07-06 pass, Qt6 shows built and ready (`Qt6Config.cmake` present) on all
   four systems, including Frontera, which earlier only had `qt6-build/` (in
   progress). If `vtk.bld`'s GUI variant still hits "promoted Qt6 not found" there,
   build it first via `cd Qt6 && bash build.sh`.
7. Frontera's Python pin (`-DPython3_EXECUTABLE=/usr/bin/python3`) is applied in both
   `vtk.bld` and `vtko.bld` there, matching the fix already applied to
   `Paraview/frontera/{paraview,paraview-osmesa}/*.bld`. Not yet exercised by an
   actual Frontera VTK build (all testing so far has been on stampede3).
8. **Frontera-only: ancient system `sqlite3` breaks VTK's vendored libproj
   database generation (real build failure, 2026-07-11).** Past the HDF5 fix
   (item 2) and the JPEG/lz4/hdf5 items above, an actual Frontera VTK build
   hit `CMake Error at generate_proj_db.cmake:22 (message): SQLite3 failed`,
   with hundreds of `Error: near line N: no such table: ...` lines cascading
   from a single root cause visible much earlier in the log: `Error: near
   line 18: near "WITHOUT": syntax error`. `WITHOUT ROWID` is valid SQLite
   syntax since 3.8.2 (2014); `sqlite3 --version` on Frontera reports
   `3.7.17` (2013) — old enough that the very first `CREATE TABLE` statement
   in libproj's bundled schema silently fails, and everything downstream
   that references those never-created tables cascades into "no such
   table". Root cause traced to `ThirdParty/sqlite/CMakeLists.txt:25`'s
   `find_program(VTK_SQLITE_EXECUTABLE NAMES sqlite3 ...)` — it succeeds
   (finds `/usr/bin/sqlite3`), so VTK's `VTK::sqlitebin` imported target
   (used to generate `proj.db` at build time; the resulting `.db` is read
   via the sqlite C library at runtime, never via this CLI again) points at
   the ancient binary. Note: `ThirdParty/libproj/vtklibproj/CMakeLists.txt`
   also contains a `find_program(EXE_SQLITE3 sqlite3)` call, but it's
   dead code, wrapped in `if (FALSE) # XXX(kitware): VTK handles sqlite
   dependencies` — easy to mistake for the live path since it's the more
   obviously sqlite3-flavored name, but CMake never executes it. No newer
   `sqlite3` available as a TACC module on Frontera to point at instead
   (checked via `module avail sqlite`).

   **First two fix attempts were wrong, confirmed against real rebuilds
   (2026-07-11).** Attempt 1: `-DEXE_SQLITE3=EXE_SQLITE3-NOTFOUND`, on the
   theory that CMake's own `-D<VAR>=<VAR>-NOTFOUND` convention ("already
   searched, not found") would make `find_program` skip its search and fall
   through to a vendored-sqlite3 fallback. Doesn't work that way:
   `find_program` only skips its search when the cache already holds a
   *genuinely-found* path — a `-NOTFOUND` placeholder doesn't count, so it
   just searched again and silently overwrote it with `/usr/bin/sqlite3`
   regardless. Attempt 2: `-DEXE_SQLITE3="$VTK_DEPSDIR/bin/sqlite3"` (a real
   path this time) — still wrong, because `EXE_SQLITE3` isn't the variable
   VTK actually reads (see root cause above); it just sits in the cache as
   an inert `UNINITIALIZED`-typed entry (confirmed via `CMakeCache.txt`)
   while `find_program(VTK_SQLITE_EXECUTABLE ...)` runs its own unaffected
   search and finds `/usr/bin/sqlite3` regardless. Same failure recurred on
   both rebuilds, unchanged.

   **Real fix:** pass the *correctly-named* variable,
   `-DVTK_SQLITE_EXECUTABLE=<path>`, so `find_program` actually has a
   genuinely valid path to skip searching for. A precompiled newer
   `sqlite3` binary was tried first and rejected — sqlite.org's current
   releases need `GLIBC_2.38` (far too new for Frontera), and older
   releases only ever shipped 32-bit Linux binaries (compatibility with
   Frontera's 32-bit compat libs unverified, not worth the risk). Settled
   on compiling a fresh `sqlite3` CLI from the official amalgamation source
   (`sqlite-amalgamation-3500100.zip` — a single self-contained
   `sqlite3.c`, no dependencies beyond libpthread/libdl/libm) directly in
   `frontera/setup_deps.sh`, into `$VTK_DEPSDIR/bin/sqlite3`, then pointed
   `-DVTK_SQLITE_EXECUTABLE` at that real path in both `.bld` files.

   **Important:** this compile step is genuinely system-specific —
   verified the hard way: an initial attempt ran `setup_deps.sh` from
   Stampede3 (glibc 2.34) to populate the shared deps dir quickly, exactly
   like the HDF5 symlinks above, but a *compiled* binary isn't a passive
   reference to an existing file the way a symlink is — it's tied to
   whatever glibc built it. Frontera is much older (RHEL7-era, ~glibc
   2.17), so that binary would almost certainly have hit the identical
   `GLIBC_X.XX not found` problem the precompiled download did. Deleted it
   immediately (`setup_deps.sh`'s own `[[ ! -x "$SQLITE_BIN" ]]` guard
   would otherwise have silently skipped rebuilding it once run for real on
   Frontera). Unlike the HDF5/lz4-libs fixes, **this specific step must
   actually run on Frontera itself** for `setup_deps.sh` to produce a
   working binary. **Not yet re-verified end-to-end** — fix applied,
   Frontera rebuild (from Frontera, not elsewhere) still pending.

9. **Regular (GLX) `vtk` module on a Frontera node with no real GPU: `swr`
   still useful, unlike the `vtk-osmesa` case in item 5.** Ran the
   `test/vtk/code/cone.cxx` smoke test (built against the regular
   `vtk` module, not `vtk-osmesa`) on a Frontera login/compute node —
   `vtkShaderProgram` failed with `GLSL 1.50 is not supported. Supported
   versions are: 1.10, 1.20, 1.00 ES, and 3.00 ES`. Root cause: the node's
   only VGA device is a Matrox G200eW3 (server BMC/remote-management video,
   2D console only, confirmed via `lspci` — not a 3D-capable GPU), so GLX
   falls back to the base OS's ancient software Mesa, capped well below the
   OpenGL 3.2 core / GLSL 150 context VTK's OpenGL2 backend needs.

   This is a different code path from item 5 above (which is specifically
   about what provides `libOSMesa.so` for `vtk-osmesa`'s `dlopen`) — this is
   the regular interactive/GLX `vtk` module, which links `libGL.so.1` by
   SONAME. `module load swr` (confirmed present: `swr/19.0.6`, `20.0.5`,
   `21.2.5`) provides a real `libGL.so.1.5.0` built against OpenSWR;
   prepending its lib dir (`$TACC_SWR_LIB`) to `LD_LIBRARY_PATH` before
   running the *already-built* `cone` binary (no rebuild needed) fixed it —
   confirmed working 2026-08-11 on a real Frontera node with a live X
   `DISPLAY`.

   Not wired into any packaged modulefile — this project's answer to "no
   GPU" is the `vtk-osmesa`/`paraview-osmesa` variants (no `DISPLAY`
   dependency at all), and item 5 already documents why `swr` was dropped
   as a *build-time* dependency there (missing on ls6/stampede3/vista).
   This is purely a manual, Frontera-only workaround for testing the
   regular GLX-linked `vtk`/`paraview`/`visit` modules interactively on a
   node without a real GPU — worth remembering next time this exact GLSL
   error shows up rather than re-deriving it from scratch.
