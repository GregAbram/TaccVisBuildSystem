# Session Handoff — TACC Visualization Software Builds

Written as a checkpoint in case this session needs to restart. Covers what
exists, what was decided, and exactly what's in progress right now.

**READ THIS FIRST — most recent work (2026-08-04):** see "RPM packaging
round" immediately below for the current state and an exact punch list for
tomorrow. Everything after that section is older context, preserved as-is.

## RPM packaging round (2026-08-04) — two real corruption bugs found and fixed, rebuild in progress

Started from: Vista's VTK GUI build had been crashing in CMake's
`FindPython3` (`list GET given empty list` in `_python_get_version`) despite
`Python3_EXECUTABLE`/`Python3_INCLUDE_DIR` already pinned. Turned into a full
pass through git convergence, RPM packaging tooling, and two genuine,
previously-unknown bugs in `clean_rpaths()` and VisIt's bundled LLVM — both
now fixed and pushed, one rebuild (Vista/VisIt) still in flight as this
session ends.

**Git state — all four clones converged.** Frontera/LS6/Stampede3/Vista had
drifted apart (different HEADs, Vista had an unpushed commit). Rebased/pulled
everyone onto a single line; all four are now at `83034f1`, in order:
`8ad4cde` (Vista VTK Python3_LIBRARY fix) → `cda2080` → `eae1095` → `0105a5b`
(patchelf/chrpath promoted to top-level `tools/`) → `f2ff325` (Release number
now overridable) → `36c57e8` (Vista LLVM target fix) → `83034f1`
(`clean_rpaths()` fix). Stray `build-*.err/.out` Slurm logs and Vista's `tt/`
scratch dir were deliberately left alone in all four working trees.

**Vista's VTK GUI**: fixed and rebuilt clean. The crash needed a third CMake
hint (`-DPython3_LIBRARY=...`, alongside the existing `EXECUTABLE`/
`INCLUDE_DIR` pins) to complete what the commit calls CMake's "Artifacts
Specification" triad — with all three present, `FindPython3` trusts them
directly instead of re-running its own auto-detection, which is what was
crashing. Root trigger was never pinned down (isolated repros never
reproduced it), but the workaround eliminates the code path entirely.
Confirmed via `CMakeCache.txt` (`Python3_LIBRARY` actually set) and a
populated `vtk-install/lib64/python3.9/site-packages/vtkmodules`.
`vtk-osmesa` was untouched — it never had this hint gap and its build log
shows no crash signature.

**`patchelf`/`chrpath` promoted to a top-level `tools/` project**
(`0105a5b`). Previously lived under `Paraview/sources/{system}/tools/` even
though all four projects' `prep_for_rpm.sh` depend on it and ls6's `pv.bld`
needs it at build time too (paraview-superbuild's own `fixup_bundle.unix.py`
calls it directly) — same situation Qt6 was promoted out of `Paraview/` for
earlier. `tools/setup_deps.sh` builds `patchelf` 0.18.0 (+ a chrpath
fallback wrapper on ls6, where any patchelf version segfaults on large
ELFs) into `tools/build/$SYSTEM/bin/`; no-ops on Frontera/Stampede3, which
have a working system `patchelf`. Every `prep_for_rpm.sh` now auto-prepends
that path to `PATH` if present — no more manual `export PATH=...`. LS6's
already-built binaries were relocated (no rebuild needed); Vista's were
built fresh by running `tools/setup_deps.sh` there.

**`Release:` is now overridable** (`f2ff325`). The five active tar-based
specs (`vtk-tar.spec`, `vtk-osmesa-tar.spec`, `paraview6-tar.spec`,
`paraview6-osmesa-tar.spec`, `visit-tar.spec`) had `Release: 1%{?dist}` — a
hardcoded literal, nothing for `rpmbuild --define` to hook into. Now:
`%{!?release_num: %define release_num 0}` / `Release: %{release_num}%{?dist}`,
so `rpmbuild --define 'release_num N' ...` works, defaulting to `0`. The
four legacy/superseded specs (`paraview.spec`, `paraview-osmesa.spec`,
`paraview6.spec`, `paraview6-osmesa.spec` — `RPM-PACKAGING-NOTES.md`
explicitly flags these as not the ones to extend) were deliberately left
alone.

