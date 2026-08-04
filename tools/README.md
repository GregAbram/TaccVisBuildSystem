# tools

Cross-project build/packaging tools — currently just `patchelf` (and, on
ls6, `chrpath` as a fallback). Promoted out of `Paraview/`, where this
originated, once it became clear it wasn't Paraview-specific: every
project's `prep_for_rpm.sh` (`Paraview`, `VTK`, `Visit`, `Qt6`) needs
`patchelf` for its `clean_rpaths()` RPATH-cleanup step before tarring up an
install tree, and on ls6, ParaView's own build (`pv.bld`) needs it too,
since the `paraview-superbuild`'s internal `fixup_bundle.unix.py` invokes
`patchelf` directly at install time. Same reasoning as Qt6's own promotion
into a top-level project instead of living inside `Paraview/`.

## Usage

```bash
bash setup_deps.sh
SYSTEM=ls6 bash setup_deps.sh     # override hostname-based detection
```

Only **ls6** and **vista** actually need this — Frontera and Stampede3 both
have a working system `patchelf`, so the script no-ops there (detects the
system one and exits). Run once per system that needs it, from a login node
(needs internet access to fetch source/RPMs).

Result: `build/$SYSTEM/bin/patchelf` (+ `chrpath` and a segfault-fallback
wrapper on ls6 — see below). `build/` is gitignored; nothing here is
committed except the scripts.

## Why ls6 needs a wrapper, not just a newer patchelf

`patchelf` — any version, including a freshly-built 0.18.0 — segfaults on
ls6 doing `--set-rpath` on large ELFs (`pvdataserver`, `pvpython`,
`pvserver`; see `Paraview/RPM-PACKAGING-NOTES.md`). `setup_deps.sh` installs
`bin/patchelf` as a wrapper script (the real binary moves to
`patchelf.real`): on exit 139 from a `--set-rpath` call, it falls back to
`chrpath -r`, which can shrink/replace rpaths without crashing.

Vista has no system `patchelf` at all, but hasn't shown this segfault —
patchelf 0.18.0 built from source (plain autotools, no arch-specific code)
is installed there unwrapped. If a similar segfault ever turns up on Vista,
mirror ls6's wrapper here.

## Consumers

- `Paraview/prep_for_rpm.sh`, `VTK/prep_for_rpm.sh`, `Visit/prep_for_rpm.sh`,
  `Qt6/prep_for_rpm.sh` — each auto-prepends `../tools/build/$SYSTEM/bin` to
  `PATH` if it exists, before checking for `patchelf`.
- `Paraview/ls6/paraview/pv.bld` — prepends the same path before running the
  superbuild, and errors clearly if `setup_deps.sh` hasn't been run yet.
