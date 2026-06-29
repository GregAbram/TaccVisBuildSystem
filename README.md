# TaccParaviewBuildSystem

Self-contained build system for **ParaView 6.1** (GUI + OSMesa/MPI variants) on four TACC HPC clusters: Frontera, Lonestar6, Stampede3, and Vista. All scripts are HERE-relative and can be run from any path; no hardcoded absolute paths appear in any script.

---

## Directory Structure

```
TaccParaviewBuildSystem/
│
├── build.sh              top-level dispatcher — detects system, runs steps in order
├── status.sh             status report across all systems and build targets
│
├── sources/              populated by setup_deps.sh before any build
│   ├── paraview-superbuild/          ParaView superbuild git clone (shared)
│   ├── qt-everywhere-src-6.8.3/     Qt 6.8.3 source tarball (shared)
│   ├── frontera/
│   │   └── deps/usr/                xcb-cursor library (extracted from RPM)
│   ├── ls6/
│   │   ├── deps/usr/                XCB/xkb libraries (extracted from RPMs)
│   │   └── tools/bin/               patchelf 0.18.0, chrpath 0.16
│   ├── stampede3/
│   │   └── deps/usr/                XCB/xkb libraries (extracted from RPMs)
│   └── vista/
│       ├── deps/usr/                XCB/xkb libraries (extracted from RPMs)
│       ├── deps/ispc-v1.21.0-linux.aarch64/   ISPC compiler binary
│       └── NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64/  OptiX SDK (manual install)
│
├── build/                created automatically when build.sh runs on each system
│   ├── frontera/
│   │   ├── qt6-build/               Qt cmake build directory
│   │   ├── qt6/                     Qt 6.8.3 install
│   │   ├── paraview/paraview-build/ ParaView superbuild cmake build directory
│   │   ├── paraview-install/        ParaView GUI install
│   │   ├── paraview-osmesa/paraview-build/
│   │   └── paraview-osmesa-install/ ParaView OSMesa install
│   ├── ls6/              (same layout)
│   ├── stampede3/        (same layout)
│   └── vista/            (build dirs named paraview_build / paraview-osmesa_build)
│
├── frontera/
│   ├── frontera.env      module + compiler setup (sourced by all build scripts)
│   ├── setup_deps.sh     fetch xcb-cursor RPM, clone pvsrc, download Qt source
│   ├── qt6.bld           configure + build Qt 6.8.3
│   ├── paraview/
│   │   └── pv.bld        configure + build ParaView GUI (no MPI)
│   └── paraview-osmesa/
│       └── pvo.bld       configure + build ParaView OSMesa + MPI
│
├── ls6/
│   ├── ls6.env
│   ├── setup_deps.sh     fetch XCB RPMs, build patchelf 0.18, fetch chrpath, clone pvsrc, Qt src
│   ├── get-tools.sh      standalone patchelf + chrpath fetcher (subset of setup_deps.sh)
│   ├── qt6.bld
│   ├── paraview/
│   │   └── pv.bld        includes patchelf→chrpath fallback wrapper installation
│   └── paraview-osmesa/
│       └── pvo.bld       includes ldconfig + find stderr wrappers
│
├── stampede3/
│   ├── stampede3.env
│   ├── setup_deps.sh     same RPM set as ls6 (both Rocky 8 x86_64)
│   ├── qt6.bld
│   ├── paraview/
│   │   └── pv.bld
│   └── paraview-osmesa/
│       └── pvo.bld
│
└── vista/
    ├── vista.env
    ├── setup_deps.sh     fetch Rocky 9 aarch64 XCB RPMs, ispc binary; warn about OptiX
    ├── patch-ispc-aarch64.py  idempotent patch to paraview-superbuild source for aarch64
    ├── qt6.bld
    ├── paraview/
    │   └── pv.bld        CUDA + OptiX + OSPRay 2.12.0 + aarch64 ispc
    └── paraview-osmesa/
        └── pvo.bld       same raytracing stack, OSMesa + MPI variant
```

---

## System Descriptions

| System | OS | Arch | MPI | Notes |
|---|---|---|---|---|
| Frontera | RHEL 7 | x86_64 | Intel MPI 21.9 | adios2 disabled (SSL too old); cmake/3.24.2 required for Qt |
| Lonestar6 | Rocky 8 | x86_64 | Intel MPI 21.12 | patchelf segfaults on large ELFs; chrpath wrapper applied |
| Stampede3 | Rocky 8 | x86_64 | OpenMPI 5.0.8 | Same RPM set as ls6 |
| Vista | Rocky 9 | aarch64 (GH200) | OpenMPI 5.0.5 | CUDA, OptiX 9.1, OSPRay 2.12.0, OIDN disabled (x86 cpuid intrinsic) |

