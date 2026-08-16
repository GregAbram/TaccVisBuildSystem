# TaccVisitBuildSystem

Self-contained build system for **VisIt 3.5.0** on four TACC HPC clusters: Frontera, Lonestar6, Stampede3, and Vista. All scripts are HERE-relative; no hardcoded absolute paths.

---

## Directory Structure

```
TaccVisitBuildSystem/
│
├── build.sh              top-level dispatcher — detects system, runs steps in order
├── status.sh             status report across all systems
├── fetch-third-party.sh  downloads all third-party tarballs into sources/third-party/
│
├── sources/              populated by setup_deps.sh (run once per system, login node)
│   ├── visit/                  VisIt git clone at v3.5.0 (shared across all systems)
│   ├── third-party/            all VisIt third-party tarballs (shared)
│   ├── ls6/deps/usr/           XCB/xkb RPMs extracted (Rocky 8 x86_64)
│   ├── stampede3/deps/usr/     XCB/xkb RPMs extracted (Rocky 8 x86_64, same as ls6)
│   └── vista/deps/usr/         XCB/xkb RPMs extracted (Rocky 9 aarch64)
│
├── build/                created at runtime
│   └── {system}/
│       ├── src/          rsync of sources/visit/ (contains build_visit, bv_cmake.sh, etc.)
│       ├── visit/        copy of source that build_visit configures and builds from
│       ├── third_party/  per-system symlinks to sources/third-party/*
│       ├── cmake-3.26.6.tar.gz  symlink (build_visit parallel step looks here)
│       ├── install/      --prefix destination (install/bin/visit is the sentinel)
│       └── logs/         build_visit.log
│
├── frontera/
│   ├── frontera.env      module + compiler setup
│   ├── setup_deps.sh     verify system packages, clone visit, fetch tarballs, prep workspace
│   └── visit.bld         build VisIt (run as batch job)
│
├── ls6/
│   ├── ls6.env
│   ├── setup_deps.sh     fetch Rocky 8 XCB RPMs, clone visit, fetch tarballs, prep workspace
│   └── visit.bld
│
├── stampede3/
│   ├── stampede3.env
│   ├── setup_deps.sh     same RPM set as ls6 (both Rocky 8 x86_64)
│   └── visit.bld
│
└── vista/
    ├── vista.env
    ├── setup_deps.sh     fetch Rocky 9 aarch64 XCB RPMs, clone visit, fetch tarballs
    └── visit.bld
```

---

## System Descriptions

| System     | OS         | Arch    | MPI             | Notes |
|-----------|-----------|--------|----------------|-------|
| Frontera  | RHEL 7    | x86_64 | Intel MPI 21.9 | All devel headers system-installed; no deps tree |
| Lonestar6 | Rocky 8   | x86_64 | Intel MPI 19.0 | intel/19.1.1 exposes gcc 9.4.0; XCB RPMs from Rocky 8 + EPEL 8 |
| Stampede3 | Rocky 8/9 | x86_64 | IMPI 21.11     | intel/24.0 exposes gcc 13.2; Intel bundled Python removed from PATH |
| Vista     | Rocky 9.7 | aarch64 | OpenMPI 5.0.5 | GH200 nodes; PYTHON_BIN_ARCH=linux-aarch64_gcc-13.2 |

---

## Sequence of Operations

### Step 1 — `setup_deps.sh` (login node, once per system)

```bash
cd TaccVisitBuildSystem/{system}
bash setup_deps.sh
```

Downloads RPMs (if needed), clones `sources/visit/` at v3.5.0, downloads all
third-party tarballs to `sources/third-party/`, and populates `build/{system}/src/`,
`build/{system}/visit/`, and `build/{system}/third_party/`.  Idempotent — safe to re-run.

### Step 2 — `visit.bld` (batch job, after setup_deps.sh)

```bash
bash {system}/visit.bld 2>&1 | tee bld.out
```

Loads the system module environment, sets up compiler/pkg-config search paths,
applies patches (bv_cmake.sh bootstrap-flags typo, WindowMetrics.C xcb guards),
then invokes `build_visit --parallel --cmake --mesagl`.

**Frontera only:** `visit.bld` does not build its own Qt. It points `EXTERNAL_QT_DIR`
at this repo's own `Qt6/build/frontera/qt6` (Qt 6.8.3, built by `Qt6/frontera/qt6.bld`,
its own top-level project within TaccVisBuildSystem) and patches `bv_qt.sh` to treat
that as already installed. This means **Frontera's VisIt build depends on Qt6 having
already been built for frontera** via `Qt6/build.sh` (or `build.sh qt6` at the repo
root) first — if that install is ever moved, rebuilt, or wiped, VisIt's frontera build
breaks with it. ls6/stampede3/vista have no such dependency — they let `build_visit`
build its own bundled Qt (6.4.2) in-tree as usual.

