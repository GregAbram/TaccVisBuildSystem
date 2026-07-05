# TaccQt6BuildSystem

Qt6 build scripts extracted from
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) (TPBS), where
they originated as a private, per-project Qt6 build. This is the start of making Qt6 a standalone,
shareable build — intended to eventually produce a proper `qt6` TACC module that
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) and
[TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem) (specifically its Frontera
build, which currently points `EXTERNAL_QT_DIR` at TPBS's private Qt6 build) both
load instead of building or pointing at a private copy.

## Status: not yet a working build system on its own

What's here is exactly what was extracted, unmodified: `{system}/{system}.env` +
`{system}/qt6.bld` for frontera, ls6, stampede3, vista. What's still needed:

- **`sources/`** — TPBS's `setup_deps.sh` fetches `qt-everywhere-src-6.8.3` and the
  per-system XCB/xkbcommon RPM extraction (`deps/usr/`) as part of a combined
  ParaView+Qt setup step. This repo needs its own `setup_deps.sh` per system that
  does just the Qt-relevant subset.
- **`build/`** — created at runtime by `qt6.bld`, same as in TPBS. The scripts'
  `HERE`/`TREE`/`SOURCES`/`BUILD` path logic is unchanged and assumes this same
  one-level nesting (`{system}/qt6.bld`, one level below the repo root), so it
  should work as-is once `sources/` is populated.
- **Module creation** — once a build succeeds per system, package it as a proper
  Lmod `qt6` module (not yet designed).
- Decide whether both Qt 6.8.3 (what TPBS currently builds) and Qt 6.4.2 (VisIt's
  own default) are actually needed, or whether standardizing everything on 6.8.3
  (already proven to work for VisIt via the `EXTERNAL_QT_DIR` patch on Frontera) is
  sufficient — see [TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem)'s
  `RPM-PACKAGING-NOTES.md` for that discussion.
