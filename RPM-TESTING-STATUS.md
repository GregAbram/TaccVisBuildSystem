# RPM Testing Status

Tracks end-to-end verification of each built RPM, per system — not build
status (`status.sh` already covers that) and not packaging status
(`stage-rpm.sh`/`copyout.sh`/`build-vis-rpms.sh` having run), but whether
the actual installed/extracted RPM has been confirmed to *work*: launches,
renders, and (where relevant) uses the resources it's supposed to.

Update this as you go rather than trusting memory across sessions — this
whole effort exists because several "should work" assumptions turned out
wrong once actually tested (stale tarballs, corrupted bundled libraries
that shipped silently, host profiles pointing at the wrong path, etc.).

## Status legend

- ✅ Verified working end-to-end
- ⚠️ Partially verified / working with caveats (see Notes)
- ❌ Verified broken, not yet fixed
- ⬜ Not yet tested

## Matrix

| App | Frontera | ls6 | Stampede3 | Vista |
|---|---|---|---|---|
| ParaView | ✅ | ✅ | ✅ | ✅ |
| ParaView-OSMesa | ✅ | ✅ | ✅ | ✅ |
| VisIt | ✅ | ✅ | ✅ | ⬜ |
| VTK | ✅ | ✅ | ✅ | ✅ |
| VTK-OSMesa | ⬜ | ✅ | ✅ | ✅ |

## Notes

**General — VisIt's serial/parallel choice dialog appearing correctly
does NOT confirm the host profile's `directory` field is patched.**
Confirmed live 2026-08-21: got the dialog offering both serial and
parallel (meaning the `LaunchProfile` objects parsed fine), but *both*
choices failed with "couldn't launch the engine" — root cause was still
the same unpatched `directory` field (pointing at the real
`%{INSTALL_DIR}` production path instead of the actual test-extraction
directory) as the earlier "Unable to launch program /opt/apps/..." bug.
The dialog reflects the `LaunchProfile` objects' own fields
(`profileName`/`parallel`/`launchMethod`), which parse independently of
whether `directory` is correct — that field only matters once VisIt
actually tries to exec a binary there. So: dialog showing both options
correctly is *not* sufficient evidence the profile is fully patched for
this extraction — always re-check `directory` directly
(`grep 'name="directory"' .../.visit/hosts/host_tacc_<system>.xml`)
before assuming an engine-launch failure is something new.

**ls6 — all five verified, column complete as of 2026-08-21.**
ParaView/ParaView-OSMesa and VisIt verified earlier the same day; VTK
(`testing/qt6-vtk`) and VTK-OSMesa (`testing/vtk-osmesa`) verified last,
after re-running `prep_for_rpm.sh`/`copyout.sh`/`build-vis-rpms.sh` to
pick up a stale `vtk-osmesa` tarball. The initial VTK-OSMesa CMake
configure failure ("can't find VTKConfig.cmake") turned out to be a
stale `CMakeCache.txt`/shell-environment leftover from an earlier failed
attempt, not a packaging bug — `vtk-config.cmake` was confirmed present
at the expected path (`$VTK_OSMESA_DIR/lib64/cmake/vtk-9.5/`) the whole
time; a clean `build/` dir resolved it.

**Stampede3 — all five verified, column complete as of 2026-08-21.**
ParaView/ParaView-OSMesa verified 2026-08-20; VTK/VTK-OSMesa and VisIt
(both serial and parallel engine launch correctly) verified 2026-08-21.

**ls6 / VisIt — `engine_ser`-instead-of-`engine_par` issue: RESOLVED,
root cause never conclusively identified.** Originally: GUI and engine
both launched, but `engine_ser` ran even though the host profile's
`activeProfile` was set to `parallel` (`launchMethod="ibrun"`) —
confirmed via `ps aux` this was real, not a UI-display issue; ruled out
bad host-profile content, stale `~/.visit`, stale `~/.config` Qt
settings, stale shell/module state, hostname-pattern mismatch, missing
`ibrun`/`impi`. Confirmed ls6-specific (not a general spec/schema bug)
by Stampede3 working correctly on the identical spec. Confirmed 2026-08-21
that both serial *and* parallel now launch correctly on ls6 too — but
between then and now, several other things also changed (full rebuild
of the RPM from current code, fresh extraction, `~/.visit`/`~/.config`
already cleared) — so it's not clear *which* of those actually fixed
it, or whether it was ever really ls6-specific at all rather than just
an artifact of testing a stale/partial extraction the whole time. Not
worth chasing further now that it's confirmed working, but worth
knowing this was never definitively root-caused if it recurs.

