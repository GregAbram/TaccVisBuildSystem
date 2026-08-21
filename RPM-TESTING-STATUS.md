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
| ParaView | ⬜ | ✅ | ✅ | ⬜ |
| ParaView-OSMesa | ⬜ | ✅ | ✅ | ⬜ |
| VisIt | ⬜ | ✅ | ✅ | ⬜ |
| VTK | ⬜ | ✅ | ✅ | ⬜ |
| VTK-OSMesa | ⬜ | ✅ | ✅ | ⬜ |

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
