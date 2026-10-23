# Notes on Building RPMs from TaccParaviewBuildSystem

Working notes from a relocatability investigation of the completed Frontera/Stampede3
build trees, done to figure out what an RPM/Lmod-module packaging of ParaView actually
needs to do. Findings below are empirical (`readelf -d`, cross-referencing against
`fixup_bundle.unix.py`), verified against **Stampede3's completed build** (Frontera's
own `paraview-install`/`paraview-osmesa-install` weren't finished at the time of this
writing — re-run the checks below against Frontera's own artifacts once they exist,
since its toolchain differences could in principle change the outcome).

---

## Legacy spec files — none of them start from a pre-built tarball

> **Removed 2026-09-29:** the four specs below were deleted from the repo
> (superseded by `paraview6-tar.spec` / `paraview6-osmesa-tar.spec`); this
> section is kept for history. Recover them from git history if needed.

Two generations existed, and **both rebuild from source inside `%build`**:

- **`paraview.spec` / `paraview-osmesa.spec`** (ParaView 5.13.3, Qt5). Leaner: they lean
  on TACC's existing system modules (`USE_SYSTEM_qt5=ON`, `USE_SYSTEM_boost=ON`,
  `USE_SYSTEM_mpi=ON`, `USE_SYSTEM_python3=ON`, etc.) instead of vendoring Qt/deps
  themselves, so there's a lot less machinery to unwind. Still a full
  `git clone` + `cmake` + `make` on every RPM build, though — not a repackage.
- **`paraview6.spec` / `paraview6-osmesa.spec`** (ParaView 6.1, Qt6). These duplicate
  this repo's own `pv.bld`/`pvo.bld` logic wholesale inside the spec (module loads,
  nproc limiter, SameFileError shim, OSPRay patch, the full cmake invocation) and
  additionally assume a `qt6` module exists to load, rather than building Qt itself.

**Recommendation:** neither pair is the right starting point to extend. Write a third,
tar-based spec (sketch below) rather than trying to make either existing pair simpler —
the whole point of the investigation below is that a full in-RPM rebuild is unnecessary
once you have a build you trust from this repo's own `qt6.bld`/`pv.bld`/`pvo.bld`.

---

## What's actually relocatable in a completed build

Checked via `readelf -d` against every binary/lib in
`build/stampede3/{paraview-install,paraview-osmesa-install}`:

| Layer | Status | Evidence |
|---|---|---|
| Core VTK/ParaView libs | **Relocatable** | `RUNPATH` is `$ORIGIN`/`$ORIGIN/../lib` throughout |
| Compiler runtime (`libstdc++.so.6`, `libgcc_s.so.1`) | **Bundled** | present as real files in `paraview-install/lib` |
| Qt6 (all `libQt6*.so.6` actually `NEEDED` by `paraview`/`libpq*`/`libvtkGUISupportQt`) | **Bundled** | cross-checked every `NEEDED` Qt entry against real files in `paraview-install/lib` — all present. Plus `bin/qt.conf` (`Prefix = ..`) and `bin/paraview.conf` use Qt's own relative-prefix mechanism for plugin/resource lookup. |
| 7 XCB/xkbcommon libs (`libxkbcommon(.so.0\|-x11.so.0)`, `libxcb-cursor.so.0`, `libxcb-icccm.so.4`, `libxcb-image.so.0`, `libxcb-keysyms.so.1`, `libxcb-render-util.so.0`) | **Bundled** | same reason as Qt — these are exactly the ones `setup_deps.sh` had to `rpm2cpio` because they're missing from the base OS |
| ~20 other X11/GL libs (`libxcb.so.1`, `libX11*`, `libGLX.so.0`, `libOpenGL.so.0`, `libSM.so.6`, `libICE.so.6`, several `libxcb-*`) | **Not bundled — assumed present** | not copied in; relies on the target's normal desktop X11/GL stack |
| MPI (`paraview-osmesa-install/bin/{pvserver,pvdataserver,pvpython}` only) | **Not bundled — intentional** | `RUNPATH` has a literal absolute entry, e.g. `/opt/apps/gcc13/openmpi/5.0.8/lib` — correct HPC practice (MPI must match the site's fabric), but ties the artifact to that exact MPI version |

**Why the bundled/assumed split lands where it does:** `fixup_bundle.unix.py` (in
`sources/paraview-superbuild/superbuild/cmake/scripts/`) decides purely by path prefix:

```python
if path.startswith('/lib'):      return True   # excluded — treated as "system", not bundled
if path.startswith('/usr/lib'):  return True
if path.startswith('/usr/local/lib'): return True
```

Anything resolved from outside those three prefixes gets copied into the install tree.
This is why Qt and the 7 XCB libs are bundled (they were linked from
`sources/{system}/deps/usr/lib64`, a private extraction dir) while the base X11/GL
stack isn't (it's already in `/usr/lib64`). **It's a mechanical rule, not a judgment
about which libraries matter** — if a sysadmin ever installs those same 7 packages
into the real `/usr/lib64` and the tree gets rebuilt, `fixup_bundle` would stop
bundling them and the artifact would become dependent on that install existing on
every target machine. Don't chase that "simplification" for anything meant to ship as
a portable module — see the tradeoff discussion in conversation; the private
`rpm2cpio` extraction this repo already does is the right call for portability, even
though it's more local machinery to maintain.

