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
| ParaView | ⬜ | ⬜ | ✅ | ⬜ |
| ParaView-OSMesa | ⬜ | ⬜ | ✅ | ⬜ |
| VisIt | ⬜ | ⚠️ | ✅ | ⬜ |
| VTK | ⬜ | ⬜ | ✅ | ⬜ |
| VTK-OSMesa | ⬜ | ⬜ | ✅ | ⬜ |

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

**Stampede3 — all five verified, column complete as of 2026-08-21.**
ParaView/ParaView-OSMesa verified 2026-08-20; VTK/VTK-OSMesa and VisIt
(both serial and parallel engine launch correctly) verified 2026-08-21.

**ls6 / VisIt** — GUI launches, engine launches, but `engine_ser` runs
even though the host profile's `activeProfile` is set to `parallel`
(`launchMethod="ibrun"`). Confirmed via `ps aux` that `engine_par` is
genuinely not what starts, not just a UI-display issue — ruled out: bad
host-profile file content, stale `~/.visit`, stale `~/.config` Qt
settings, stale shell/module state, hostname-pattern mismatch, missing
`ibrun`/`impi`. Root cause not yet found — open investigation, not a
"works with caveats" situation, more accurate as "broken in a way not
yet understood." **Confirmed 2026-08-21 this is ls6-specific, not a
general VisIt/schema/spec bug**: Stampede3's VisIt launches both serial
*and* parallel correctly, same spec, same schema — so whatever's wrong
is something particular to ls6's environment/setup, not something wrong
with the host-profile-generation logic itself. Narrows the search
considerably if this gets picked back up (impi/ibrun version
differences between ls6 and Stampede3 seem like the most likely place
to start, given that's the main thing that differs between a working
and a broken system here).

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