**A `build-rpms.sh` script exists for driving real `rpmbuild` on each
system's actual RPM SPECS/SOURCES tree** — delivered directly to the user as
a file, **not committed into this repo** (it's meant to run on the real
site build area, which may not have this repo checked out at all). Expects
the standard `_topdir/{SPECS,SOURCES}` split (drop it in `SPECS/`, tarballs
go in sibling `SOURCES/`), passes the `is_gcc132`/MPI `--define` flags
`package.sh` already established per system, checks for `checkModuleSyntax`
up front, and works around the bash-4.2 "empty array + `set -u`" bug
(Frontera's RHEL7 ships bash 4.2). If this is needed again and lost, it'll
need to be reconstructed from this description or asked for again — flag
this if it comes up.

**Real RPMs got built and tested** (via `stage-rpm.sh` → `build-rpms.sh` →
copy back → `rpm2cpio`/`cpio` into a local test tree) for VTK, VTK-osmesa,
ParaView, ParaView-osmesa, and VisIt on **Frontera, LS6, and Vista**. Qt6
was never staged or RPM-built on any of those three — the only Qt6 tarball
anywhere is Stampede3's, from **2026-07-22** (a prior session), and it
predates *both* today's fixes. Stampede3's VTK/ParaView/VisIt tarballs are
from **2026-07-28** (also a prior session) — nothing on Stampede3 was
touched today, and it's unverified whether Stampede3's real RPM build area
was ever exercised at all.

**Bug #1 — Vista/VisIt: LLVM built with no AArch64 target at all.** Testing
surfaced `Unable to find target for this triple (no targets are
registered)` running VisIt on Vista. Root cause, confirmed directly against
a real build's `llvm-6.0.1.src-build/CMakeCache.txt`
(`LLVM_TARGETS_TO_BUILD:STRING=X86`) and `llvm-config.h`
(`LLVM_NATIVE_TARGET` etc. all `#undef` despite
`LLVM_DEFAULT_TARGET_TRIPLE` being `aarch64-unknown-linux-gnu`): VisIt's own
vendored `bv_llvm.sh` (`sources/visit/src/tools/dev/scripts/bv_support/
bv_llvm.sh`) only branches on `ppc64`/`ppc64le` vs. "everything else" (→
`X86`) — written before `aarch64` existed as a real option. `llvmpipe`
(Mesa's software rasterizer, which VisIt's bundled OSMesa uses, and which
VTK-osmesa/ParaView-osmesa on Vista also depend on at runtime via `dlopen` —
see `vtko.bld`'s own comment about reusing VisIt's Mesa build rather than
vendoring a fourth copy) then has no backend to JIT-compile for the CPU it's
actually running on. **Fixed** (`36c57e8`): `Visit/vista/visit.bld` now
patches `bv_llvm.sh` (same idiom as its existing `bv_cmake.sh` patch) to add
an `aarch64` → `AArch64` branch, before `build_visit` runs. **Needs a full
rebuild to take effect** — the already-built LLVM's `CMakeCache.txt` is
already baked with the wrong target list. **`bash build.sh visit -c` on
Vista was kicked off at the end of this session — check on it first thing.**

**Bug #2 — LS6: `clean_rpaths()` corrupting bundled libs it never needed to
touch.** Running VisIt on LS6 (after `rpm2cpio`/`cpio`-installing the built
RPM) failed with `error while loading shared libraries: libxkbcommon.so:
ELF load command address/offset not properly aligned`. Diffed the failing
file's `readelf -l` output against the pristine pre-patch copy in
`Visit/sources/ls6/deps/usr/lib64/`: a *new* third `LOAD` segment had been
added at file offset `0x41000` / vaddr `0x400000` — not congruent mod the
segment's own 2MB alignment, which is exactly what glibc's dynamic linker
means by that error. Root cause: `prep_for_rpm.sh`'s `clean_rpaths()`
unconditionally backfills a `$ORIGIN` RPATH entry into *every* bundled ELF
lacking one — including passthrough system-extracted deps that never needed
it at all (`libxkbcommon.so`'s only `NEEDED` entry is `libc.so.6` — nothing
in the bundle). Growing the file to fit the new RPATH string apparently
miscomputes the new segment's placement on files using this large segment
alignment — a known limitation class in `patchelf`/`chrpath`. **Scanned the
whole bundle**: 12 files corrupted this way (all XCB/xkb libs +
`libicudata`/`libicui18n`/`libicuuc`), not just the one that surfaced as a
runtime failure. **Fixed** (`83034f1`): `clean_rpaths()` (independently
duplicated in all four projects' `prep_for_rpm.sh` — `Paraview`, `VTK`,
`Visit`, `Qt6`) now checks each file's own `NEEDED` entries against the set
of sonames actually present in the bundle before backfilling, and skips
files with no real same-bundle dependency. Validated against real data
before shipping (`libxkbcommon.so` → skip, `libxkbcommon-x11.so` → still
backfilled correctly, since it genuinely needs `libxkbcommon.so.0`).

### Exact state as of end of session — punch list for tomorrow

**Every currently staged tarball, on all four systems, predates the
`clean_rpaths()` fix** (`83034f1`, landed 16:35 today). All are candidates
for the same corruption; only LS6's VisIt bundle has actually been scanned
and confirmed (12 files). Nothing on Frontera/Stampede3/Vista has been
checked yet — recommend scanning those the same way (compare `readelf -lW`
LOAD segment offset/vaddr congruency mod alignment) before deciding what to
re-stage, rather than assuming.

| System | VTK/ParaView build | VisIt build | Staged tarballs | Needs |
|---|---|---|---|---|
| Frontera | current | current | staged 11:43–11:58 today, **pre-fix** | re-`stage-rpm.sh` + re-`build-rpms.sh` for vtk/paraview/visit |
| LS6 | current | current | staged 11:46–12:00 today, **pre-fix**, **confirmed corrupted** | same, plus discard the already-`rpm2cpio`'d test tree at `opt/apps/intel19/visit/3.5.0/...` once a fresh RPM exists — don't patch it piecemeal |
| Stampede3 | current (untouched today) | current (untouched today) | Jul 28 (vtk/paraview/visit), Jul 22 (qt6) — all older than everything above | re-stage if/when you want Stampede3 current; unverified whether its real RPM area has ever been exercised |
| Vista | current | **rebuild in progress** (`build.sh visit -c`, picking up the LLVM fix) | staged 12:14–12:28 today, **pre-both-fixes** | wait for the VisIt rebuild to finish, then re-`stage-rpm.sh` vtk/paraview/visit (vtk/paraview builds themselves don't need `-c`, only their staging is stale) |

Qt6 itself was never staged/RPM-built anywhere except Stampede3's stale
Jul-22 copy — out of scope unless explicitly wanted.

**New task added 2026-08-04 (end of session): build real Qt6 RPMs for all
four platforms.** Currently: Frontera/LS6/Vista have never had a Qt6 RPM at
all; Stampede3's only copy is the stale 2026-07-22 tarball.

That Stampede3 copy also has the `tmpmod`/`tmprpm` weirdness — `rpm2cpio`
installs it under `tmpmod`/`tmprpm` instead of `/opt/apps` like `vtk`/
`paraview`/`visit` do. Root cause (reasoned through, not yet directly
confirmed): `qt6-tar.spec`'s own macro ordering is structurally identical to
the other specs (`pkg_base_name`/`MODULE_VAR`/`pkg_version`/`tacc_system`
all defined before `%include name-defines-noreloc.inc`, same as `vtk-tar.spec`
etc.) — so this isn't a spec bug. Far more likely: that Jul-22 build went
through **this repo's own `package.sh`**, which resolves `_topdir` via a
private, per-developer `incs/` copy (gitignored, "not this repo's to own,"
per `RPM-PACKAGING-NOTES.md`) — deliberately a *relocated test* path, as
opposed to the real site's own `rpm-dir.inc`/`name-defines-noreloc.inc`
(under the real `/admin/build/admin/rpms/$SYSTEM/SPECS/`) that `vtk`/
`paraview`/`visit` were built through today via `build-rpms.sh`, which
correctly resolved to `/opt/apps`. **So "fixing" it is really: rebuild Qt6
through the same real-site path as everything else, not a code change.**

To do this: `bash stage-rpm.sh qt6` on each of the four systems (Qt6's own
build is already done everywhere, confirmed since before this session — see
git log, nothing to rebuild), then extend `build-rpms.sh` with a `qt6`
target (it currently only has `vtk`/`paraview`/`visit` — this was a
deliberate scope cut when it was written, not an oversight, but needs
closing now). Qt6's compiler define is the same uniform `is_gcc132 1` used
for `vtk`/`paraview` (see `package.sh`'s own `COMPILER_DEFINE`), no MPI
define needed (Qt6 has no MPI-linked variant). Also: `Qt6/qt6-tar.spec`
never got the `release_num` macro treatment (`f2ff325` only touched the
five specs already staged at the time — `qt6-tar.spec` still has the
hardcoded `Release: 1%{?dist}`) — worth doing while touching this.

**Also still open, not addressed this session:** Frontera's VisIt has a
cross-repo Qt6 dependency (`EXTERNAL_QT_DIR` pointing at a **stale,
pre-consolidation absolute path**,
`/work2/01249/gda/PV-superbuild/TaccParaviewBuildSystem/build/frontera/qt6`
— still exists on disk so not currently broken, but outside the current
`TVBS.f1` checkout and never updated). `RPM-PACKAGING-NOTES.md` "point 2"
also flags — still unverified — whether Frontera's VisIt actually bundles
Qt6's `.so` files into its own tarball the way ParaView does, or whether it
has a lingering absolute `RUNPATH` into that build tree; worth a `readelf
-d` check on Frontera's `libvisitcommon.so`/`bin/visit` before trusting that
RPM.

**READ THIS FIRST — structural change (2026-07-07):** `TaccVisBuildSystem`
is no longer a submodule superproject. Everything below describing
Paraview/Qt6/VTK/Visit as *submodules*, TPBS/TVBS/TaccQt6BuildSystem/
TaccVtkBuildSystem as *live upstreams*, and the pull-only sync workflow
describes the **old** architecture — kept below for historical context, but
none of it is current practice anymore. See "Submodules severed" below for
what actually changed and why. If you're picking this up fresh, skip to
that section and to "VTK build system — working end-to-end on vista" before
reading the older material.

## Key locations (current)

- **`TaccVisBuildSystem`**: `/work/01249/gda/TaccVisBuildSystem` — the live,
  current repo. Plain git repo, no submodules. `Paraview/`, `Qt6/`, `VTK/`,
  `Visit/` are ordinary tracked directories now (each still has its own
  preserved commit history, reachable via `git log <fold-commit>^2 -- <path>`
  — see "Submodules severed" for why plain `git log <path>` won't surface it
  automatically).
- **`TaccVisBuildSystem.old`**: `/work/01249/gda/TaccVisBuildSystem.old` —
  the pre-severing repo (still has submodules), preserved as-is including its
  `build/`/`sources/` state (vista's original working builds, before the
  from-scratch retest) and old untracked cruft. Not touched going forward;
  keep for reference/recovery only.
- **TPBS/TVBS/`TaccQt6BuildSystem`/`TaccVtkBuildSystem`** (the old external
  "upstream" repos — `/work/01249/gda/PV-superbuild/TaccParaviewBuildSystem`,
  `/work/01249/gda/VISIT/TaccVisitBuildSystem`,
  `/work/01249/gda/TaccQt6BuildSystem`, `/work/01249/gda/TaccVtkBuildSystem`
  respectively): **no longer referenced by `TaccVisBuildSystem` at all.**
  Still physically present on disk, untouched — not verified whether
  anything *else* depends on them existing independently.
- **mpi-diag/**: `/work/01249/gda/PV-superbuild/TaccParaviewBuildSystem/mpi-diag/`
  — minimal MPI test programs (`ping_ring.c`, `collectives_test.c`) written to
  reproduce the PSM2 MPI bug independent of ParaView. Still lives under TPBS;
  unaffected by the severing.

## Submodules severed (2026-07-07)

VTK's build system went from a placeholder to fully working end-to-end on
vista this session (see next section) — which was the condition the old
"branch vs. sever" decision (below, in the pre-severing material) was
waiting on. Decided to sever: submodules kept breaking fresh clones because
the project's own "pull-only, never push upstream" policy meant most local
commits (everything except Qt6, which was the one project actually kept in
sync with its upstream) only ever existed in `TaccVisBuildSystem`'s own
submodule checkouts — never reachable from TPBS/`TaccVtkBuildSystem`/TVBS.
A fresh `git clone --recurse-submodules` would fail with "Server does not
allow request for unadvertised object" for any submodule ahead of its
origin.

**What was done:** removed all four submodules (`git submodule deinit` +
`git rm`) and re-added each as a plain directory via the manual
subtree-merge technique (`git merge -s ours --no-commit
--allow-unrelated-histories` + `git read-tree --prefix=X/ -u` — `git
subtree` itself isn't installed here), preserving full history as a second
parent on each fold-in commit. Verified twice: once in a disposable test
clone (`NBS`) to prove the mechanics before touching anything real, then
applied to a second fresh clone (which became the real thing — see below).
`build/`/`sources/` (gitignored, physically inside each project directory)
survive fine since a *plain* directory doesn't get wiped the way
`git rm`/`deinit` wipes a submodule.

**Known limitation of this technique** (vs. the `git subtree` tool, which
isn't available): plain `git log -- VTK/some_file` won't automatically walk
into pre-fold commits, because the path was unprefixed (`some_file`) in the
original history. Nothing is lost — `git log <fold-commit>^2 -- some_file`
(or `git show <sha>`) reaches it fine — but casual `git log`/`git blame`
on files inside `Paraview/`/`Qt6/`/`VTK/`/`Visit/` only shows history from
each project's fold-in commit forward unless you know to look one parent
deeper.

**Rename:** the old submodule-based repo was renamed
`TaccVisBuildSystem` → `TaccVisBuildSystem.old` (kept as-is, including its
`build/`/`sources/` state); a fresh, severed clone (built and verified in a
scratch location named `NBS`) was renamed to take over the
`TaccVisBuildSystem` name. `/work` and `/work2` are confirmed the same
underlying filesystem (same device+inode), so paths under either prefix are
interchangeable.

**Not yet done:** decide whether TPBS/TVBS/`TaccQt6BuildSystem`/
`TaccVtkBuildSystem` should be archived/removed, or left alone indefinitely
(open question: does anything outside this project depend on them
independently?).

## VTK build system — working end-to-end on vista (2026-07-07)

Full history and per-fix reasoning is in `VTK/NOTES.md` — this is just the
summary. VTK went from "not implemented, tabled" to fully working (both
`vtk` GUI and `vtk-osmesa` variants) on vista, the first system to complete
both. Chain of fixes, in the order they were actually hit:

1. **Promoted Qt6** for the GUI variant, matching Paraview's own pattern
   (`QT6DIR` pointing at `Qt6/build/$SYSTEM/qt6`).
2. **JPEG**: `VTK_MODULE_USE_EXTERNAL_VTK_jpeg=ON` hit an unresolved CMake
   Generate-time error ("IMPORTED_LOCATION not set for imported target
   JPEG::JPEG configuration Release") on vista specifically, surviving two
   different hinting attempts including after a fully clean rebuild. Gave up
   forcing it external there — vendored instead
   (`VTK_MODULE_USE_EXTERNAL_VTK_jpeg=OFF`), same as ~25 other libraries VTK
   already vendors.
3. **HDF5/netCDF**: a real link failure — `ld: cannot find -lhdf5_hl-shared`
   /`-lhdf5-shared` — caused by netCDF's CMake package listing HDF5's
   un-namespaced target names, which VTK's own build never actually creates.
   Fixed with compatibility symlinks (`vista/setup_deps.sh`) plus an explicit
   `-L` search path (`vtk.bld`/`vtko.bld`), no CMake-internals surgery
   needed.
4. **`lz4-libs`**: Rocky 9 splits `lz4` into three packages
   (`lz4`/`lz4-libs`/`lz4-devel`) — the missing `lz4-libs` left `liblz4.so`
   a dangling symlink on both vista and stampede3 (confirmed directly
   against the actual Rocky 9 repo listing, not guessed). Fixed in both
   systems' `setup_deps.sh`.
5. **`VTK_USE_MPI`**: `vtk-osmesa`'s `VTK_GROUP_ENABLE_MPI=YES` needs
   `VTK_USE_MPI=ON` too (`VTK::ParallelMPI4Py` depends on `VTK::mpi`) — a
   template-wide gap, fixed in all four systems' `vtko.bld`.
6. **`swr` module** doesn't exist on vista (aarch64 — it's x86_64-only);
   substituted VisIt's own private Mesa 17.3.9 build's `libOSMesa.so` at
   runtime instead (wired into `set.env`, not the build itself, since it's
   only needed by whoever runs the finished binaries).

`VTK/test_sphere.py` — a minimal vtkpython smoke test (render a sphere, save
a PNG, forces off-screen rendering so it works with either variant) — is
committed for verifying any future build actually works end-to-end.

**In progress right now:** a from-scratch build (`bash build.sh 2>&1 | tee
tvbs.out`, i.e. qt6 → paraview → visit → vtk in order, each running its own
`setup_deps.sh` first) was kicked off on stampede3 from the new,
severed `TaccVisBuildSystem`, to validate the whole repo builds cleanly with
nothing pre-populated. Check `tvbs.out` for how that went — `build.sh all`
doesn't stop on a per-app failure, it just marks that app failed (`RC=1`)
and continues to the next, so a finished run isn't automatically a
successful one.

---

## Pre-severing material (historical — describes the old submodule architecture)

## Big picture decisions made this session

1. **Consolidated repo.** `TaccVisBuildSystem` exists so Qt6, ParaView, VisIt,
   and (eventually) VTK can be worked on as one unit, with a top-level
   `build.sh [qt6|paraview|visit|vtk|all]` and `status.sh` dispatching to each
   submodule's own scripts.
2. **Sync workflow (one-directional, pull-only, no pushes ever done):**
   commit inside a submodule (or its upstream), `git pull <upstream-path>
   master` from inside the submodule, then `git add <submodule> && git commit`
   at the `TaccVisBuildSystem` root to bump the pointer. TPBS/TVBS have never
   been modified by anything happening inside the submodule clones — only by
   explicit commits the user made directly in them.
3. **Qt6 "promotion."** Rather than have ParaView (and eventually VisIt)
   each privately vendor their own Qt6 build, Qt6 is being made a standalone,
   shared project (`Qt6/`) that gets built once, with the long-term goal of
   packaging it as a real Lmod module. `Paraview/{system}/paraview/pv.bld` and
   `paraview-osmesa/pvo.bld` (all 4 systems) now point `QT6DIR` at
   `../../../Qt6/build/$SYSTEM/qt6` instead of building privately, with a
   clear error if it's not built yet. **This change lives only in the
   `Paraview` submodule** — deliberately diverged from standalone TPBS, which
   still needs its own private Qt6 since it hasn't been promoted there (and
   is still live, actively-building infrastructure).
4. **Clean-architecture decision (most recent, in progress).** User decided:
   for now, make the `Paraview` submodule copy fully clean — zero trace of
   Qt6-building machinery left inside it at all (not even dormant/unused
   code), beyond the reference to the promoted install tree. Long-term
   question of whether to branch TPBS/TVBS or fully sever ties (re-init git,
   drop the "upstream" relationship) is **explicitly deferred** until the
   promotion is proven working end-to-end — no pushes to any upstream happen
   until that's decided. Since submodules are independent clones and sync has
   been pull-only, nothing done in `TaccVisBuildSystem` can affect TPBS/TVBS
   regardless of how this cleanup proceeds.

## Major debugging saga (resolved)

Stampede3's `paraview-osmesa` (MPI-enabled) crashed on multi-rank
`MPI_Gatherv` — a PSM2 (`libpsm2`'s `ptl_am` intra-node transport) assertion
failure, triggered once CMA gets disabled (kernel `ptrace_scope`
restriction). Reproduced independent of ParaView via `mpi-diag/`. **Fix:**
switch Stampede3's `paraview-osmesa` from `openmpi/5.0.8` to `impi/21.9`
(works directly under plain `gcc/13.2.0`, no `intel/24.0` needed — that
module was tried but causes a separate `-lssp` linker problem by disrupting
`LIBRARY_PATH`). Edited directly in TPBS's `stampede3/stampede3.env`
(committed there by the user), confirmed working end to end after also
fixing a stale-`CMakeCache.txt`/stale-install-dir contamination issue from
switching MPI implementations mid-stream.

Also fixed along the way: `status.sh` (both TPBS's and the new `Qt6/status.sh`)
now flags `REBUILDING?` instead of a stale `DONE` when a build log is
meaningfully newer (>1h) than the install sentinel.

**Separate bug, also fixed:** Stampede3's promoted `Qt6` build silently
produced no `libqxcb.so` because a stale, corrupted `xkbcommon-x11.pc` (blank
`Version:` field) survived from an earlier failed `setup_deps.sh` attempt
(caused by a `curl`/`git` "Protocol https disabled" error — traced to
session/environment pollution from earlier MPI module-loading experiments,
not a real system problem; a fresh shell had normal `curl`). Fixed by
deleting `Qt6/sources/stampede3/deps/` to force clean re-extraction —
**user still needs to rerun `bash build.sh qt6` on Stampede3** to pick this up.

## RPM packaging investigation (earlier, mostly done)

Did relocatability analysis of ParaView's built install trees (`readelf`,
`fixup_bundle.unix.py`'s path-prefix bundling logic). Findings written up in
`RPM-PACKAGING-NOTES.md` in both TPBS and TVBS. `prep_for_rpm.sh` in TPBS
tars up completed install trees for RPM `SOURCES/`, with a patchelf-based
RPATH cleanup for a vestigial absolute path left over from before Qt was
bundled. Also did a doc-completeness pass on TPBS/TVBS's README.md/
DEBUG-BOOTSTRAP.md (found and fixed: the universal `-lssp -no-pie
-fno-stack-protector` GCC-hardening workaround wasn't documented anywhere;
VisIt's Frontera `EXTERNAL_QT_DIR` cross-repo dependency wasn't documented).

## Clean-architecture cleanup — DONE

Goal was: remove ALL Qt6-building machinery from `Paraview/` (the submodule
copy only), so Qt6 exists solely in `Qt6/` and `Paraview` only references
its install tree. This is complete as of commit `4574b0f` at the
`TaccVisBuildSystem` root (`Paraview` submodule at `fd6a897`, `Qt6` at
`f92362d`).

**What was done:**
- Deleted `Paraview/{frontera,ls6,stampede3,vista}/qt6.bld` entirely.
- Stripped the Qt-fetch logic out of all four `Paraview/{system}/setup_deps.sh`:
  removed the `SKIP_QT` variable, the `--skip-qt` flag, and the "Downloading
  Qt 6.8.3 source" block. Kept `--skip-pvsrc` and the `paraview-superbuild`
  clone (unrelated to Qt6, still needed).
- `Paraview/build.sh`: removed the `qt6` case and its call from `all)`;
  usage string is now `[paraview|paraview-osmesa|all]`.
- `Paraview/status.sh`: removed `qt6`'s `check_build`/`check_qxcb` calls, the
  per-system `QT_BUILD` case, the now-dead `check_qxcb` function, the stale
  `qtsrc` entry in `check_sources`, and adjusted target counts from 3 to 2
  per system.
- Top-level `build.sh`'s `build_paraview()`: simplified back to delegating
  straight to `Paraview/build.sh all` (the bypass-with-`--skip-qt` workaround
  is no longer needed now that `Paraview/build.sh` itself has no qt6 step).
- Found and fixed a related oversight: `Qt6/` never had a `.gitignore`, so
  its `build/`/`sources/` (now populated by the user's actual Stampede3
  build) were making the submodule look "dirty" at the parent level. Added
  one matching TPBS/TVBS's convention.
- Also committed `TaccVisBuildSystem/README.md`, which had been sitting
  untracked since the repo was first created.
- All changes syntax-checked (`bash -n`) and functionally verified via
  `status.sh` before committing. Everything above lives only in the
  `Paraview`/`Qt6` submodules and the `TaccVisBuildSystem` root — nothing
  was pushed anywhere, and TPBS/TVBS are untouched, per the deferred
  branch-vs-sever decision above.

**Still open / not done:**
- User still needs to rerun `bash build.sh qt6` on Stampede3 (the
  `libqxcb.so` fix from earlier — deleted stale deps, hasn't been rebuilt
  since).
- Optional, lower priority: a documentation pass on `Paraview/README.md`/
  `DEBUG-BOOTSTRAP.md`, which still describe the old private-Qt6-building
  behavior in prose (not functionally wrong, just stale wording).
- The actual branch-vs-sever decision for TPBS/TVBS, deferred until the
  promotion is proven working end-to-end (see "Big picture decisions" above).

If resuming in a new session: this specific task is done — check
`git log`/`git submodule status` at the `TaccVisBuildSystem` root to
confirm, then move on to whatever's next.

## VisIt → promoted Qt6 (stampede3) — done, confirmed working end-to-end (2026-07-07)

VisIt's own private `build_visit`-built Qt 6.4.2 turned out unreliable: its
"already installed" checks (`bv_qt.sh`/`check_if_installed`) are bare
directory-existence tests, and on stampede3 the real qtbase content ended up
missing between runs while the checks kept reporting "already installed" —
symptom was a fully-"successful" VisIt build silently missing `libqxcb.so`
(no xcb platform plugin, VisIt can't run under X11). Same root-cause class of
bug also hit Vista (there, the pre-existing CPack `xcbglintegrations`
placeholder workaround fooled the check before Qt was ever really built).

**Fix (stampede3, `Visit/stampede3/visit.bld`):** symlink
`third_party/qt/6.4.2/linux-x86_64_gcc-13.2` → the promoted, already-working
`Qt6/build/stampede3/qt6` (6.8.3, has `libqxcb.so`) instead of letting
`build_visit` build its own. `bv_qt_build`'s checks see a complete install
and skip building Qt entirely; VTK/VisIt configure straight against it. Only
touches this one submodule copy — not TVBS.

**Second issue found once `libqxcb.so` genuinely existed:** `ldd` showed it
couldn't load — `libxcb-cursor.so`/`libxcb-icccm.so`/`libxcb-image.so`/
`libxcb-keysyms.so`/`libxcb-render-util.so` all "not found". These are
AppStream/EPEL-only packages (not stock OS), fetched by Qt6's own
`setup_deps.sh` just to *build* Qt6's xcb plugin, but never bundled into the
`qt6/` install tree — unlike ParaView, which bundles all runtime deps
directly into its own install (`fixup_bundle`-style), VisIt's CPack
packaging only copies a curated list of Qt plugin subdirs, and `bin/visit`'s
launcher only ever adds `$visitdir/lib` to `LD_LIBRARY_PATH`. **Fix:**
`set.env` now adds `Qt6/sources/$SYSTEM/deps/usr/lib64` to
`LD_LIBRARY_PATH` unconditionally (right next to where Qt6 itself gets
added) — explicitly a stopgap per the user until these get installed as
real system RPMs, at which point this block can just be deleted. Affects
VisIt and VTK's GUI variant alike (both link straight against the promoted
Qt6 without bundling), so it's not VisIt-specific.

**Confirmed:** `source set.env visit && visit` now actually runs on
stampede3.

**Not yet done:** roll the same two fixes out to vista/frontera/ls6's
`visit.bld` (only stampede3 and vista's `visit.bld` have been touched so
far, and vista's still needs the same Qt6-symlink treatment stampede3 got —
see the vista-specific notes above; frontera/ls6 untouched entirely).