**ls6 / VisIt** — also needed, before the above became testable at all:
- Full xcb-util/xkbcommon-x11/ICU family un-bundled from
  `Visit/prep_for_rpm.sh` (`4716791`, `f01e3dd`) — a *stale* RPM built
  before these fixes will still hit the original patchelf
  alignment-corruption whack-a-mole; confirm `git log` on
  `Visit/prep_for_rpm.sh` includes these before assuming a fresh
  extraction should be clean.
- `xcb-util-cursor` genuinely isn't a system package on ls6 (confirmed
  via `rpm -q`) — testing via raw `rpm2cpio` extraction (not a real
  `rpm -i`) needs `Qt6/sources/ls6/deps/usr/lib64` prepended to
  `LD_LIBRARY_PATH` as a stand-in, since `Requires:` isn't enforced by a
  bare extraction.
- Host profile's `directory` field needs manual patching to the actual
  test-extraction path for any relocated/rpm2cpio-extracted copy (real
  installs get this right automatically via `%{INSTALL_DIR}`).

**Frontera / VisIt** — same host-profile `directory` patch needed and
confirmed working (fixed the "Unable to launch program /opt/apps/..."
error). GLX rendering needs OpenSWR (`module load swr` +
`pv-swr`-equivalent LD_PRELOAD, or manual `LD_PRELOAD`) since Frontera's
nodes have no real 3D GPU and the `swr` module's own `GALLIUM_DRIVER=swr`
mechanism doesn't work on this node's glvnd-based Mesa stack — see
`VTK/NOTES.md` item 9 (worth updating with this correction) and
`Paraview/frontera/paraview/pv.bld`'s `pv-swr` wrapper. VisIt itself
(`gui`/`viewer`) doesn't yet have the equivalent `pv-swr`-style wrapper —
only ParaView does so far.

**Frontera / ParaView** — `pv-swr` wrapper added
(`Paraview/frontera/paraview/pv.bld`) for the same GLX/no-GPU issue, not
yet confirmed against a rebuilt RPM.

**Frontera / Qt6** — `QT_QPA_FONTDIR` fixed in `qt6-tar.spec` (`fba7264`,
was hardcoded to the Rocky8 path with no Frontera override) — needs a
rebuilt Qt6 RPM to actually verify the fix, not yet confirmed end-to-end.

**Frontera — ParaView/ParaView-OSMesa/VisIt/VTK all confirmed working as
of 2026-09-03.** VTK-OSMesa not yet tested (column left incomplete).

**Frontera / ParaView-OSMesa — dual-LLVM crash root-caused and fixed
(`66a2399`).** `pvserver` segfaulted (later a cleaner `LLVM ERROR:
inconsistency in registered CommandLine options`) on every client connect.
Root cause, confirmed via an `LD_DEBUG=libs` trace: the headless capability
probe tries `vtkEGLRenderWindow` before falling back to OSMesa; the failed
EGL attempt still `dlopen`s RHEL7's system `libEGL_mesa.so.0` ->
`libLLVM-7-rhel.so` as a side effect, and when the OSMesa fallback then
`dlopen`s this build's own bundled `libOSMesa.so` (linked against a
*separate* LLVM 15), the two incompatible LLVM copies' global
`cl::opt`/`ManagedStatic` registration collides. Fix: `-DVTK_OPENGL_HAS_EGL=OFF`
added to `Paraview/frontera/paraview-osmesa/pvo.bld`'s cmake invocation,
compiling EGL out entirely so the probe can never attempt it.
**Gotcha hit along the way:** after the fix landed and a rebuild ran, the
crash still reproduced identically — turned out `paraview-osmesa-install-frontera.tar.gz`
(the tarball `stage-rpm.sh`/`prep_for_rpm.sh` produces and `build-vis-rpms.sh`
actually packages) was over two weeks stale, predating the fix entirely,
while the sibling plain-`paraview` tarball *had* been refreshed — the
build+install were genuinely fixed the whole time, only the packaging step
for this one variant hadn't rerun. Always check the actual tarball's mtime
in `rpm-tarballs/` before re-diagnosing a "fix that didn't work."

**Frontera / VisIt — both known bugs fixed and confirmed end-to-end.**
1. Host profile `directory` field patch (same as documented above) —
   confirmed working.
