# TaccQt6BuildSystem

Qt6 build scripts extracted from
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) (TPBS), where
they originated as a private, per-project Qt6 build. This is the start of making Qt6 a standalone,
shareable build — intended to eventually produce a proper `qt6` TACC module that
[TaccParaviewBuildSystem](../PV-superbuild/TaccParaviewBuildSystem) and
[TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem) (specifically its Frontera
build, which currently points `EXTERNAL_QT_DIR` at TPBS's private Qt6 build) both
load instead of building or pointing at a private copy.

## Status: buildable, not yet consumed by anything

`{system}/setup_deps.sh` now exists for all four systems — extracted from TPBS's
combined ParaView+Qt setup script, keeping only the Qt-relevant subset (XCB/xkbcommon
RPM extraction + the shared `qt-everywhere-src-6.8.3` download). Dropped entirely:
the `paraview-superbuild` clone (not needed here), and ls6's `patchelf`/`chrpath`
build (that's only for ParaView's own `fixup_bundle` step later, not for Qt6 itself).

```bash
bash {system}/setup_deps.sh   # from a login node, internet access required
bash {system}/qt6.bld         # unchanged from TPBS — no path changes needed,
                               # since this repo has the same one-level nesting
                               # ({system}/qt6.bld, sources/, build/) it always did
```

What's still needed:

- **Have ParaView's `pv.bld` build against this install tree** instead of its own
  private one (`QT6DIR="$BUILD/qt6"` → point at this repo's `build/{system}/qt6`
  instead) — the actual "promotion" step. Not done yet. No completed builds exist
  anywhere in `TaccVisBuildSystem` (no `build/`/`sources/` at all — see main
  [README.md](../README.md)), so there's no differential risk between systems for
  this experiment; pick whichever is most convenient to test on.
- **Module creation** — package a completed build as a proper Lmod `qt6` module
  once the above is proven to work for at least one system.
- Decide whether both Qt 6.8.3 (what TPBS currently builds) and Qt 6.4.2 (VisIt's
  own default) are actually needed, or whether standardizing everything on 6.8.3
  (already proven to work for VisIt via the `EXTERNAL_QT_DIR` patch on Frontera) is
  sufficient — see [TaccVisitBuildSystem](../VISIT/TaccVisitBuildSystem)'s
  `RPM-PACKAGING-NOTES.md` for that discussion.
