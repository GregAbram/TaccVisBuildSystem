# TaccParaviewBuildSystem — Debug Bootstrap

## What This Is

A self-contained build system for **ParaView 6.1** (GUI + OSMesa/MPI variants) on 4 TACC HPC clusters. Lives at `/work/01249/gda/PV-superbuild/TaccParaviewBuildSystem/` on each system (also synced to `~/Stockyard/PV-superbuild/TaccParaviewBuildSystem/` on the user's Mac via sshfs or rsync).

## Systems

| System | OS | Arch | MPI | Login hostname pattern |
|---|---|---|---|---|
| Frontera | RHEL 7 | x86_64 | Intel MPI 21.9 | `*.frontera.tacc.utexas.edu` |
| Lonestar6 | Rocky 8 | x86_64 | Intel MPI 21.12 | `*.ls6.tacc.utexas.edu` |
| Stampede3 | Rocky 8 | x86_64 | OpenMPI 5.0.8 | `*.stampede3.tacc.utexas.edu` |
| Vista | Rocky 9 | aarch64 (GH200) | OpenMPI 5.0.5 | `*.vista.tacc.utexas.edu` |

## Directory Layout

```
TaccParaviewBuildSystem/
├── build.sh              auto-detects system, calls setup_deps.sh then runs steps
├── status.sh             timestamp-based status across all systems
├── sources/              populated by setup_deps.sh (gitignored)
│   ├── paraview-superbuild/       shared git clone
│   ├── qt-everywhere-src-6.8.3/  shared Qt source (already extracted)
│   ├── frontera/deps/usr/         xcb-cursor RPM extracted
│   ├── ls6/deps/usr/              XCB/xkb RPMs + synthesized .pc files
│   ├── stampede3/deps/usr/        same as ls6
│   └── vista/deps/usr/            XCB/xkb (Rocky 9 aarch64) + ispc binary
├── build/                created at runtime (gitignored)
│   └── {system}/
│       ├── qt6/                   Qt install
│       ├── paraview-install/      ParaView GUI install
│       └── paraview-osmesa-install/ ParaView OSMesa+MPI install
├── frontera/
│   ├── frontera.env, setup_deps.sh, qt6.bld
│   ├── paraview/pv.bld
│   └── paraview-osmesa/pvo.bld
├── ls6/          (same structure)
├── stampede3/    (same structure)
└── vista/        (same structure + patch-ispc-aarch64.py)
```

## Build Sequence

```bash
# From login node (internet access):
sh build.sh          # auto-detects system
# = setup_deps.sh → qt6.bld → paraview/pv.bld → paraview-osmesa/pvo.bld
```

Clean rebuild of one system: `rm -rf build/{system} && sh build.sh`

## Path Conventions in Scripts

All scripts are HERE-relative using `${BASH_SOURCE[0]}`. Key variables:

```bash
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(realpath "$(cd "$HERE/.." && pwd)")"    # qt6.bld (one level up)
TREE="$(realpath "$(cd "$HERE/../.." && pwd)")" # pv.bld/pvo.bld (two levels up)
SOURCES="$TREE/sources"
BUILD="$TREE/build/$SYSTEM"
```

`realpath` is used throughout to resolve the `/work`→`/work2` Lustre symlink that otherwise makes CMake abort with "contains symlinks".

## Known Issues and Workarounds

**All systems — SameFileError:** `/work` and `/work2` are the same Lustre inode. `fixup_bundle.unix.py` raises `shutil.SameFileError` when copying between them. Fix: all `.bld` scripts inject a `sitecustomize.py` via `PYTHONPATH=/tmp/py-fixup` that monkey-patches `shutil.copyfile` to swallow `SameFileError`.

**All systems — nproc:** superbuild uses `nproc` to size parallel jobs; uncapped it OOMs compute nodes. All systems except Frontera install a `/tmp/nproc-wrapper/nproc` shim capping at 32.

**All systems — stack-protector/PIE flags:** every `qt6.bld`/`pv.bld`/`pvo.bld` passes `-fno-stack-protector` (C/CXX) plus `-lssp -no-pie` (exe/shared/module linker flags), forwarded into every superbuild sub-project. Root error not preserved in logs; shape of the fix matches the standard workaround for PIE/`__stack_chk_fail` relocation errors from mismatched toolchain hardening defaults. `vista/qt6.bld` is the one file that omits `-lssp -no-pie`, keeping only `-fno-stack-protector` — unconfirmed whether intentional.

**ls6 — patchelf segfault:** patchelf (any version including 0.18) exits 139 (SIGSEGV) on large ELFs (`pvserver`, `pvdataserver`, `pvpython`) on ls6 compute nodes. Fix: the top-level `../tools/setup_deps.sh` (promoted out of here 2026-08-04 — cross-project need, not Paraview-specific) installs a wrapper at `../tools/build/ls6/bin/patchelf` that catches exit 139 and falls back to `chrpath -r`; `pv.bld` just points `PATH` at it before running the superbuild.

**ls6 OSMesa — ldconfig/find stderr:** `fixup_bundle.unix.py` aborts on any stderr from `ldconfig` or `find`. On ls6 these always emit Dell srvadmin warnings / MPI symlink loop messages. Fix: `pvo.bld` installs `/tmp/fixup-wrapper/` shims for both that filter those specific lines.

**Frontera — VCU mirror SSL:** `curl` fails with error 51 (cert CN mismatch) on `ftp.vcu.edu`. Fix: `setup_deps.sh` uses `curl -k`.

**Frontera — adios2 disabled:** system OpenSSL too old. Both `pv.bld` and `pvo.bld` pass `-DENABLE_adios2=OFF`.

**Frontera — cmake version:** Qt 6.8.3 configure requires cmake < 3.29; `qt6.bld` reloads `cmake/3.24.2` after sourcing `frontera.env` (which loads 3.29.5).

**vista — aarch64 superbuild patches:** `paraview-superbuild` doesn't natively support aarch64 ispc/ospray. `patch-ispc-aarch64.py` patches 5 locations in the superbuild source (idempotent). Called from `pv.bld` and `pvo.bld` before cmake.

**vista — OIDN disabled:** OpenImageDenoise uses x86 cpuid intrinsics; `-DENABLE_openimagedenoise=OFF` in both vista build scripts.

**vista — OptiX SDK:** Cannot be auto-downloaded (requires NVIDIA developer account). Must be manually installed to `sources/vista/NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64/`.

**Rocky 8/9 — xcb-util-cursor not in base repos:** Fetched from EPEL 8 for ls6/stampede3. On Rocky 9 (vista) it IS in AppStream. All RPM downloads use directory scraping (`curl` + `grep` on the mirror listing) rather than hardcoded version strings, to survive package updates.

**Lustre mkdir latency:** `mkdir -p` for `sources/{system}/deps` sometimes returns 0 but the directory isn't immediately visible to a subsequent `cd`. Fix: `mkdir -p` is placed immediately before every `cd` in all `setup_deps.sh` files.

**Shared source locking:** `setup_deps.sh` on all 4 systems shares `sources/paraview-superbuild/` and `sources/qt-everywhere-src-6.8.3/`. If run concurrently, the shared-source download block is protected by `flock -x -w 7200` on `sources/.shared-sources.lock`.

## Modules Loaded per System

**Frontera:** `gcc/13.2.0 cmake/3.29.5 impi/21.9.0` (qt6.bld overrides to `cmake/3.24.2`)

**ls6:** `intel/24.1 cmake/3.31.5 impi/21.12 python/3.12.11` with `CC=gcc CXX=g++` (gcc 13.2.0 via intel/24.1; oneAPI paths stripped -- see `ls6/ls6.env`; was `gcc/13.2.0 ...` until 2026-11-09)

**Stampede3:** `intel/24.0 cmake/3.31.9 impi/21.11 python/3.12.11` with `CC=gcc CXX=g++` (gcc 13.2.0 via intel/24.0; oneAPI paths stripped -- see `stampede3/stampede3.env`)

**Vista:** `ucc/1.7.0 cmake/3.31.5 ucx/1.20.0 xalt/3.1 gcc/15.1.0 nvpl/26.1 gcc/13.2.0 cuda openmpi/5.0.5`

## Status Check

Run `bash status.sh` from anywhere (including Mac over sshfs). Shows per-system, per-target status based on sentinel file timestamps and log file age:
- ✓ DONE — install sentinel present
- ⟳ RUNNING? — log < 12h old, no sentinel
- ✗ FAILED — log ≥ 12h old, no sentinel
- · CONFIGURED — CMakeCache.txt present, no log yet
- (blank) — not started