---

## RPMs Extracted via `rpm2cpio`

These RPMs are downloaded and extracted into `sources/{system}/deps/` — they are never installed into the system. After extraction, absolute `/usr` paths in any `.pc` files are rewritten to the extraction prefix.

Several `.pc` files are not shipped by any RPM and are synthesized by `setup_deps.sh`: `xkbcommon-x11.pc` (all x86 systems), `xcb-cursor.pc`, `xcb-renderutil.pc`, `xcb-image.pc` (ls6 and stampede3).

### Frontera — EPEL 7 via VCU mirror

| RPM | Provides |
|---|---|
| `xcb-util-cursor-0.1.2-2.el7.x86_64.rpm` | `libxcb-cursor.so.0` |

Source: `https://ftp.vcu.edu/pub/gnu_linux/epel/7Server/x86_64/Packages/x/`

### ls6 and stampede3 — Rocky 8 x86_64

Both systems run Rocky 8 x86_64 and use identical RPM sets. Versions are resolved dynamically by scraping the Rocky mirror directory listings.

**BaseOS:**
`libxcb`, `libX11-xcb`

**AppStream:**
`libxcb-devel`, `libxkbcommon`, `libxkbcommon-devel`, `libxkbcommon-x11`,
`xcb-util`, `xcb-util-image`, `xcb-util-keysyms`, `xcb-util-renderutil`, `xcb-util-wm`

