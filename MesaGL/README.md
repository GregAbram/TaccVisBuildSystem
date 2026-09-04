# MesaGL

Private Mesa 26.2.1 (GLX via `gallium-xlib` + llvmpipe + OSMesa Gallium
drivers, EGL explicitly disabled) built against a matching private
LLVM 22.1.8, for **Frontera only**.

## Why this exists

Frontera's nodes have no real 3D GPU — the only video device is a Matrox
G200eW3 (server BMC/remote-management, 2D console only, confirmed via
`lspci`). GLX-linked VTK/ParaView binaries fall back to the base-OS
software Mesa, which is capped below the OpenGL 3.2 core / GLSL 150
context VTK's OpenGL2 backend needs:

```
GLSL 1.50 is not supported. Supported versions are: 1.10, 1.20, 1.00 ES, and 3.00 ES
```

TACC's own site `swr` module (`/opt/apps/swr/`) doesn't fix this reliably.
Its launcher script only sets `GALLIUM_DRIVER=swr` for Mesa's Gallium
driver discovery, but on this node's glvnd-based Mesa stack that discovery
never actually picks up the swr backend — falls through to a real DRI
driver (fails, no GPU), then Mesa's own swrast DRI fallback (also fails to
load):

```
libGL error: failed to create dri screen
libGL error: failed to load driver: swrast
```

Plain `LD_LIBRARY_PATH` isn't reliable either — confirmed 2026-09-03
directly against `testing/qt6-vtk`'s `cone_test`: pointing `LD_LIBRARY_PATH`
at a real software `libGL.so.1` still hit the same failure. Only
`LD_PRELOAD`-ing it works, forcing global ELF symbol interposition so
every `gl*`/`glX*` call in the process resolves to the real implementation
regardless of what else loads (glvnd's own broken driver discovery never
gets a chance to run). See `frontera/mesagl.bld`'s own header comment and
`../Paraview/frontera/paraview/pv.bld`'s `pv-swr` wrapper (the sibling
workaround this package is meant to let ParaView eventually adopt instead
of maintaining its own separate copy — not done yet).

**Not OpenSWR.** VisIt solves this for itself with a *much* older private
build (`build_visit --mesagl`: Mesa 17.3.9 + LLVM 6.0.1 + OpenSWR, 8 source
patches to make 2018-era Mesa build against a modern toolchain). Decided
against replicating that recipe verbatim (2026-09-03): ls6/stampede3/vista
don't run any private Mesa/swr workaround at all — their system Mesa
(Rocky 8/9-era) already clears GLSL 1.50 on its own. Frontera's actual
problem is just an ancient RHEL7-era system Mesa, not a missing OpenSWR —
so this package builds a current, latest-stable Mesa instead, using
**llvmpipe** (Mesa's standard LLVM-JIT'd software rasterizer — same role
OpenSWR played, no separate exotic driver, no patches needed since a
current release builds cleanly against a current toolchain by design).
The wrapper script is named `mesagl-preload`, after the package, rather
than after the site `swr` module — the implementation underneath is
llvmpipe, not OpenSWR, so a swr-named wrapper would misdescribe it.

## Usage — building

```bash
cd MesaGL
bash build.sh          # runs frontera/setup_deps.sh then frontera/mesagl.bld
bash build.sh -c       # clean restart: wipes build/frontera and sources/
```

`setup_deps.sh` needs `llvm-project-22.1.8.src.tar.xz` (LLVM's monorepo
tarball — llvm and clang both inside, unlike the old split llvm+cfe
tarball era) and `mesa-26.2.1.tar.xz`. Both URLs were confirmed reachable
2026-09-03; Mesa and LLVM both release frequently, so if either 404s by
the time this runs, check `https://archive.mesa3d.org/` and
`https://github.com/llvm/llvm-project/releases` for whatever's current
and bump the version pins in `setup_deps.sh`, `mesagl.bld`,
`mesagl-tar.spec`, and `../local-modules.sh` (all four hardcode the same
version numbers — no single source of truth for them yet).

Needs `meson`+`ninja` on `PATH` — Mesa 26.x dropped the old autotools
build entirely. If a `meson`-providing module doesn't already exist on
Frontera, `pip install meson ninja` into a venv works fine too.

## Usage — testing without installing

Same `rpm2cpio`/`local-modules.sh` pattern as every other package in this
repo (see the top-level README's "Usage — testing a built RPM without
installing it" section):

```bash
mkdir -p /tmp/rpmtest && cd /tmp/rpmtest
rpm2cpio /path/to/mesagl-*.rpm | cpio -idmv
cp /path/to/TaccVisBuildSystem/local-modules.sh .
source local-modules.sh mesagl
mesagl-preload ./cone_test        # or any other GLX-linked binary
```

Or, before packaging at all, straight out of the raw build tree:

```bash
build/frontera/mesagl-install/bin/mesagl-preload ./cone_test
```

## Status

Package scaffolding added 2026-09-03, following the `Qt6/` layout (the
smallest existing package) — `build.sh`/`status.sh`/`prep_for_rpm.sh`/
`mesagl-tar.spec` plus top-level wiring in `../build.sh`, `../status.sh`,
`../stage-rpm.sh`, `../build-vis-rpms.sh`, `../local-modules.sh`. Not yet
built or tested end-to-end — see `../RPM-TESTING-STATUS.md` once that
happens. Recipe verified against real, reachable URLs and current Mesa
meson option names/values (web search 2026-09-03), but the actual build
has not yet been run for real — treat the exact meson flag set in
`mesagl.bld` as a strong first attempt, not a confirmed-working recipe,
until it's actually been built once.
