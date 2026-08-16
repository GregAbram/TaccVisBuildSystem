# Notes on Building RPMs from TaccVisitBuildSystem

No RPM spec files exist for VisIt yet. This is a checklist of what to verify before
writing one, carried over from a relocatability investigation done against
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem)'s completed
builds (see its `RPM-PACKAGING-NOTES.md`) — same methodology should apply here.

**Update (2026-07-09): point 1 below has now actually been checked**, against
Stampede3's completed `build/stampede3/install/3.5.0/linux-x86_64`. Short version:
relocatable, but hit the identical bug ParaView had — see the new section below.
Points 2–4 are still open (not re-verified as part of this pass; the Frontera
cross-repo Qt dependency in particular still needs its own check).

---

## Recommended approach: same as TPBS

Don't write a spec that rebuilds VisIt from source in `%build` (the way TPBS's
`paraview6.spec` currently does). Once `visit.bld` produces a working
`build/{system}/install/`, tar that up and write a spec that just copies it into
place — `%build` empty, `%install` extracts + drops in the modulefile. The reasoning
is the same as TPBS's: a build you've already run and trusted shouldn't be redone
inside `rpmbuild`.

## Before trusting that approach, check:

**1. Is VisIt's own install tree actually relocatable? — CHECKED (2026-07-09),
against Stampede3's build/stampede3/install/3.5.0/linux-x86_64:**