---

## Provenance: what's actually built here vs. bundled from elsewhere

Checked which bundled `.so` files correspond to a real `superbuild_add_project(...)`
definition (compiled from source by this build) versus ones that only got swept into
the tarball by `fixup_bundle`'s mechanical "not resolved from `/usr/lib`" rule.
Verified against Stampede3's completed `paraview-install` by cross-referencing every
non-symlink `.so` in `lib/` against
`sources/paraview-superbuild/superbuild/projects/*.cmake` project definitions and the
actual completed build directories under `paraview-build/superbuild/<name>/`.

**Genuinely built here** (real `ExternalProject_Add` compile, confirmed via completed
build/install directories): all `libvtk*`/`libpq*` (ParaView/VTK proper), plus `hdf5`,
`szip`, `bzip2`, `curl`, `png`, `zlib`, `xz`, `zstd`, `sqlite`, `ffi`, `utillinux`
(provides `libuuid`), and the explicitly-enabled extras (`adios2`, `catalyst`,
`ospray`/`openvkl`/`embree`/`ispc`/`rkcommon`/`OpenImageDenoise`, `tbb`).

**Correction:** an earlier pass of this doc claimed `sqlite`/`ffi`/`libuuid` had no
`superbuild_add_project` and were picked up transitively from the toolchain/module
environment — that was wrong, caused by a `find -maxdepth 1` that missed
`superbuild/projects/apple-unix/{sqlite,ffi}.cmake` and
`superbuild/projects/unix/utillinux.cmake`. All three are genuinely compiled from
source here (confirmed via completed build directories under
`paraview-build/superbuild/{sqlite,ffi,utillinux}/`). None of them are things
ParaView itself asked for, though — `sqlite`'s own comment says it's needed for
"external Qt builds" and GDAL, `utillinux`'s says "we only need libuuid for
fontconfig", and `ffi` is CPython's standard `_ctypes` build dependency. They're
transitive needs of Qt/fontconfig/Python, not ParaView.

**Python is built here too.** `libpython3.12.so.1.0`, the stdlib under
`lib/python3.12/` and `pvpython`'s interpreter are CPython 3.12.7 compiled from source
by the superbuild. No `pv.bld`/`pvo.bld` sets `USE_SYSTEM_python3`, so it's OFF, and on
Linux the superbuild uses `superbuild/projects/apple-unix/python3.cmake`, a real source
build. Optional Python packages (numpy, scipy, ... -- `ENABLE_<name>`) are built against
it and bundled into `lib/python3.12/site-packages` the same way.

