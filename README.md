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
│       ├── cmake-3.24.4.tar.gz  symlink (build_visit parallel step looks here)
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

### Both steps via `build.sh`

```bash
bash build.sh        # auto-detects system
SYSTEM=ls6 bash build.sh
```

---

## Known Quirks and Workarounds

**cmake double-staging.** `build_visit`'s parallel build step (`build_libraries_parallel`)
`cd`s to `$START_DIR` (= `build/{system}/`) before building cmake, so it looks for
`cmake-3.24.4.tar.gz` there, not in `third_party/`.  `setup_deps.sh` symlinks the tarball
into `build/{system}/` to satisfy this check without duplicating the file.

**cmake version pinned to 3.24.4.** VisIt 3.5.0 requires cmake ≥ 3.24.  The default
build_visit selects (3.31.8) triggers a Threads::Threads scope-promotion error in Qt's
cmake build; 3.24.4 (from Kitware releases, not the VisIt third-party URL) avoids it.

**bv_cmake.sh bootstrap-flags typo.** VisIt 3.5.0's `bv_cmake.sh` has a missing `-D` in
`CMAKE_BOOTSTRAP_FLAGS`, causing cmake's `./bootstrap` to fail with "source directory
CMake_HAVE_CXX_UNIQUE_PTR=1 does not exist".  `visit.bld` patches this idempotently.

**WindowMetrics.C xcb guards.** VisIt 3.5.0 calls `QNativeInterface::QX11Application`
in three places without `#if QT_CONFIG(xcb)` guards and without including
`<QtGui/qguiapplication_platform.h>`.  Both fixes are applied to `build/{system}/src/`
and `build/{system}/visit/src/`.  A fallback copies the patched src/ version to visit/
if exact text-matching fails (whitespace differences from rsync can break the Python patch).

**Frontera — no deps tree.**  All required -devel headers are installed on the base
Frontera image.  Setting `C_INCLUDE_PATH`/`CPLUS_INCLUDE_PATH` to any local tree
breaks GCC 13.2's `#include_next <stdlib.h>` chain.  Setting `LD_LIBRARY_PATH` to a
local deps tree shadows GCC 13.2's `libstdc++.so.6` with the old CentOS 7 copy.
Neither env var is set on Frontera.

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
