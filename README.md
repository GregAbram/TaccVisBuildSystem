# TaccVisBuildSystem

Consolidated top-level repo for TACC's visualization software builds — Qt6,
ParaView, VisIt, and VTK — across Frontera, Lonestar6 (ls6), Stampede3, and Vista.
Each app is a git submodule with its own history and its own detailed docs; this
repo just ties them together with a single entry point.

```
TaccVisBuildSystem/
├── build.sh    top-level dispatcher — detects system, builds the requested app
├── Qt6/        submodule — Qt6 build scripts (placeholder; see Qt6/README.md)
├── Paraview/   submodule — full TaccParaviewBuildSystem (TPBS)
├── Visit/      submodule — full TaccVisitBuildSystem (TVBS)
└── VTK/        submodule — placeholder for a future standalone VTK build
```

## Usage

```bash
bash build.sh              # build everything for the detected system
bash build.sh paraview     # build only ParaView (qt6 + paraview + paraview-osmesa)
bash build.sh visit        # build only VisIt
SYSTEM=ls6 bash build.sh   # override hostname-based system detection
```

`build.sh` delegates to each submodule's own `build.sh` — see `Paraview/README.md`
and `Visit/README.md` for what actually runs underneath (per-system `setup_deps.sh`
then the relevant `.bld` scripts).

## Status per app

- **Paraview** — working, actively building across all four systems. See
  `Paraview/README.md`, `Paraview/RPM-PACKAGING-NOTES.md`.
- **Visit** — working. See `Visit/README.md`, `Visit/RPM-PACKAGING-NOTES.md`.
  Frontera's build currently depends on Paraview's privately-built Qt6
  (`EXTERNAL_QT_DIR`) — see the "Known Quirks" section of `Visit/README.md` and
  point 2 in `Visit/RPM-PACKAGING-NOTES.md`.
- **Qt6** — not a working build system yet. `qt6.bld`/`*.env` were extracted from
  Paraview's private build as a starting point, but there's no `setup_deps.sh` or
  `sources/` here. Intent: build a real, standalone Qt6 per system, then package it
  as a proper `qt6` TACC module that both Paraview and Visit load instead of
  building or pointing at a private copy. See `Qt6/README.md`.
- **VTK** — placeholder only, no build scripts. Deliberately tabled until the
  `qt6` module above exists, since a standalone VTK build would otherwise repeat
  the same private-Qt-dependency problem a third time. See `VTK/NOTES.md` for the
  planned dependency strategy (what's system/module-provided vs. VTK-vendored) and
  the OSMesa/GUI variant split.

## Working with the submodules

Each submodule (`Paraview`, `Visit`) still has its own independent origin repo —
`TaccParaviewBuildSystem` and `TaccVisitBuildSystem` respectively — where day-to-day
development happens. To pull in new work:

```bash
cd Paraview && git pull <path-to-TaccParaviewBuildSystem> master && cd ..
git add Paraview && git commit -m "Update Paraview submodule"
```

Same pattern for `Visit`. `Qt6` and `VTK` don't have a separate upstream yet —
they're developed directly here (or in their own standalone repos,
`TaccQt6BuildSystem` and `TaccVtkBuildSystem`, if that becomes useful later).