**Correction (2026-10-06):** this doc used to list `libpython3.12.so.1.0` below as a
direct copy of the TACC `python/3.12.11` module's library, citing `python3.cmake`'s
`MUST_USE_SYSTEM`. That was wrong, the same way as the sqlite/ffi/libuuid claim above:
the generic `superbuild/projects/python3.cmake` is `MUST_USE_SYSTEM`, but on Linux the
`apple-unix/` override replaces it. Confirmed on vista: the superbuild's `python3/src`
holds Python 3.12.7, the build log shows `Performing download step ... for 'python3'`,
`vista.env` loads no Python module at all, and `pvpython` reports
`3.12.7 ... [GCC 13.2.0]`, not 3.12.11. The stampede3/ls6 `.env`s do load
`python/3.12.11`, but their `.bld`s don't set `USE_SYSTEM_python3` either, so they
should bundle the superbuild's own 3.12.7 as well. **Confirmed on stampede3
(2026-10-23):** the install ships its own `libpython3.12.so.1.0`, and `pvpython`
reports 3.12.7 -- but only with `LD_LIBRARY_PATH` cleared. With the `python/3.12.11`
module loaded it reported 3.12.11, because that module's `LD_LIBRARY_PATH` beat the
binaries' RUNPATH. See "Bundled python3 and RPATH" below. ls6 is still unchecked.

There is no decision on record for building Python rather than using the TACC module
(the 5.13.3 specs used `USE_SYSTEM_python3=ON`); it's the superbuild's Linux default.
Keeping it avoids tying the RPMs to one python module.

**Not built here — bundled copies of externally-provided libraries:**

| Library | Origin |
|---|---|
| `libQt6*.so.6` (11 files) | Built by this repo's separate **Qt6** sub-build (`Qt6/build.sh`), not by paraview-superbuild itself — a different build pipeline with its own update cadence. |
| 7 XCB/xkbcommon libs | Deliberately `rpm2cpio`-extracted by `setup_deps.sh` — already covered above, intentional. |

**Why this matters for packaging:** these aren't reproducible from this repo's own build
machinery — they're frozen snapshots of whatever toolchain version happened to be
active on the build box at build time (`gcc/13.2.0`'s bundled libs). Fine for the
portability goal (that's the point of bundling), but two follow-ups worth doing before
shipping:

1. Record which module versions these came from somewhere in the RPM spec/changelog,
   since rebuilding against a different `gcc` module would silently change
   what's bundled without any corresponding version bump in this repo's own history.
2. These won't get upstream security patches the way a real module dependency would —
   worth a line in the module's help text or packaging notes, same spirit as the XCB
   caveat above.

---

## Required fixes before packaging: two RPATH problems, both handled by `prep_for_rpm.sh`

**1. Vestigial absolute RPATH.** 9 files — `paraview-install/bin/paraview` plus 8
Qt-consuming libs (`libpqApplicationComponents`, `libpqComponents`, `libpqCore`,
`libpqPython`, `libpqWidgets`, `libvtkGUISupportQt`,
`libvtkPVIncubatorCAVEInteractionStyles`, `libvtkqttesting`) — carry a **leftover
absolute RUNPATH/RPATH entry** pointing at the original build tree's `qt6/lib` (e.g.
`/work2/.../build/stampede3/qt6/lib`), left over from linking against Qt before it got
bundled. Harmless as long as (2) below is also fixed (the bundled copies in
`$ORIGIN`/`$ORIGIN/../lib` resolve first), but it's dead weight that silently ties the
tarball to that Lustre path still existing.

**2. Missing RPATH entirely, on a handful of foundational bundled libraries.**
Confirmed via an actual relocation test (copy `paraview-install` to a fresh path, run
with `env -i` — no modules, no `LD_LIBRARY_PATH` — and `ldd` every file): `libnetcdf`,
`libbz2`, `libszip`, `liblzma`, and the compiler-runtime/XCB libs
(`libstdc++`/`libgcc_s`/`libssp`, the 7 XCB/xkbcommon libs) had **no RPATH at all**.
Since `DT_RUNPATH` isn't transitive, this doesn't just break those libraries — it
breaks *everything downstream of them*, including `paraview`/`pvpython`/`pvbatch`/
`pvserver`/`pvdataserver`/`pvrenderserver` themselves, the moment `LD_LIBRARY_PATH`
isn't set. It only worked in the dev workflow because `set.env` happens to set
`LD_LIBRARY_PATH`. Same bug, same fix, confirmed independently on VisIt's install
(`libvisitcommon`/bundled-Python/bundled-Qt6Core) — VisIt has no packaging script yet
to carry the fix; see `Visit/RPM-PACKAGING-NOTES.md`.

Both are fixed by `clean_rpaths()` in `prep_for_rpm.sh` — strips any `/work`-containing
entry, then backfills a correctly-depth-computed `$ORIGIN`-relative path to `lib/` on
any file left with no `$ORIGIN` entry (preserving other legitimate absolute entries,
e.g. site MPI, untouched):

```bash
find "$RPM_BUILD_ROOT/%{INSTALL_DIR}" -type f \( -perm -u+x -o -name '*.so*' \) | while read -r f; do
    rp=$(patchelf --print-rpath "$f" 2>/dev/null) || continue
    if [[ "$rp" == *"/work"* ]]; then
        rp=$(echo "$rp" | tr ':' '\n' | grep -v '^/work' | paste -sd: -)
        patchelf --set-rpath "$rp" "$f"
    fi
    if [[ "$rp" != *'$ORIGIN'* ]]; then
        reldir="${f#$RPM_BUILD_ROOT/%{INSTALL_DIR}/}"; reldir="${reldir%/*}"
        depth=$(echo "$reldir" | awk -F/ '{print NF}')
        up=""; for ((i = 0; i < depth; i++)); do up="../$up"; done
        newrp="\$ORIGIN:\$ORIGIN/${up}lib"
        [[ -n "$rp" ]] && newrp="$newrp:$rp"
        patchelf --set-rpath "$newrp" "$f"
    fi
done
```

Re-verified end-to-end after the fix: extracted the resulting tarball to a fresh path
and re-ran the same `env -i` + `ldd` test — 0 of 682 ELF files broken, with *no*
environment setup needed at all (everything actually required is genuinely bundled).
Needs `patchelf` on the RPM-build box — either the system's, or the one built by
`../tools/setup_deps.sh` (promoted out of this directory 2026-08-04 — see below).

**Gotcha (hit 2026-08-04, then re-architected the same day): `patchelf` isn't
Paraview-specific.** All four projects' `prep_for_rpm.sh` (`Paraview`, `VTK`,
`Visit`, `Qt6`) share the same `clean_rpaths()` step and the same
`command -v patchelf` check, and originally all pointed at a copy built under
`Paraview/sources/{system}/tools/` — a cross-project dependency living inside
one specific project's own source tree. Promoted to a top-level `tools/`
project instead (same move Qt6 got earlier), so it's not Paraview's to own:

