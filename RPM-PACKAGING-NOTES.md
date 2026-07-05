# Notes on Building RPMs from TaccVisitBuildSystem

No RPM spec files exist for VisIt yet. This is a checklist of what to verify before
writing one, carried over from a relocatability investigation done against
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem)'s completed
builds (see its `RPM-PACKAGING-NOTES.md`) — same methodology should apply here, but
**none of it has actually been checked against a completed VisIt install tree yet.**
Do that before assuming any of this holds.

---

## Recommended approach: same as TPBS

Don't write a spec that rebuilds VisIt from source in `%build` (the way TPBS's
`paraview6.spec` currently does). Once `visit.bld` produces a working
`build/{system}/install/`, tar that up and write a spec that just copies it into
place — `%build` empty, `%install` extracts + drops in the modulefile. The reasoning
is the same as TPBS's: a build you've already run and trusted shouldn't be redone
inside `rpmbuild`.

## Before trusting that approach, check:

**1. Is VisIt's own install tree actually relocatable?** Run the same check TPBS got:
`readelf -d` on `build/{system}/install/bin/visit` and a sample of
`build/{system}/install/lib/*.so*` — look for `RUNPATH`/`RPATH` and whether it's
`$ORIGIN`-relative or has absolute build-tree paths baked in. VisIt uses CPack for
packaging (see the `xcbglintegrations` stub workaround in `visit.bld`, which exists
specifically because CPack's install step is picky about that directory existing) —
whether CPack's own bundling logic mirrors ParaView superbuild's `fixup_bundle.py`
path-prefix rule, or behaves differently, hasn't been checked. Don't assume it's the
same; verify.

**2. Frontera specifically — the cross-repo Qt dependency.** `frontera/visit.bld` sets
`EXTERNAL_QT_DIR` to **TPBS's** `build/frontera/qt6` (Qt 6.8.3) and patches `bv_qt.sh`
so build_visit treats that as already-installed, rather than building VisIt's own
Qt 6.4.2. This is documented in `README.md`'s "Known Quirks" section. For packaging
purposes this means:

- Frontera's VisIt binaries almost certainly link against Qt at that absolute
  `TaccParaviewBuildSystem/build/frontera/qt6/lib` path — check with `readelf -d`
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
> `EXTERNAL_QT_DIR` would point at that module instead of at TPBS's private build
> tree. This is a real fix, not a workaround: it replaces a dependency on one user's
> build output under `/work/01249/gda/...` with a versioned system dependency in the
> same category as the existing `openmpi`/`gcc` module dependencies. `paraview6.spec`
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