**EPEL 8** (`https://dl.fedoraproject.org/pub/epel/8/Everything/x86_64/Packages/x/`):
`xcb-util-cursor`, `xcb-util-cursor-devel`
(xcb-util-cursor is not in Rocky 8's own repos.)

**PowerTools / CRB** (tried in order, first non-404 wins):
`xcb-util-devel`, `xcb-util-image-devel`, `xcb-util-keysyms-devel`,
`xcb-util-renderutil-devel`, `xcb-util-wm-devel`, `libxkbcommon-x11-devel`

**ls6 tools only — BaseOS:**
`chrpath-0.16-7.el8.x86_64.rpm`

### vista — Rocky 9 aarch64

Exact versions are pinned (Rocky 9 package set is stable; dynamic scraping was not needed).

**AppStream** (`https://dl.rockylinux.org/pub/rocky/9/AppStream/aarch64/os/Packages/`):

| RPM |
|---|
| `libxcb-1.13.1-9.el9.aarch64.rpm` |
| `libxcb-devel-1.13.1-9.el9.aarch64.rpm` |
| `libX11-xcb-1.7.0-11.el9.aarch64.rpm` |
| `libxkbcommon-1.0.3-4.el9.aarch64.rpm` |
| `libxkbcommon-devel-1.0.3-4.el9.aarch64.rpm` |
| `libxkbcommon-x11-1.0.3-4.el9.aarch64.rpm` |
| `xcb-util-0.4.0-19.el9.aarch64.rpm` |
| `xcb-util-cursor-0.1.4-3.el9.aarch64.rpm` |
| `xcb-util-cursor-devel-0.1.4-3.el9.aarch64.rpm` |
| `xcb-util-image-0.4.0-19.el9.0.1.aarch64.rpm` |
| `xcb-util-image-devel-0.4.0-19.el9.0.1.aarch64.rpm` |
| `xcb-util-keysyms-0.4.0-17.el9.aarch64.rpm` |
| `xcb-util-renderutil-0.3.9-20.el9.0.1.aarch64.rpm` |
| `xcb-util-renderutil-devel-0.3.9-20.el9.0.1.aarch64.rpm` |
| `xcb-util-wm-0.4.1-22.el9.aarch64.rpm` |

**CRB** (`https://dl.rockylinux.org/pub/rocky/9/CRB/aarch64/os/Packages/`):

| RPM |
|---|
| `xcb-util-devel-0.4.0-19.el9.aarch64.rpm` |
| `xcb-util-keysyms-devel-0.4.0-17.el9.aarch64.rpm` |
| `xcb-util-wm-devel-0.4.1-22.el9.aarch64.rpm` |
| `libxkbcommon-x11-devel-1.0.3-4.el9.aarch64.rpm` |

---

## Sources Explicitly Downloaded (non-RPM)

### Shared (all systems, downloaded once into `sources/`)

| Source | URL |
|---|---|
| Qt 6.8.3 source tarball | `https://download.qt.io/archive/qt/6.8/6.8.3/single/qt-everywhere-src-6.8.3.tar.xz` |
| ParaView superbuild | `https://gitlab.kitware.com/paraview/paraview-superbuild.git` (depth 1 + submodules) |

### ls6 — built from source into `sources/ls6/tools/`

| Source | URL | Why |
|---|---|---|
| patchelf 0.18.0 | `https://github.com/NixOS/patchelf/releases/download/0.18.0/patchelf-0.18.0.tar.bz2` | patchelf ≤ 0.17 (incl. EPEL8's 0.12) segfaults on large ELFs on ls6 |

### vista — into `sources/vista/deps/`

| Source | URL |
|---|---|
| ispc 1.21.0 aarch64 | `https://github.com/ispc/ispc/releases/download/v1.21.0/ispc-v1.21.0-linux.aarch64.tar.gz` |

### vista — manual install required

| Source | Where to get |
|---|---|
| NVIDIA OptiX SDK 9.1.0 (linux64-aarch64) | https://developer.nvidia.com/designworks/optix/downloads/legacy (requires NVIDIA account) |

Install it with:
```bash
bash NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64.sh --skip-license \
     --prefix=<TPBS>/sources/vista/NVIDIA-OptiX-SDK-9.1.0-linux64-aarch64
```

---

## Sequence of Operations

Run all steps from a **login node** (internet access). Submit the build steps as batch jobs.

### Step 1 — `setup_deps.sh` (login node, once per system)

```bash
cd TaccParaviewBuildSystem/{system}
bash setup_deps.sh
```

Downloads and extracts RPMs into `sources/{system}/deps/`, builds tools, clones `paraview-superbuild`, and downloads the Qt source (shared steps are skipped if already present). Use `--skip-qt` or `--skip-pvsrc` if those shared sources are already set up from another system's run.

### Step 2 — `qt6.bld` (batch job)

```bash
bash qt6.bld 2>&1 | tee qt6.out
```

Configures and builds Qt 6.8.3 from `sources/qt-everywhere-src-6.8.3/` into `build/{system}/qt6/`.

### Step 3 — `paraview/pv.bld` (batch job, after qt6)

```bash
bash paraview/pv.bld 2>&1 | tee bld.out
```

Runs the ParaView superbuild (GUI variant, no MPI) from `sources/paraview-superbuild/`. Installs into `build/{system}/paraview-install/`. Logs cmake configure to `cfg.out` and make to `mk.out` inside the build directory.

### Step 4 — `paraview-osmesa/pvo.bld` (batch job, after qt6; independent of step 3)

```bash
bash paraview-osmesa/pvo.bld 2>&1 | tee bld.out
```

Runs the ParaView superbuild (OSMesa + MPI, no Qt GUI) into `build/{system}/paraview-osmesa-install/`.

### All steps via `build.sh` (from root)

```bash
bash build.sh [qt6|paraview|paraview-osmesa|all]
```

Auto-detects system from hostname. Runs selected step(s) in order, logging each to `build/{system}/logs/`.

### Check status (from anywhere, including Mac via sshfs)

```bash
bash status.sh
```

Reports each target as DONE / RUNNING? / FAILED / CONFIGURED / not started, based on sentinel file timestamps and build log ages.

---

## Known Quirks and Workarounds

**Frontera — adios2 disabled.** Frontera's system OpenSSL is too old for adios2's dependencies. Both `pv.bld` and `pvo.bld` omit `-DENABLE_adios2`.

**Frontera — cmake version.** Qt 6.8.3 configure requires cmake ≤ 3.28 on Frontera; `qt6.bld` re-loads `cmake/3.24.2` after sourcing `frontera.env` (which loads 3.29.5 for ParaView).

**ls6 — patchelf segfault.** Both patchelf 0.12 (EPEL8) and 0.18.0 segfault with `SIGSEGV` (exit 139) when doing `--set-rpath` on large ELF executables (`pvdataserver`, `pvpython`, `pvserver`) on ls6 compute nodes. `pv.bld` installs a wrapper script at `sources/ls6/tools/bin/patchelf` on first run: on exit 139 from `patchelf.real` it falls back to `chrpath -r`, which can shrink/replace rpaths without crashing.

**ls6 OSMesa — ldconfig/find stderr.** `fixup_bundle.unix.py` aborts if `ldconfig` or `find` emit anything on stderr. On ls6, `ldconfig` always emits Dell srvadmin warnings and `find` hits an MPI symlink loop. `pvo.bld` installs `/tmp` wrapper scripts for both that filter those specific lines before `fixup_bundle` sees them.

**ls6 / stampede3 / vista — nproc.** The superbuild uses `nproc` to size parallel subjobs, which can spin up thousands of processes and OOM a compute node. All three systems cap `nproc` to 32 via a `/tmp/nproc-wrapper/nproc` shim prepended to PATH.

**All systems — SameFileError.** On TACC's Lustre filesystem, `/work` and `/work2` are symlinks to the same inode. `fixup_bundle.unix.py` raises `shutil.SameFileError` when it tries to copy a library to what it thinks is a different path. All build scripts inject a `sitecustomize.py` via `PYTHONPATH=/tmp/py-fixup` that silently swallows `SameFileError` in `shutil.copyfile`.

**vista — ispc aarch64 / ospray patches.** The paraview-superbuild source does not natively support the aarch64 ispc binary or ospray without OIDN on aarch64. `patch-ispc-aarch64.py` patches five locations in the superbuild source (idempotent; safe to re-run) before each cmake configure call.

---

## Root Shell File Signatures

### `build.sh`

```
Usage: [SYSTEM=<name>] bash build.sh [qt6|paraview|paraview-osmesa|all]

Arguments:
  qt6                 build Qt 6.8.3 only
  paraview            build ParaView GUI only (requires qt6 done)
  paraview-osmesa     build ParaView OSMesa/MPI only (requires qt6 done)
  all                 run qt6 → paraview → paraview-osmesa in sequence  (default)

Environment:
  SYSTEM              override hostname-based system detection
                      values: frontera | ls6 | stampede3 | vista

Logs: build/{system}/logs/{qt6,paraview,pvo}.log
```

### `status.sh`

```
Usage: bash status.sh

Output: per-system, per-target table showing:
  ✓ DONE        — install sentinel file exists (timestamp shown)
  ⟳ RUNNING?   — build log < 12 hours old, no sentinel yet
  ✗ FAILED      — build log ≥ 12 hours old, no sentinel
  · CONFIGURED  — CMakeCache.txt present, no build log yet
    not started — no build directory

Sources readiness is also checked per system (deps, tools, pvsrc, qtsrc).
```

### `{system}/setup_deps.sh`

```
Usage: bash setup_deps.sh [--skip-qt] [--skip-pvsrc]

Options:
  --skip-qt      skip downloading qt-everywhere-src-6.8.3 (already present)
  --skip-pvsrc   skip cloning paraview-superbuild (already present)

Outputs (into sources/{system}/):
  deps/usr/      extracted RPM tree with patched .pc files
  tools/bin/     patchelf + chrpath  (ls6 only)
  deps/ispc-*/   ispc binary         (vista only)

Shared outputs (into sources/, created once):
  paraview-superbuild/
  qt-everywhere-src-6.8.3/

Must be run from a LOGIN NODE (internet access required).
```

### `{system}/qt6.bld`

```
Usage: bash qt6.bld [2>&1 | tee qt6.out]

Sources:  sources/qt-everywhere-src-6.8.3/
          sources/{system}/deps/usr/
Output:   build/{system}/qt6/
Build dir: build/{system}/qt6-build/   (frontera)
           build/{system}/qt6.build-dir/ (ls6)
           build/{system}/qt-build/    (stampede3, vista)
```

### `{system}/paraview/pv.bld`

```
Usage: bash pv.bld [2>&1 | tee bld.out]

Sources:  sources/paraview-superbuild/
          sources/{system}/deps/usr/
          build/{system}/qt6/            (Qt install, must exist)
Output:   build/{system}/paraview-install/
Build dir: build/{system}/paraview/paraview-build/
           build/{system}/paraview/paraview_build/  (vista)
Logs:     cfg.out, mk.out  (inside build dir)

Variant:  GUI, no MPI
          CUDA + OptiX + OSPRay 2.12.0  (vista only)
          adios2 disabled                (frontera only)
```

### `{system}/paraview-osmesa/pvo.bld`

```
Usage: bash pvo.bld [2>&1 | tee bld.out]

Sources:  sources/paraview-superbuild/
          sources/{system}/deps/usr/
Output:   build/{system}/paraview-osmesa-install/
Build dir: build/{system}/paraview-osmesa/paraview-build/
           build/{system}/paraview-osmesa/paraview-osmesa_build/  (vista)
Logs:     mk.out  (inside build dir)

Variant:  OSMesa, MPI (USE_SYSTEM_mpi=ON), no Qt GUI
          CUDA + OptiX + OSPRay 2.12.0  (vista only)
          adios2 disabled                (frontera only)
```