2. **New: VISITHOME-nesting bug in `visit-tar.spec`, already fixed in this
   repo's history but the RPM under test predated the fix.** VisIt's own
   `host_profile.py` globs `$VISITHOME/.visit/hosts/*.xml`, where
   `$VISITHOME` resolves *one level below* `%{INSTALL_DIR}` (matching where
   the `current` symlink points), not `%{INSTALL_DIR}` itself —
   `visit-tar.spec` already writes the bundled host profile to the correct
   nested path, but the RPM being tested was built before that fix
   (same-day timestamp coincidence, easy to miss). Symptom before the fix:
   `File → Open` silently launched `engine_ser` with no serial/parallel
   dialog at all (different from ls6's dialog-appears-but-picks-wrong-engine
   mystery — here the auto-launch-on-open code path never found *any*
   profile at the location it actually checks, so it fell back to
   whatever's first). After repackaging with the current spec and a clean
   `rm -rf` + re-extract (a prior partial/messy extraction had also
   temporarily dropped the outer `bin/`/`current` — re-extracting fresh
   fixed that too): `File → Open` on a *completely fresh* `~/.visit/hosts/`
   (nothing manually copied in) correctly shows the serial/parallel dialog
   and launches `engine_par` — confirmed zero-manual-setup, matching how a
   real production install already behaves.
3. **VisIt's own private Mesa/OpenSWR bundling means it needs no
   `pv-swr`-equivalent wrapper at all**, unlike ParaView/VTK — see
   `VTK/NOTES.md` item 5: `vtk-osmesa`/`paraview-osmesa` already reuse
   VisIt's private Mesa 17.3.9 (llvmpipe + OpenSWR) build for
   `libOSMesa.so`, and VisIt's own GUI/viewer render windows apparently go
   through that same bundled Mesa rather than the broken system one.

**Frontera / VTK — `pv-swr` (or equivalent `LD_PRELOAD`) is required, not
optional.** Confirmed via `testing/qt6-vtk`'s `cone_test`: without any
wrapper, hits `GLSL 1.50 is not supported` (base-OS software Mesa too
old). With just `module load swr` + `LD_LIBRARY_PATH` pointed at
`$TACC_SWR_LIB` (no `LD_PRELOAD`) — confirmed **not sufficient**, same
`failed to create dri screen`/`failed to load driver: swrast` failure as
the raw `swr` launcher command. Only `LD_PRELOAD`ing the real `libGL.so.1`
(via `pv-swr` or the equivalent env var by hand) actually works — see
`VTK/NOTES.md` item 9, worth updating with this correction (it currently
implies plain `LD_LIBRARY_PATH` was sufficient, confirmed only against
`swr/19.0.6`). **Version-specific gotcha:** `swr/19.0.6`'s `libGL.so.1`
lives directly in `$TACC_SWR_LIB` (`.../lib`), but `swr/21.2.5`'s lives in
the *sibling* `lib64` dir instead — `$TACC_SWR_LIB` alone resolves to the
wrong directory for that version; `pv-swr`'s own
`SWR_LIB64="${TACC_SWR_LIB%/lib}/lib64"` computation already accounts for
this, but a manual `LD_PRELOAD` needs the same adjustment for `21.2.5`.

**Vista — ParaView/ParaView-OSMesa/VTK/VTK-OSMesa all confirmed working
2026-09-03, tested on a Grace-Grace (GG, no GPU) node.** No private
Mesa/`swr`-equivalent wrapper needed on Vista at all, unlike Frontera —
Vista's system Mesa (Rocky 9-era) is modern enough that glvnd's normal
runtime dispatch to Mesa's own llvmpipe fallback just works. Consistent
with ls6/stampede3 never needing this either — Frontera's problem was
always "ancient RHEL7 Mesa," not "no GPU" per se. Grace-Hopper (GH, real
NVIDIA GPU) nodes not yet tested directly, but no build-time GPU dependency
expected (GLX linking is a runtime glvnd concern, not baked in at compile
time) — same binaries should work correctly on GH via the normal
hardware-vendor dispatch path. Worth confirming on a real GH allocation
regardless, and worth checking whether a GG node with NVIDIA userspace
libraries present-but-unbacked-by-hardware could confuse glvnd's vendor
selection the way system Mesa's own broken dispatch did on Frontera — not
observed, but not specifically ruled out either.

**Vista / VisIt — same private-Qt-vs-promoted-Qt6 bug as ls6 originally
had, root-caused and fix pushed (`5e0ad9b`), not yet retested.**
`build_visit` builds its own private Qt 6.4.2 for VisIt (separate from
this repo's promoted/shared Qt6 6.8.3 module) unless explicitly told not
to; on Vista, that private Qt's own xcb platform plugin build silently
failed to produce `libqxcb.so` (Qt disables a plugin rather than
hard-failing when its own deps aren't found at configure time — confirmed
the *promoted* Qt6 module's `libqxcb.so` works fine via `cone_test`, so
this was specific to the private build_visit Qt, not a general Vista xcb
problem). Same root cause and fix already proven working on stampede3
(original) and ported to ls6: `visit.bld` now symlinks the path
`bv_qt.sh`'s own "already installed" check looks for
(`$BUILD/third_party/qt/6.4.2/$VISITARCH`) directly at the promoted Qt6
install, so `build_visit` skips its private Qt build entirely and VisIt
configures against the known-good promoted one instead. Needs a rebuild
(clearing any stale private-Qt build state first) to confirm.