- `bash tools/setup_deps.sh` (once per system that needs it — currently ls6
  and vista; Frontera/Stampede3 both have a working system `patchelf`, so it
  no-ops there) builds `tools/build/$SYSTEM/bin/patchelf`.
- Every project's `prep_for_rpm.sh` auto-prepends `../tools/build/$SYSTEM/bin`
  to `PATH` if it exists — no manual `export PATH=...` needed anymore.
- ls6's `pv.bld` does the same before running the superbuild (see below for
  why ls6 needs this at *build* time, not just packaging time).

ls6 has no usable system `patchelf` (0.12 segfaults on large ELFs), so
`tools/setup_deps.sh` builds 0.18.0 from source there and wraps it with a
chrpath fallback (see `tools/README.md`). Vista has no system `patchelf` at
all; 0.18.0 builds from source there unwrapped (aarch64, plain autotools, no
segfault observed yet).

---

## Bundled python3 and RPATH (2026-10-23)

`prep_for_rpm.sh` does two more things to the ParaView installs (not Qt6):

**1. Ships a `python3`.** The superbuild compiles CPython 3.12.7 and builds numpy,
scipy, etc. with it, but its bundling copies only `pvpython` & co plus `libpython` and
the stdlib. The interpreter stays in the superbuild's staging prefix
(`build/$SYSTEM/<variant>/paraview-build/install/bin/python3.12`).
`add_bundled_python()` copies it to `bin/python3.12` with a `python3` symlink.
`clean_rpaths()` turns its absolute staging RPATH into `$ORIGIN/../lib`. Loading the
paraview module therefore puts a `python3` on `PATH` that matches `pvpython` exactly:
`python3 -c "from paraview import simple"` works, and
`python3 -m venv --system-site-packages DIR` gives a venv for `pvpython --venv DIR`
(trame; see `TRAME.md`) that sees the bundled numpy/scipy.

