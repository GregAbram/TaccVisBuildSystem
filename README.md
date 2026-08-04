# TaccVisBuildSystem

Consolidated top-level repo for TACC's visualization software builds — Qt6,
ParaView, VisIt, and VTK — across Frontera, Lonestar6 (ls6), Stampede3, and Vista.
Plain git repo, no submodules (severed 2026-07-07 — see `SESSION-HANDOFF.md`'s
"Submodules severed" section for why and how, including how to still reach each
app's pre-severing history). `Paraview/`, `Qt6/`, `Visit/`, `VTK/` are ordinary
tracked directories, each with its own detailed docs.

```
TaccVisBuildSystem/
├── build.sh          top-level dispatcher — detects system, builds the requested app
├── build.slurm       SLURM batch script — build.sh all, 24h walltime
├── submit_build.sh   sbatch wrapper — fills in system-tagged log filenames
├── Qt6/              Qt6 build scripts, promoted/shared by Paraview and VTK
├── Paraview/         ParaView build scripts
├── Visit/            VisIt build scripts
├── VTK/              standalone VTK build scripts
└── tools/            patchelf (+ chrpath on ls6), promoted/shared by every
                       project's prep_for_rpm.sh and by Paraview's own build
```

## Usage

```bash
bash build.sh              # build everything for the detected system
bash build.sh paraview     # build only ParaView (qt6 + paraview + paraview-osmesa)
bash build.sh visit        # build only VisIt
SYSTEM=ls6 bash build.sh   # override hostname-based system detection
bash build.sh all -c       # wipe build/$SYSTEM and sources/$SYSTEM, rebuild from scratch
```

`build.sh` delegates to each project's own `build.sh` — see `Paraview/README.md`
and `Visit/README.md` for what actually runs underneath (per-system `setup_deps.sh`
then the relevant `.bld` scripts).

### Running on a compute node via SLURM

`build.sh` typically takes hours, so don't run it directly on a login node —
submit it as a batch job instead:

```bash
bash submit_build.sh -p <queue> [-A <account>]
```

`submit_build.sh` detects the system (same hostname logic as `build.sh`), then
submits `build.slurm` (24h walltime, `build.sh all`) via `sbatch`, passing
`-o`/`-e` log filenames tagged with the system name
(`build-<system>-<jobid>.{out,err}`) — `build.slurm`'s own `#SBATCH -o`/`-e`
can't do this themselves, since those directives are parsed before the job
runs and can't reference `$SYSTEM` or anything else computed at runtime.
Queue and account aren't hardcoded, since each of the four systems' SLURM
instances only knows its own queue names — pass them at submit time, so the
same `submit_build.sh`/`build.slurm` pair works unmodified on all four.

`build.sh`'s own state tracking (`build/$SYSTEM/<variant>.state`:
not-started/in-progress/done) makes a job safely re-submittable if it
doesn't finish inside the walltime limit — already-`done` variants are
skipped on the next run, and a variant that was mid-build resumes from
`make`'s own incremental object-file state rather than starting over.

Need a single app instead of the `all` default, or to skip the wrapper's
filename tagging? Call `sbatch` directly:

```bash
sbatch -p <queue> [-A <account>] build.slurm [app]
```

## Status per app

Per-system state, from each project's own `build/$SYSTEM/<variant>.state`
tracking (not-started / in-progress / done) as of 2026-07-09:

- **Qt6** — done on all four systems. Promoted: both Paraview and VTK point at
  it (`QT6DIR`) instead of building their own private copies. Confirmed
  relocatable this session (copied a completed build to a fresh path, zero
  unresolved library dependencies once the two genuinely-external pieces —
  the `gcc` module and a small XCB deps stopgap — are present). See
  `Qt6/README.md`.
- **Paraview** — done on all four systems, both `paraview` and
  `paraview-osmesa` variants. Most of these predate this session's fixes
  (pinned source to the `6.1.1` release tarball instead of floating
  `git`/`master`, fixed a wslink packaging gap, fixed a `stillRender()`
  crash in ParaViewWeb, fixed a bundled-library RPATH bug affecting RPM
  relocatability) and haven't been rebuilt against them yet — only
  Stampede3's `paraview-osmesa` has, and is confirmed working end to end.
  See `Paraview/README.md`, `Paraview/RPM-PACKAGING-NOTES.md`.
- **Visit** — done on ls6/Stampede3/Vista, in-progress on Frontera. Frontera's
  build still depends on Paraview's *old, privately-built* Qt6 at an external
  path (`EXTERNAL_QT_DIR`, pointing outside this repo) rather than the
  promoted `Qt6/` above — see the "Known Quirks" section of `Visit/README.md`
  and point 2 in `Visit/RPM-PACKAGING-NOTES.md`. The other three systems build
  their own bundled Qt and don't have this cross-repo dependency.
- **VTK** — done (both `vtk` and `vtk-osmesa` variants) on Stampede3 and
  Vista, in-progress on ls6 (`vtk` only so far), not started on Frontera. See
  `VTK/NOTES.md` for the per-fix history (JPEG/HDF5/lz4/MPI issues hit and
  resolved while getting Stampede3 working) and the dependency strategy
  (what's system/module-provided vs. VTK-vendored).

## Repo layout notes

Each project directory still preserves its own pre-severing commit history as
a second parent on its fold-in commit (`git log <fold-commit>^2 -- <path>` —
plain `git log`/`git blame` on a file only shows history from the fold-in
forward, since the path was unprefixed before the fold). See
`SESSION-HANDOFF.md`'s "Submodules severed" section for the full mechanics
and why plain `git subtree` wasn't used.

Sources common to every system (e.g. `Paraview/sources/paraview-superbuild`,
`VTK/sources/VTK`) are cloned once and shared, not duplicated per system —
each project's `setup_deps.sh` `flock`s the shared clone step so concurrent
`build.sh` runs on different systems (all writing to the same underlying
`/work` filesystem) can't race each other into a corrupted checkout.