Ran a real relocation test: copied the install tree to a fresh, differently-named
path (reproducing the exact `install/bin` + `install/<version>/bin` +
`install/<version>/linux-x86_64` + `install/current` symlink layout the launcher
script expects — flattening any of that breaks `bin/visit`'s own version detection),
then exercised it with `env -i` (no modules, no `LD_LIBRARY_PATH`) plus `ldd` on
every ELF file.

**Found the identical bug ParaView had:** a handful of foundational bundled
libraries — `libvisitcommon.so`, VisIt's own bundled `libpython3.13.so.1.0`, and its
own bundled `libQt6Core.so.6` — had **no RPATH at all**. Since `DT_RUNPATH` isn't
transitive, this cascaded to 998 of 1029 ELF files once genuinely isolated from
`LD_LIBRARY_PATH`. CPack's bundling here does *not* mirror `fixup_bundle.py`'s
behavior closely enough to avoid this — same failure mode, different packaging tool.

**Fix (verified working, not yet applied anywhere — see below):** for every file with
no `$ORIGIN` entry in its RPATH, backfill one pointing at `lib/` (computed per-file
relative depth, since VisIt nests plugins several directories deep — e.g.
`plugins/databases/foo.so` needs `$ORIGIN/../../lib`), while preserving legitimate
absolute entries already present (MPI, gcc). After the fix: 0 of 1226 ELF files
broken, given only the same externally-provided dependencies ParaView/Qt6 also need
(gcc's `libssp.so.0`, MKL for numpy, the promoted Qt6 + its XCB deps, MPI) — all
expected, matching the module-composition design. Then did a full functional test
through the actual `bin/visit` launcher (not just the raw binaries): it self-located
from the new path, spawned `cli3.5.0`/`viewer3.5.0`, they connected over their
client/server socket, and `Version()` correctly returned `'3.5.0'`.

**Not yet applied to this repo — VisIt has no `prep_for_rpm.sh`.** ParaView's
`prep_for_rpm.sh`/`clean_rpaths()` (see `Paraview/RPM-PACKAGING-NOTES.md`, "Required
fixes before packaging") now does exactly this backfill and has been verified against
a real ParaView tarball. Once VisIt gets its own packaging script, port that same
`clean_rpaths()` function over — the logic isn't ParaView-specific, it just needs the
right `dir`/`lib` root passed in (VisIt's layout adds one extra nesting level per
version, so double-check the relative-depth math against VisIt's actual tree rather
than assuming ParaView's is identical).

One loose end, low priority: `libOSMesa.so.8.0.0`'s own lookup of `libglapi.so.0`
(which lives in sibling `lib/mesagl/`/`lib/osmesa/` subdirs, not `lib/` itself) isn't
covered by the `$ORIGIN`-to-`lib/` backfill — only the `osmesatest_par`/`_ser`
diagnostic binaries hit this in the bare-env test. Per VTK/NOTES.md, VTK resolves
`libOSMesa.so` via `dlopen` at runtime, not a static link, and `set.env` already adds
the right subdir to `LD_LIBRARY_PATH`, so this is very likely a non-issue in real
usage — flagged rather than treated as confirmed-broken.

**2. Frontera specifically — the cross-project Qt dependency.** `frontera/visit.bld` sets
`EXTERNAL_QT_DIR` to this repo's own `Qt6/build/frontera/qt6` (Qt 6.8.3, built by
`Qt6/frontera/qt6.bld`) and patches `bv_qt.sh` so build_visit treats that as
already-installed, rather than building VisIt's own Qt 6.4.2. (Previously pointed at a
separate external project, TPBS, outside this repo and this build account entirely —
repointed 2026-08-16, see `README.md`'s "Known Quirks" section.) For packaging
purposes this means:

- Frontera's VisIt binaries almost certainly link against Qt at that absolute
  `Qt6/build/frontera/qt6/lib` path — check with `readelf -d`
  whether that's baked in as `RUNPATH`/`RPATH` the same way ParaView's own executables
  briefly were before Qt got bundled into `paraview-install`.
- Unlike ParaView (which bundles Qt into its own install tree via `fixup_bundle`),
  there's no evidence yet that VisIt's build does the equivalent copying — if it
  doesn't, Frontera's VisIt RPM would need to either (a) also ship/copy in the
  needed Qt6 libraries at packaging time, or (b) declare a hard dependency on the
  `paraview` module/RPM being installed at that exact path first, which is a much
  more fragile thing to bake into an RPM than a same-repo build-time convenience.
- ls6/stampede3/vista don't have this problem — they build their own bundled Qt 6.4.2
  in-tree via `build_visit`, no cross-repo dependency. Worth checking whether those
  three are more straightforward to package first, and treating Frontera separately.

> **Planned change:** the intent is to supersede this entirely with a proper,
> admin-managed `qt6` TACC module — both Frontera's ParaView build and VisIt's
> `EXTERNAL_QT_DIR` would point at that module instead of at this repo's own
> `Qt6/build/frontera/qt6`. This is a real fix, not a workaround: it replaces a
> same-repo build-time dependency on one build's output tree with a versioned system
> dependency in the same category as the existing `openmpi`/`gcc` module dependencies.
> `paraview6.spec`
> already assumes this module exists (`module load qt6`), so this brings VisIt in
> line with where ParaView's own spec is already heading. One thing that does *not*
> change once this lands: ParaView's own bundling outcome. `fixup_bundle.unix.py`
> only excludes paths under `/lib`, `/usr/lib`, `/usr/local/lib` — a module install
> (typically `/opt/apps/...`) doesn't match, so Qt still gets copied into
> `paraview-install/lib` either way. Once the module exists and `frontera/visit.bld`
> is updated to use it, revisit point 2 above — it should mostly go away, though (1)
> and (3) below still need checking against whatever VisIt's own packaging step does
> with a module-provided Qt.

**3. What's genuinely bundled vs. assumed-system, once known.** Once (1) is checked,
build the same table TPBS's notes have: which `.so`'s are copied into the install
tree vs. which are assumed to come from the base OS (X11/GL stack) or a site module
(MPI, if VisIt's parallel engine links against it the same way `pvserver` does).

**4. Modulefile: same `LD_LIBRARY_PATH` caution applies.** Whatever modulefile gets
written for VisIt, don't have it `prepend_path("LD_LIBRARY_PATH", ...)` if the binaries'
own `RUNPATH` already resolves everything — same load-order fragility and cross-module
leakage risk discussed in TPBS's notes. Only add it if (2) above turns out to require
it for Frontera specifically.

---

## Once verified, the tar-based spec sketch is the same shape as TPBS's:

```
Source0: visit-install-{system}.tar.gz   # built + patchelf-cleaned if needed

%prep
%setup -q -c

%build
# nothing — already built by visit.bld

%install
mkdir -p $RPM_BUILD_ROOT/%{INSTALL_DIR}
cp -a install/* $RPM_BUILD_ROOT/%{INSTALL_DIR}/
# ... modulefile generation, TACC boilerplate as needed
```