`EXTERNAL_QT_DIR` previously pointed outside this repo entirely, at a separate,
older project (`/work2/.../PV-superbuild/TaccParaviewBuildSystem/build/frontera/qt6`,
in `gda`'s own personal `$WORK`) -- a hard cross-repo *and* cross-account dependency,
since this build runs as the `build` service account, which has no read access into
that owner-only (`0700`) directory tree at all. Repointed at this repo's own Qt6
project (2026-08-16): TaccVisBuildSystem should never need to reach outside its own
tree.

### Both steps via `build.sh`

```bash
bash build.sh        # auto-detects system
SYSTEM=ls6 bash build.sh
```

---

## Known Quirks and Workarounds

**cmake double-staging.** `build_visit`'s parallel build step (`build_libraries_parallel`)
`cd`s to `$START_DIR` (= `build/{system}/`) before building cmake, so it looks for
`cmake-3.26.6.tar.gz` there, not in `third_party/`.  `setup_deps.sh` symlinks the tarball
into `build/{system}/` to satisfy this check without duplicating the file.

**cmake version pinned — currently 3.26.6, history below.** build_visit's own
default (3.31.8) triggers a Threads::Threads scope-promotion error configuring
VisIt's bundled Qt. First pinned down to 3.24.4 (2026-08-15) to dodge that —
but VisIt 3.5.0's own top-level `CMakeLists.txt` requires cmake ≥ 3.26, so
3.24.4 failed immediately at the first `cmake ..` invocation ("CMake 3.26 or
higher is required"), hit live 2026-08-16 on stampede3. Bumped to 3.26.6
(2026-08-16, from Kitware releases, not the VisIt third-party URL): the
latest 3.26.x patch release, closest to the known-working 3.24.4 while still
meeting VisIt's own floor — best available guess that it also avoids the
Threads::Threads bug, **unconfirmed against an actual full build** as of
this writing.

**bv_cmake.sh checksum stale for whichever CMAKE_VERSION is pinned above.**
`bv_cmake.sh`'s `CMAKE_SHA256_CHECKSUM` is an unconditional `export` matching
only its own built-in default `CMAKE_VERSION` (3.31.8) — it isn't derived
from `CMAKE_VERSION`, so any override guarantees a checksum failure
("sha256sum failed") even though the downloaded tarball is perfectly
correct. Hit live 2026-08-16 on stampede3 with the 3.24.4 pin. `visit.bld`
patches the constant to match whichever version is actually pinned —
currently 3.26.6's real checksum
(`070b9a2422e666d2c1437e2dab239a236e8a63622d0a8d0ffe9e389613d2b76a`,
independently verified against Kitware's own release asset — the same
URL `fetch-third-party.sh` uses) — right alongside the bootstrap-flags-typo
patch below.

**bv_cmake.sh bootstrap-flags typo.** VisIt 3.5.0's `bv_cmake.sh` has a missing `-D` in
`CMAKE_BOOTSTRAP_FLAGS`, causing cmake's `./bootstrap` to fail with "source directory
CMake_HAVE_CXX_UNIQUE_PTR=1 does not exist".  `visit.bld` patches this idempotently.

**WindowMetrics.C xcb guards.** VisIt 3.5.0 calls `QNativeInterface::QX11Application`
in three places without `#if QT_CONFIG(xcb)` guards and without including
`<QtGui/qguiapplication_platform.h>`.  Both fixes are applied to `build/{system}/src/`
and `build/{system}/visit/src/`.  A fallback copies the patched src/ version to visit/
if exact text-matching fails (whitespace differences from rsync can break the Python patch).

**Frontera — no deps tree, except a narrow `LD_LIBRARY_PATH`.**  All required
-devel headers are installed on the base Frontera image except the xcb-util family
and `libxkbcommon-x11-devel` (see `setup_deps.sh`).  `C_INCLUDE_PATH`/`CPLUS_INCLUDE_PATH`
are never set — pointing either at a local tree breaks GCC 13.2's `#include_next
<stdlib.h>` chain.  `LD_LIBRARY_PATH` *is* set, but narrowly, to just
`sources/frontera/deps/usr/lib64`: without it, linking `libQt6XcbQpa.so` fails with
"cannot find -lxkbcommon-x11" (`PKG_CONFIG_PATH`/`CMAKE_PREFIX_PATH` are enough for
pkg-config feature *detection* but not for ld's link-time search path). This is safe
specifically because that directory holds only the xcb-util/xkbcommon-x11 extraction —
no compiler runtime libs — so it can't shadow GCC 13.2's `libstdc++.so.6` the way a
broader deps tree would.

**Frontera — reuses this repo's own Qt6 instead of building its own.**  `visit.bld` sets
`EXTERNAL_QT_DIR=$TREE/../Qt6/build/frontera/qt6` (this repo's own `Qt6/frontera/qt6.bld`
output, its own top-level project within TaccVisBuildSystem) and patches `bv_qt.sh`
(five function bodies: `bv_qt_is_installed`, `bv_qt_ensure`, the `QT_VERSION` default,
`bv_qt_host_profile`, `bv_qt_initialize_vars`) so build_visit treats that Qt 6.8.3 as
already built rather than trying to build its own (VisIt 3.5.0 defaults to Qt 6.4.2).
The patch is idempotent — it checks for `EXTERNAL_QT_DIR` already present in `bv_qt.sh`
and skips if so — so it survives repeat runs and re-applies itself if
`build/frontera/src/` is ever wiped and re-populated by `setup_deps.sh`.
**Consequence:** Frontera's VisIt build cannot succeed until this repo's own Qt6 has
been built for frontera (`Qt6/build.sh` or `build.sh qt6` at the repo root), and stays
broken if that qt6 install moves or is rebuilt elsewhere.

Previously pointed outside this repo entirely, at a separate, older project
(`/work2/.../PV-superbuild/TaccParaviewBuildSystem/build/frontera/qt6`, in `gda`'s own
personal `$WORK`) — a hard cross-repo *and* cross-account dependency, since this build
runs as the `build` service account, which has no read access into that owner-only
(`0700`) directory tree at all (hit live 2026-08-16: the file genuinely existed, but
`build` got `EACCES` traversing into it, indistinguishable from "missing" to a plain
`[[ -f ... ]]` test). Repointed at this repo's own Qt6 project per the repo owner
(2026-08-16): TaccVisBuildSystem should never reach outside its own tree for this.

ls6/stampede3/vista are unaffected — they let `build_visit`
build its own bundled Qt 6.4.2 in-tree, which is also why only those three systems
need the CPack `xcbglintegrations` workaround below (Frontera's external Qt already
has real plugins there).

**ls6/stampede3/vista — CPack xcbglintegrations stub.**  `build_visit`'s own Qt 6.4.2
build doesn't produce a `plugins/xcbglintegrations/` directory, but VisIt's CPack step
unconditionally tries to install from it and fails if it's missing. `visit.bld`
pre-creates an empty `.../third_party/qt/6.4.2/{arch}/plugins/xcbglintegrations/`
before invoking `build_visit` to satisfy the packaging step. Not needed on Frontera
(see above — its external Qt has genuine plugins there already).

**Lonestar6 — Intel bundled Python.**  `intel/19.1.1` may put an older-Cython intelpython
directory on PATH, which meson's compiler detection picks up instead of build_visit's own
Python.  `visit.bld` strips any `intelpython` directory from PATH.

**Stampede3 — Intel bundled Python.**  `intel/24.0` puts its bundled Python at
`/scratch/projects/compilers/intel24.0/oneapi/intelpython/python3.9/bin`.  `visit.bld`
removes this specific path before building.

**All systems — cmake in third_party vs START_DIR.**  See "cmake double-staging" above.

**All systems — shared sources flock.**  `setup_deps.sh` holds a `flock` on
`sources/.shared-sources.lock` while cloning visit and downloading tarballs, so
running setup_deps.sh concurrently on multiple systems is safe.

---

## Modules Loaded per System

| System    | Modules |
|----------|---------|
| Frontera | `gcc/13.2.0 impi/21.9.0` |
| ls6      | `intel/19.1.1 impi/19.0.9 python3/3.9.7` |
| Stampede3 | `intel/24.0 impi/21.11 python/3.9.18` |
| Vista    | `ucc/1.7.0 ucx/1.20.0 xalt/3.1 gcc/13.2.0 openmpi/5.0.5` |

## VISITARCH per System

| System    | PYTHON_BIN_ARCH |
|----------|----------------|
| Frontera | `linux-x86_64_gcc-13.2` |
| ls6      | `linux-x86_64_gcc-9.4` |
| Stampede3 | `linux-x86_64_gcc-13.2` |
| Vista    | `linux-aarch64_gcc-13.2` |