It also copies back top-level stdlib entries the bundling's hardcoded module list
omits. This is the same list that dropped vista's aarch64 `_sysconfigdata`
(`patch-sysconfigdata-aarch64.sh`). On stampede3 that was `tomllib`, `graphlib`,
`zipimport`, `_pydatetime`, `_pylong`, `_aix_support` and `config-3.12-x86_64-linux-gnu`.
`pvpython` never needed them, but pip imports `tomllib`, so `python3 -m venv` died in
`ensurepip`. There are still no `include/python3.12` headers, so pip can install
wheels but not compile C extensions.

**2. Converts every `DT_RUNPATH` to `DT_RPATH`** (`runpath_to_rpath()`, same value).
`ld.so` searches `LD_LIBRARY_PATH` *before* RUNPATH but *after* RPATH. With RUNPATH,
the `python/3.12.11` module (`prepend_path("LD_LIBRARY_PATH", .../python/3.12.11/lib)`)
replaced the bundled `libpython3.12` *and* `libtbb`/`libtbbmalloc`. The Intel
compiler modules can do the same with `libtbb`. Every ELF has to be converted: an
object with RUNPATH makes the loader ignore the executable's RPATH for that object's
own dependencies. The string is unchanged, so there's no file growth.

What still comes from `LD_LIBRARY_PATH`: anything not in `lib/` -- un-bundled Qt6, the
compiler runtime, and vista's MPI. RPATH just doesn't find them and the loader moves
on. Absolute MPI entries (`/opt/intel/oneapi/mpi/2021.11/lib` on stampede3 since the
2026-10-23 move to intel/24.0 + impi/21.11; was `.../intel23.1/mpi/2021.9.0/lib`) now win over `LD_LIBRARY_PATH` too, which pins the MPI build ParaView
was linked against. That's the MPI the modulefile already `depends_on` (`MPI_MODULE`
in `paraview6-osmesa-tar.spec`), so there's no change in practice.

With both in place, the `python` module can stay loaded alongside paraview. That
matters on stampede3, where the default `TACC` module `try_load`s `python`, so a
`conflict("python")` would break `module load paraview` for everyone. The python
module's `PYTHONPATH` entry is just its install prefix, with no packages in it.

**Which `python3` while paraview is loaded:** always ParaView's. Both specs'
modulefiles use `prepend_path{"PATH", pathJoin(pkg_dir, "bin"), priority=100}`, and an
Lmod priority entry stays ahead of normal `prepend_path` entries whatever the load
order. Checked with Lmod 9.4.5 on stampede3, using the rendered GUI modulefile plus
`python/3.12.11` loaded in both orders: ParaView's `bin` came first both times.

