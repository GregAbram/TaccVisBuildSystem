# Session Handoff — TACC Visualization Software Builds

Written as a checkpoint in case this session needs to restart. Covers what
exists, what was decided, and exactly what's in progress right now.

## Key locations

- **TPBS** (live, actively building ParaView): `/work/01249/gda/PV-superbuild/TaccParaviewBuildSystem`
- **TVBS** (live VisIt build system): `/work/01249/gda/VISIT/TaccVisitBuildSystem`
- **TaccVisBuildSystem** (this consolidated repo): `/work/01249/gda/TaccVisBuildSystem`
  — a git repo with four submodules: `Paraview` (cloned from TPBS), `Visit`
  (cloned from TVBS), `Qt6` (new — see below), `VTK` (placeholder, tabled).
- **TaccQt6BuildSystem**: `/work/01249/gda/TaccQt6BuildSystem` — standalone
  sibling repo that `TaccVisBuildSystem/Qt6` is kept in sync with.
- **TaccVtkBuildSystem**: `/work/01249/gda/TaccVtkBuildSystem` — same idea for
  VTK (still just a placeholder). An older, untouched, non-git placeholder
  `TaccVtkBuildTree` also still exists and was deliberately left alone.
- **mpi-diag/**: `/work/01249/gda/PV-superbuild/TaccParaviewBuildSystem/mpi-diag/`
  — minimal MPI test programs (`ping_ring.c`, `collectives_test.c`) written to
  reproduce the PSM2 MPI bug independent of ParaView.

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