**Adding Python packages** (also in both modulefiles' help text):
`python3 -m venv --system-site-packages ~/pvenv`, `~/pvenv/bin/pip install ...`, then
`pvpython --venv ~/pvenv` or `pvbatch --venv ~/pvenv`. Both were checked on stampede3:
they print "ParaView is using venv" and import from it. The GUI's `--venv` is the same
upstream option but is untested here. `PV_VENV` alone is only read by
`paraview.apps.trame`, not by plain pvpython. The bundled python3 has no pip of its
own; a venv gets one from `ensurepip`. `pip install --user` is discouraged:
`~/.local/lib/python3.12/site-packages` is shared with every Python 3.12 (including
the TACC module), and when it exists Python puts it *ahead of* ParaView's bundled
`site-packages`, so a user-installed numpy 2.x would shadow the numpy 1.26 that the
bundled scipy was built against.

Verified on stampede3 2026-10-23, against a hand-made copy of the osmesa install with
the python module's `LD_LIBRARY_PATH` set:
- `ldd` resolved `libpython`/`libtbb` from the bundle.
- `pvpython` and `python3` both reported 3.12.7 and imported numpy/scipy/matplotlib/pandas.
- `python3` ran `paraview.simple` with a numpy calculator and an OSMesa screenshot.
- A `--system-site-packages` venv took `pip install trame trame-vtk trame-vuetify`,
  and the trame app served from both the venv's `python` and `pvpython --venv`.

Then re-checked on the tree `prep_for_rpm.sh paraview-osmesa` itself staged on
stampede3 (725 files converted, 0 RUNPATH left): same `ldd`, version, import,
calculator and venv results, with libmpi still from Intel MPI 2021.9.

Not yet checked: the GUI install, a real RPM build (`check-rpaths` treats RPATH like
RUNPATH, so no change expected), and ls6. ls6's patchelf wrapper falls back to
`chrpath -r`, which keeps RUNPATH; `runpath_to_rpath()` reports any files left with
RUNPATH.

---

## Modulefile: don't set `LD_LIBRARY_PATH`

**This is only safe because of the RPATH backfill fix above.** Before that fix,
`libnetcdf`/`libbz2`/etc. had no RPATH at all and relied entirely on
`LD_LIBRARY_PATH` — dropping it from the modulefile would have broken ParaView
outright. With the backfill in place, every bundled library resolves its own
dependencies via `$ORIGIN` regardless of `LD_LIBRARY_PATH`, so the advice below holds.

All the current spec files' modulefile templates do:

```lua
prepend_path( "LD_LIBRARY_PATH", pathJoin(pkg_dir, "lib"))
```

**Drop this line.** The binaries' own `RUNPATH` already resolves everything they need
internally (that's the whole point of the bundling above) — `LD_LIBRARY_PATH` isn't
required for `paraview`/`pvserver`/etc. to find their own libraries. Keeping it costs
you on two fronts:

- **Search-order fragility.** For `DT_RUNPATH`-tagged binaries (confirmed via
  `readelf -d` — these use the modern tag, not legacy `DT_RPATH`), glibc's `ld.so`
  checks `LD_LIBRARY_PATH` *before* `RUNPATH`. TACC compiler/Qt/MPI modules routinely
  set `LD_LIBRARY_PATH` themselves. If a user loads one of those alongside/after
  `paraview`, its libs can shadow the bundled ones — and since `prepend_path` puts the
  most-recently-loaded module's path first, the outcome depends on **module load
  order**, which is exactly the kind of "works for me, not for you" bug this setup
  invites. (It did happen anyway, without the paraview module setting
  `LD_LIBRARY_PATH`: the python module's libpython/libtbb shadowed the bundled ones.
  Fixed by converting RUNPATH to RPATH -- see "Bundled python3 and RPATH" above.)
- **Leakage the other direction.** If the module *does* set `LD_LIBRARY_PATH`, loading
  `paraview` can also shadow *other, unrelated* programs' library resolution in the
  same shell session with ParaView's bundled `libstdc++`/`libQt6*`/etc. Leaving
  `LD_LIBRARY_PATH` alone means loading this module has zero effect on anything else
  running in that session — isolation goes both ways.

The one case this doesn't cover: a user building their **own ParaView plugin** against
this install won't automatically inherit `RUNPATH` (it's per-binary, not transitive to
separately-linked code). CMake's `find_package(ParaView)` normally sets a correct RPATH
on such plugins automatically, so this is self-solving for anyone building properly
against the installed CMake config — worth a line in module help text, not a reason to
reintroduce `LD_LIBRARY_PATH` as a default.

---

## Sketch of a tar-based spec

```
Source0: paraview-install-frontera.tar.gz   # built + patchelf-cleaned, see above

%prep
%setup -q -c

%build
# nothing — already built by pv.bld

%install
mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -a paraview-install/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/
# ... existing TACC boilerplate: canary file, tmpfs mount pattern,
#     pv-parallel-startup, default_servers.pvsc, modulefile generation
#     (drop the LD_LIBRARY_PATH prepend_path line — see above)
```

Keep all the non-build TACC boilerplate from the current specs (canary file, tmpfs
mount dance, `pv-parallel-startup` wrapper, `default_servers.pvsc`, modulefile
generation) — none of that is related to the build-vs-copy question, it's needed
either way.

For `paraview-osmesa`, the same applies, plus: since the MPI dependency is baked into
the binaries' own `RUNPATH` as an absolute path already (not `LD_LIBRARY_PATH`), the
module doesn't strictly need to set anything for library resolution — but users still
want `module load openmpi/5.0.8` (or whatever matches) loaded for `ibrun`/Slurm PMI
integration, which is a separate concern from library loading.
