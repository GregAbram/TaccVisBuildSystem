# TaccVisBuildSystem

Consolidated build + RPM-packaging system for TACC's visualization software —
Qt6, ParaView, VisIt, and VTK — across four HPC clusters: Frontera, Lonestar6
(ls6), Stampede3, and Vista. Plain git repo, no submodules (severed
2026-07-07 — see `SESSION-HANDOFF.md`'s "Submodules severed" section for why
and how, including how to still reach each app's pre-severing history).
`Paraview/`, `Qt6/`, `Visit/`, `VTK/` are ordinary tracked directories, each
with its own detailed docs (`README.md`, and `NOTES.md`/`RPM-PACKAGING-NOTES.md`
where present) — this file is the entry point and cross-project picture, not
a replacement for those.

```
TaccVisBuildSystem/
├── build.sh          top-level dispatcher — detects system, builds the requested app
├── build.slurm        SLURM batch script — build.sh all, 24h walltime
├── submit_build.sh    sbatch wrapper — fills in system-tagged log filenames
├── status.sh          top-level status dispatcher (see caveat below)
├── stage.sh            ad hoc "source and run" install tree — NOT part of the RPM pipeline
├── stage-rpm.sh        RPM pipeline step 1 — tarball + spec per app, per project
├── copyout.sh          RPM pipeline step 2 — stage tarball+spec+build-vis-rpms.sh into the real RPM tree
├── package.sh          local rpmbuild sanity check (consumes stage-rpm.sh's output directly)
├── build-vis-rpms.sh   runs the real `rpmbuild -bb`, meant to live in the RPM tree's SPECS/
├── Qt6/                Qt6 build scripts, promoted/shared by Paraview and VTK
├── Paraview/           ParaView build scripts
├── Visit/               VisIt build scripts
├── VTK/                standalone VTK build scripts
├── tools/              patchelf (+ chrpath on ls6), promoted/shared by every
│                        project's prep_for_rpm.sh and by Paraview's own build
└── testing/            smoke-test apps for confirming built/installed packages
                         actually work — see testing/qt6-vtk
```

**Note — this repo can be cloned onto a host's own local filesystem** rather
than shared Lustre (`/work`), for I/O efficiency and to avoid hammering a
parallel filesystem with a large from-scratch build. If a system is set up
that way, its clone is independent — a push from one system's clone doesn't
appear on another until you `git pull` there too, so "run X" generally means
"run X on each system's own clone," not once.

---

## What this does

Two phases, in sequence, per system:

1. **Build** (`build.sh`) — for each of Qt6, ParaView (GUI + OSMesa/MPI
   variants), VisIt, and VTK (GUI + OSMesa/MPI variants): fetch/patch sources
   (`setup_deps.sh`), configure + compile (`*.bld` scripts), install into
   `<Project>/build/<system>/`. Qt6 is built once and promoted — ParaView and
   VTK both point at it (`QT6DIR`) instead of building their own private
   copies.
2. **Package** (`stage-rpm.sh` → `copyout.sh` → `build-vis-rpms.sh`/`package.sh`)
   — turn each completed build into a real installable RPM: tar the install
   tree with RPATHs fixed up for relocatability, pair it with a spec file
   that declares the target system's real package dependencies, and hand
   both to `rpmbuild`.

Nothing here is generic — every script is tuned to one specific
system/compiler/MPI/OS combination, because (as the rest of this doc covers)
none of the four systems agree with each other on much beyond "Linux."

---

## Usage — building

```bash
bash build.sh              # build everything for the detected system
bash build.sh paraview     # build only ParaView (qt6 + paraview + paraview-osmesa)
bash build.sh visit        # build only VisIt
bash build.sh vtk          # build only VTK
SYSTEM=ls6 bash build.sh   # override hostname-based system detection
bash build.sh all -c       # wipe build/$SYSTEM and sources/$SYSTEM, rebuild from scratch
```

`build.sh` delegates to each project's own `build.sh` — see `Paraview/README.md`,
`Visit/README.md`, `VTK/NOTES.md` for what actually runs underneath
(per-system `setup_deps.sh`, then the relevant `.bld` scripts).
`setup_deps.sh` steps need a **login node with internet access**; the
`*.bld` compile steps are long-running and belong on a compute node.

### Running on a compute node via SLURM

This process is resource-intensive — particularly in I/O, disk space, and
the number of processes it may spawn (the superbuild's own parallelism,
`rpmbuild`, `patchelf`/`chrpath`, etc.) — and the build system makes no
attempt to bound any of that itself. Where the builds actually run matters
more than it might seem:

- **Prefer a local filesystem**, and an NFS-mounted filesystem next, over
  relying on a parallel filesystem (Lustre/`/work`) at all — see the
  local-clone note near the top of this doc. A parallel filesystem can
  handle it, but heavy small-file I/O across a large from-scratch build is
  exactly its weak point.
- **Login nodes are unsuitable regardless of filesystem choice** — since
  the process count this can spawn isn't capped anywhere in the build
  system itself, running it on a shared login node risks starving every
  other user on that node.
- **On TACC systems specifically, use a staff or build node if you have
  the required access** — that's the intended venue, ahead of either a
  login node or a SLURM compute-node allocation.

Only fall back to a SLURM compute-node job (below) when none of the above
is available to you.

`build.sh` typically takes hours — submit it as a batch job:

```bash
bash submit_build.sh -p <queue> [-A <account>]
```

Detects the system, submits `build.slurm` (24h walltime, `build.sh all`) via
`sbatch`, tagging `-o`/`-e` log filenames with the system name
(`build-<system>-<jobid>.{out,err}`) — `build.slurm`'s own `#SBATCH` directives
can't do this themselves (parsed before the job runs, can't reference
runtime variables). Queue/account aren't hardcoded since each system's SLURM
instance has its own queue names.

`build.sh`'s state tracking (`<Project>/build/$SYSTEM/<variant>.state`:
not-started / in-progress / done) makes a job safely re-submittable if it
doesn't finish inside the walltime — already-`done` variants are skipped,
and a mid-build variant resumes from `make`'s own incremental state.

Need a single app or want to skip the wrapper's filename tagging:

```bash
sbatch -p <queue> [-A <account>] build.slurm [app]
```

### Checking status — and its real limitation now

```bash
bash status.sh          # or: bash status.sh [qt6|paraview|visit|vtk]
```

Delegates to each project's own `status.sh`, which loops over all **four**
system names and tallies `done_ / total` targets (e.g. `2 / 8` for ParaView,
which has 2 variants × 4 systems). **This tally assumes every system's
`build/` directory is visible from wherever you're running it — true on
shared Lustre, false if any system's clone lives on its own local disk (see
the note above).** In that case, a project's `build/<other-system>/`
directory simply doesn't exist on this host's local filesystem, so every
system but the one you're actually on reports "not started" — not because
that build is missing, but because this host can't see it at all. If `qt6`
shows `1 / 4` identically on all four hosts' own local clones, that means
Qt6 is **fully built on all four** — each host's own single target is done,
and the other three slots are just invisible from there, not incomplete.
Read status per-host in that setup, not as a global tally, until
`status.sh` is updated to know about it.

---

## Usage — packaging into RPMs

Three steps, run per system, after that system's builds are done:

**1. `stage-rpm.sh`** — build each app's tarball + spec, no RPM tooling needed yet:

```bash
bash stage-rpm.sh [qt6|paraview|vtk|visit|all]
```

Runs each project's own `prep_for_rpm.sh` (tars the built install tree —
with RPATH cleanup, see "$ORIGIN backfill" below — into
`<Project>/rpm-tarballs/`) and copies the matching `*-tar.spec` alongside
it. Only needs that app's `build.sh` to have already finished.

**2. `copyout.sh`** — move the staged tarball+spec (and `build-vis-rpms.sh`
itself) into the real system RPM build tree:

```bash
bash copyout.sh                        # default topdir: /admin/build/admin/rpms/$SYSTEM
bash copyout.sh /some/other/topdir     # positional arg overrides it
RPMDIR=/some/other/topdir bash copyout.sh
```

Copies every `<Project>/rpm-tarballs/*.gz` into `$RPMDIR/SOURCES/`, every
`*.spec` into `$RPMDIR/SPECS/`, `chown`s all of it to `build:build`, and
drops `build-vis-rpms.sh` into `SPECS/` too. **Must be run from an ID with
write access to the RPM tree and `chown` privileges to `build:build`** —
not the same ID that ran `build.sh`/`stage-rpm.sh`.

**3. `build-vis-rpms.sh`** (from inside `SPECS/`, as the `build` user) —
runs the actual `rpmbuild -bb` against the real system RPM macros
(`_topdir`, compiler/MPI `is_*` defines) that live in `incs/` there — not
part of this repo, admin-owned, genuinely differs system to system.

```bash
bash build-vis-rpms.sh [vtk|paraview|visit|qt6|all]
RELEASE_NUM=42 bash build-vis-rpms.sh
```

Alternative to steps 2–3, for a **local sanity check only** (not for
shipping): `package.sh` consumes `stage-rpm.sh`'s output directly and runs
`rpmbuild` against this repo's own tracked `incs/<system>/*.inc` copies —
useful to catch spec errors before involving the real RPM tree at all.

**Not part of this pipeline:** `stage.sh` produces a completely separate,
non-RPM output — a plain `install/<system>/<app>/` tree plus a hand-rolled
"pseudo-module" shell script you `source` to get `PATH`/`LD_LIBRARY_PATH`
wired up, for quick direct use/testing. No tarball, no spec, no `rpmbuild`.
Don't confuse it with `stage-rpm.sh` — the names are similar on purpose
(both post-process a finished build) but the outputs don't connect.

---

## Usage — testing a built RPM without installing it

A real `rpm -i`/`yum install` needs root and writes into the site's actual
`/opt/apps` + Lmod tree — not something to do casually just to check a
package looks right. `rpm2cpio` + `local-modules.sh` gets you the same
runtime environment a real install would, without touching either:

**1. Extract the RPM's contents into a scratch directory**, without
installing it — wherever you actually run this from is all
`local-modules.sh` needs to know (`OPT_DIR=${_LM_HERE}/opt`, `_LM_HERE`
derived from the script's own location):

```bash
mkdir -p /tmp/rpmtest && cd /tmp/rpmtest
rpm2cpio /path/to/RPMS/<arch>/vtk-osmesa-9.5.0-1.<dist>.<arch>.rpm | cpio -idmv
```

`build-vis-rpms.sh` leaves the built RPMs in the standard rpmbuild layout,
`$_topdir/RPMS/<arch>/`. This produces the same `opt/apps/...` tree a real
install would put under `/opt/apps` — just rooted at `/tmp/rpmtest`
instead.

**2. Drop `local-modules.sh` into that same directory** (copy it in, or
symlink it) and source it for the app you extracted:

```bash
cp /path/to/TaccVisBuildSystem/local-modules.sh .
source local-modules.sh vtk-osmesa
```

Per its own header, `local-modules.sh` mimics exactly what the real Lmod
`.lua` modulefile would do — same `PATH`/`LD_LIBRARY_PATH`/`TACC_*_DIR`
exports — but rooted wherever it's actually sitting instead of the
hardcoded `/opt/apps` the real modulefile uses. It still issues **real**
`module load` calls for the compiler/MPI layer (`gcc/13.2.0`, `impi/...`,
etc.) — those aren't faked, since they're real site modules the extracted
tree genuinely depends on. `SYSTEM=<system>` overrides hostname
autodetection if you're testing an RPM built for a system other than the
one you're sitting on.

**3. Run the actual binaries** — `pvpython`, `visit`, `vtkpython`, etc. —
straight out of the extracted tree, now that its environment matches what
a real install would give it.

**To specifically confirm Qt6 and VTK actually link and run together**
(not just that each package's own binaries launch standalone), build
[`testing/qt6-vtk`](testing/qt6-vtk) — a small Qt6 + VTK smoke-test app (a
tumbling cone in a `QVTKOpenGLNativeWidget`). It builds identically
whether the environment came from a real `module load qt6 vtk` after an
actual RPM install, or from `local-modules.sh` against an extracted tree —
both set `QT6_DIR`/`VTK_DIR` to the same install-root value (confirmed
directly against `qt6-tar.spec`/`vtk-tar.spec`'s own modulefile
`setenv()` calls, which `local-modules.sh`'s `_lm_export_common()`
mirrors), so `cmake .. -DCMAKE_PREFIX_PATH="$QT6_DIR;$VTK_DIR"` works
either way. Confirmed working end-to-end 2026-08-19. See its own
`README.md` for build steps.

**This is also how you validate — or catch drift in — `local-modules.sh`
itself.** Its own comments flag a few values as unconfirmed against a real
extracted tree (see "Known peculiarities" below and the file's inline
`TODO`/`STALE` markers) — e.g. VisIt's per-system install-path tag on
ls6/Stampede3, and the MPI path tag used by the `-osmesa` variants and
VisIt. The ls6 VisIt `impi`/`python` pairing fixed in this doc's own
history was found exactly this way: a real `module load` attempt against
the pairing the spec/simulator both claimed was correct, and Lmod
rejecting it. If a `[[ -d "$_LM_DIR" ]]` warning fires, or a `module load`
inside `local-modules.sh` fails, that's a real, actionable signal that
either the spec's `RUNTIME_MODULES`/compiler-tag case block or
`local-modules.sh`'s own copy of it has drifted — fix both together (see
the Architecture section's note on `clean_rpaths()`-style duplication;
this is the same pattern: no single shared source of truth, so a fix has
to land in every copy by hand).

---

## System descriptions

| System | OS | Arch | MPI (Qt6/ParaView/VTK build) | Build compiler |
|---|---|---|---|---|
| Frontera | RHEL 7 | x86_64 | Intel MPI 21.9 | gcc/13.2.0 |
| Lonestar6 (ls6) | Rocky 8 | x86_64 | impi/21.12 under intel/24.1 (ParaView, from 2026-11-09) | gcc/13.2.0 (ParaView via intel/24.1's gcc backend) |
| Stampede3 | Rocky 9 (see note) | x86_64 | impi/21.11 under intel/24.0 (ParaView, from 2026-10-23; was impi/21.9 under gcc/13.2.0); OpenMPI 5.0.8 (Qt6 only, historical) | gcc/13.2.0 (ParaView/VTK via intel/24.0's gcc backend) |
| Vista | Rocky 9 | aarch64 (GH200) | OpenMPI 5.0.5 | gcc/13.2.0 |

Stampede3's actual installed RPMs are Rocky 9 (`el9_*`), despite older docs
in this repo describing it as Rocky 8 — VTK's own `stampede3/setup_deps.sh`
already uses Rocky 9 repos correctly; Paraview's predates that discovery and
hasn't been revisited (`VTK/NOTES.md` flags this explicitly).

VisIt's own build compiler differs per system and is **not** the same as
the Qt6/ParaView/VTK column above — it tracks each system's latest Intel
compiler (`intel/26.0` on Stampede3, etc.) for reasons specific to VisIt's
own Lmod compiler-family interactions; see "Lmod compiler-family conflicts"
below.

---

## Architecture — where host- and app-specific logic actually lives

This matters for maintenance: every fix in the "Known peculiarities" section
below landed in one of a small number of predictable places, because all
four projects follow the same layout convention. Knowing the convention is
what makes upgrading an app or bringing up a fifth system tractable instead
of a re-derivation from scratch.

### The per-project shape

`Qt6/`, `Paraview/`, `VTK/`, `Visit/` are each structured identically:

```
<Project>/
├── build.sh            top-level dispatcher: detects SYSTEM, runs setup_deps.sh then the .bld step(s) in order
├── status.sh             status across all four systems (see the caveat above)
├── prep_for_rpm.sh       tars the completed build + RPATH cleanup -> rpm-tarballs/
├── <app>-tar.spec        RPM spec(s) — one per built variant (e.g. vtk-tar.spec, vtk-osmesa-tar.spec)
├── sources/               shared sources (git clones, tarballs), flock-protected
├── build/<system>/        per-system build output + state files
├── rpm-tarballs/          output of prep_for_rpm.sh
└── <system>/              one subdirectory per system — this is where all system-specific
    ├── <system>.env         module loads, CC/CXX, compiler/MPI pins for this system
    ├── setup_deps.sh         system-specific dependency fetching (RPM extraction, source clones, one-off patches)
    └── <app>.bld             the actual cmake-configure + make invocation, with this system's own flags
        (or <variant>/<app>.bld for multi-variant projects — paraview/paraview-osmesa, vtk/vtk-osmesa)
```

So there are two axes, and two different mechanisms for handling them:

- **Genuinely different build logic per system** (different modules, different
  CMake flags, a patch that only one OS/arch needs) lives in that system's
  own `<Project>/<system>/` directory — a real, separate script, not a
  branch inside a shared one. This is *most* of what's in the "Known
  peculiarities" section above: ls6's patchelf wrapper, Vista's aarch64
  ispc patches, Frontera's Python3 pin, Stampede3's compiler revert.
- **The same file needing a small per-system parameter** uses a `case
  $SYSTEM`/`case $TACC_SYSTEM` block inline instead of a separate file.
  The two recurring examples: every `*-tar.spec`'s compiler/MPI definition
  block (8 spec files: `Qt6/qt6-tar.spec`, `Paraview/paraview6{,-osmesa}-tar.spec`,
  `VTK/vtk{,-osmesa}-tar.spec`, `Visit/visit-tar.spec`, plus the two
  non-`-tar` local-test specs), and `stage.sh`'s `MESA_ARCH` case block.

### System detection — one convention, no single source of truth

Every top-level and per-project script that needs to know which of the four
systems it's running on uses the identical hostname-sniffing block:

```bash
if [[ -z "${SYSTEM:-}" ]]; then
    HN=$(hostname -f 2>/dev/null || hostname)
    if   echo "$HN" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$HN" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$HN" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$HN" | grep -qi vista;     then SYSTEM=vista
    else echo "ERROR: cannot detect..."; exit 1
    fi
fi
```

**This block is copy-pasted, not shared, into 18 separate files** (`grep -rl
"grep -qi frontera" --include="*.sh" .` to find them all — includes every
project's `build.sh`/`prep_for_rpm.sh`, the top-level `build.sh`/`status.sh`/
`stage-rpm.sh`/`package.sh`/`copyout.sh`/`build-vis-rpms.sh`/
`submit_build.sh`, `local-modules.sh`, `modules/_common.sh`,
`tools/setup_deps.sh`, `VTK/survey-deps.sh`). Each project's own `status.sh`
additionally hardcodes the four-name list again in its `for SYSTEM in
frontera ls6 stampede3 vista` loop, and `stage.sh` has its own
`ALL_SYSTEMS=(frontera ls6 stampede3 vista)` array. **There is no single
place that defines "the four systems"** — adding a fifth means updating all
of these, and nothing will fail loudly if one is missed (that file just
silently never recognizes the new system's hostname and falls through to
its `SYSTEM=` override path, or errors asking for one).

### App-agnostic, cross-cutting infrastructure

A few pieces sit outside the per-project structure entirely because they're
shared by every app rather than owned by one:

- **`tools/`** — patchelf (+ chrpath fallback wrapper on ls6), built once
  and used by every project's `prep_for_rpm.sh` and by ParaView's own build.
- **`local-modules.sh`** — the RPM-testing module simulator (fakes `module
  load` for a completed-but-not-yet-installed build's own dependencies);
  has its own per-system `_LM_COMP`/`_LM_QT6_COMPILER` case blocks,
  independent of (and needing to stay in sync with) each project's real
  `.env` files.
- **`incs/`** — real per-system RPM macro includes (`_topdir`,
  compiler/MPI `is_*` defines). Gitignored, admin-owned, not this repo's to
  version — see "Repo layout notes" below.
- **`modules/`** — hand-rolled pseudo-environment-module scripts
  (`modules/<app>.sh`, sourcing shared `modules/_common.sh` for system
  detection), a different mechanism again from `stage.sh`'s generated
  pseudo-modules under `install/<system>/<app>/`.
- **`prep_for_rpm.sh`'s `clean_rpaths()` function is duplicated, not
  shared**, near-verbatim across all four projects' `prep_for_rpm.sh`
  (Qt6's own comment says so explicitly: "same as Paraview/prep_for_rpm.sh's,
  ported verbatim"). A fix to the RPATH-backfill logic (like the
  alignment-corruption guard described above) has to be applied to all four
  copies by hand — there's no shared library file it lives in once.

### Adding a new host

No single switch flips this on — work through each mechanism above:

1. Add the new hostname pattern to the detection block in all 18 files
   found by the grep above, plus each project's `status.sh` loop and
   `stage.sh`'s `ALL_SYSTEMS` array. (Tedious but mechanical — a scripted
   `sed` across the file list, then a manual spot-check, is reasonable.)
2. For each of `Qt6/`, `Paraview/`, `VTK/`, `Visit/`: create a new
   `<Project>/<newsystem>/` directory. Don't start from a blank page — copy
   the closest-matching existing system as a template (e.g. a new Rocky 9
   x86_64 system should start from Stampede3's `.env`/`setup_deps.sh`/
   `.bld`; a new aarch64 system should start from Vista's, since that's
   the only other non-x86_64 precedent and already has the
   architecture-conditional patches worked out).
3. Add the new system to every `*-tar.spec`'s compiler/MPI `case
   $TACC_SYSTEM` block (8 files, see above) — get the real compiler/MPI
   tag from that system's own `compiler-defines.inc`/`mpi-defines.inc`
   (admin-provided under `incs/<newsystem>/`), never assume it matches
   another system's tag string even if the underlying module version is
   the same: all four systems build Qt6/ParaView/VTK against the identical
   gcc/13.2.0, but `local-modules.sh`'s own per-system table (confirmed
   against each system's real `.inc` file, not derived from one another)
   tags it `gcc13_2` on Frontera/ls6 and `gcc13` on Stampede3/Vista.
4. Add the new system to `build-vis-rpms.sh`'s per-system `DEFINE_RELEASE`/
   compiler/MPI define arrays, and to `local-modules.sh`'s per-system case
   blocks.
5. Get (or create) that system's real `incs/<newsystem>/` from its RPM
   build tree if you want `package.sh`'s local sanity-build path to work
   for it — this repo doesn't and can't provide it.
6. Update the "System descriptions" table above and add a "Known
   peculiarities" entry once you've actually hit some — you will.

`copyout.sh` needs **no changes** for a new host beyond step 1 above — its
`RPMDIR` already resolves from `$SYSTEM`, and its file-copying logic is
system-agnostic.

### Adding a new application

Follow the exact shape the four existing projects already use:

1. Create a new top-level `<NewApp>/` directory: its own `build.sh` +
   `status.sh` (system-detection block included, matching the existing
   convention exactly rather than inventing a new one), a `<system>/`
   subdirectory per system with `<system>.env` + `setup_deps.sh` + the
   actual `.bld` build script(s), plus `prep_for_rpm.sh` and a
   `<newapp>-tar.spec` once it's ready for RPM packaging.
2. If it needs Qt, follow the "promoted Qt6" pattern already used by
   ParaView/VTK/Visit: point at `../Qt6/build/$SYSTEM/qt6` (`QT6DIR`)
   rather than building or bundling a private copy.
3. Wire it into the **top-level** dispatchers: add a `build_<newapp>()`
   function (mirroring `build_qt6`/`build_paraview`/etc.) to the root
   `build.sh`, and a matching `status_<newapp>()` to the root `status.sh`.
4. Add its name to the app lists in `stage-rpm.sh`, `package.sh`, and
   `build-vis-rpms.sh` (each currently enumerates `qt6|paraview|vtk|visit`
   explicitly — a new app needs its own case arm in each, plus its own
   `find`-glob assumptions checked, e.g. `build-vis-rpms.sh`'s per-app
   `DEFINE_RELEASE` handling).
5. **`copyout.sh` needs no changes** — it discovers `rpm-tarballs/`
   directories generically (`find . -maxdepth 4 -iname '*tarball*' -type d`)
   rather than enumerating app names, so a new project's staged output is
   picked up automatically once `stage-rpm.sh` has produced it.
6. If it needs the RPATH-relocatability treatment, copy `clean_rpaths()`
   from one of the existing `prep_for_rpm.sh` files (see the duplication
   note above — there's no shared version to import) rather than
   reimplementing it.

---

## Known peculiarities, by system

Only the cross-cutting/infra-level ones live here — each project's own
`README.md`/`NOTES.md` has the exhaustive blow-by-blow (VTK/NOTES.md in
particular is a long, valuable incident log; don't skip it if you're
touching VTK on a system for the first time).

### Frontera

- **No working outbound IPv6.** `curl` resolving a host with an AAAA record
  (e.g. Fastly-hosted `www.sqlite.org`) tries IPv6 first and hard-fails
  (`Network is unreachable`) instead of falling back to IPv4. Fixed for the
  one call that hit this (`VTK/frontera/setup_deps.sh`'s sqlite fetch, `-4`
  forced) — if another `curl` call breaks the same way here, force `-4` on
  it too rather than assuming it's a repo bug.
- **System `sqlite3` (3.7.17, 2013) is too old for VTK's vendored libproj**
  (`WITHOUT ROWID` needs ≥3.8.2). `setup_deps.sh` compiles a fresh sqlite3
  CLI from the official amalgamation source — genuinely
  system-specific (tied to Frontera's old glibc), must be compiled *on*
  Frontera, not copied from another system's shared deps dir the way the
  HDF5 symlink fixes below can be.
- **`python3` on `PATH` resolves to a broken leftover** even under the real
  gcc/13.2.0+impi build stack (`/opt/apps/intel19/python3/.../libpython3.7m.so.1.0`
  missing). Every `.bld`/build step that needs Python pins
  `-DPython3_EXECUTABLE=/usr/bin/python3` explicitly rather than trusting
  `PATH`.
- **adios2 disabled** — Frontera's system OpenSSL is too old for its
  dependencies.
- **cmake version ceiling for Qt6** — Qt 6.8.3 configure needs cmake ≤3.28
  here; `qt6.bld` re-loads `cmake/3.24.2` after the rest of `frontera.env`
  loads a newer one for ParaView.
- **VisIt reuses this repo's own Qt6** rather than building its own
  (`EXTERNAL_QT_DIR`) — the only one of the four systems where VisIt has
  this dependency. Consequence: Frontera's VisIt build cannot succeed until
  `Qt6/build.sh` (or `build.sh qt6`) has completed there first. This used to
  point at a completely separate project outside this repo, owned by a
  different account with no read access for the `build` service account —
  repointed at this repo's own Qt6 2026-08-16; don't let it drift back
  outside this tree.
- **HDF5/netCDF link failure** (`ld: cannot find -lhdf5_hl-shared`) — netCDF's
  CMake package references HDF5's un-namespaced target names, which VTK
  never creates itself. Fixed with symlinks in `setup_deps.sh`'s deps dir,
  same shape as ls6/Stampede3/Vista, but Frontera's real HDF5 lives at yet
  another module path (`/home1/apps/intel19/hdf5/1.14.6/lib`) — confirmed
  per-system, not assumed shared.

### Lonestar6 (ls6)

- **`patchelf` segfaults doing `--set-rpath` on large ELFs** (`pvdataserver`,
  `pvpython`, `pvserver`) — both the EPEL8 system version (0.12) and a
  freshly-built 0.18.0. `tools/setup_deps.sh` builds a wrapper at
  `tools/build/ls6/bin/patchelf` that falls back to `chrpath -r` on exit
  139. **This is a one-time manual step** (`cd tools && bash setup_deps.sh`)
  that isn't part of `build.sh` — if ParaView's `pv.bld` fails with
  "patchelf not found," this is why.
- **`ldconfig`/`find` stderr trips up `fixup_bundle.unix.py`** — `ldconfig`
  emits Dell srvadmin warnings, `find` hits an MPI symlink loop; `pvo.bld`
  installs `/tmp` wrapper scripts filtering both before ParaView's
  packaging step sees them.
- **`lz4-libs` missing** — Rocky 8's `el8_10` point release splits `lz4`
  into three packages (`lz4`, `lz4-devel`, `lz4-libs`) same as Rocky 9;
  `lz4-devel`'s `liblz4.so` symlink dangles without the separate
  `lz4-libs` payload. `setup_deps.sh` fetches it explicitly.
- **ParaView builds and packages under `intel/24.1` + `impi/21.12`, not
  `gcc/13.2.0` + `impi/21.12` (2026-11-09)** -- the same problem and fix as
  Stampede3's (below). On ls6 `impi/21.12` only exists under `intel/24.1`
  (`gcc/13.2.0` offers `impi/19.0.9` and `impi/21.18`), so `ls6.env`'s
  `module load gcc/13.2.0 ... impi/21.12` fails and the gcc13_2/impi21
  `paraview-osmesa` modulefile's `depends_on("impi/21.12")` could never load.
  The October build had already linked intel24.1's impi 2021.12 (`mpigxx`)
  with gcc 13.2.0, which `intel/24.1` puts on `PATH`, so the existing
  installs only need repackaging into `intel24` (`is_intel241`), not a rebuild;
  `ls6.env` now loads `intel/24.1`, strips the oneAPI paths and sets
  `I_MPI_CC/CXX/FC` to gcc like `stampede3.env`.
- **Intel's bundled Python leaks onto `PATH`** — `intel/19.1.1` can put an
  older-Cython intelpython dir ahead of build_visit's own Python;
  `visit.bld` strips it.

### Stampede3

- **Build compiler reverted gcc/16.1.0 → gcc/13.2.0 (2026-08-15).** Briefly
  moved to gcc/16.1.0 to match Stampede3's latest Intel (`intel/26.0`)'s own
  gcc backend and avoid an Lmod compiler-family conflict with VisIt — but
  gcc/16.1.0 is too new to compile the bundled LLVM ParaView's `ospray`
  dependency needs (`class llvm::SmallVector<char,N> has no member
  begin/end`, a known old-LLVM/new-gcc incompatibility). Reverted; the
  `isloaded("intel/26.0")` fallback in every spec's compiler guard still
  covers runtime compatibility regardless (`intel/26.0`'s gcc/16.1.0
  libstdc++ is a strict ABI superset of gcc/13.2.0's).
- **Picking up `/usr/bin/g++` instead of the module's compiler silently
  breaks the stack-protector/`-lssp` workaround.** Every `.bld` here relies
  on `CC=gcc`/`CXX=g++` resolving via `PATH` after `module load gcc/13.2.0`
  — if that resolution ever lands on the system's stock `/usr/bin/g++`
  instead (module didn't actually load, or something reset `PATH` after),
  the build fails with `/usr/bin/ld: cannot find -lssp` at the very first
  CMake compiler-check step, because `libssp.so` only lives under the
  module's own `lib64/`. Confirmed live 2026-08-16. If you see `-lssp`
  failures here again, check `which g++` resolves to
  `/opt/apps/gcc/13.2.0/bin/g++` before anything else.
- **MPI: `impi`, not `openmpi`, for Qt6/ParaView** — `openmpi/5.0.8`'s
  OFI/PSM2 path asserts and crashes on `MPI_Gatherv` once CMA is
  ptrace-restricted; `impi/21.9` passes the same test cleanly. (Qt6 itself
  doesn't need MPI but shares the same `.env` as ParaView historically.)
- **ParaView builds under `intel/24.0` + `impi/21.11`, not `gcc/13.2.0` +
  `impi/21.9` (2026-10-23)** -- the gcc13 `impi/21.9` module comes from
  `tacc-impi-gcc13-modulefile-21.9-5`, which is only in the staff-node image;
  compute nodes have no usable impi under gcc (their gcc13 `impi/21.11` RPM
  installed its modulefile under `/tmpmod`), so the gcc13/impi21
  `paraview-osmesa` module couldn't load there. `intel/24.0` (the default
  intel) puts the same `/opt/apps/gcc/13.2.0` on `PATH`, so `CC=gcc`/`CXX=g++`
  are unchanged; both ParaView RPMs now land in `intel24` (Qt6/VTK are also
  packaged there). `Paraview/stampede3/stampede3.env` strips the oneAPI
  TBB/MKL/... paths `intel/24.0` exports and points the impi wrappers back at
  gcc. Re-checked 2026-10-23 on a compute node (`c454-001`, `intel/24.0` +
  `impi/21.11`, default `FI_PROVIDER=opx`): a stand-in for the lost
  `mpi-diag/collectives_test.c` -- `MPI_Gatherv`/`Allgatherv`/`Alltoallv`,
  up to ~1 MB/rank, results checked -- passed at 8 and 48 ranks
  (`/work/01249/gda/stampede3/mpi-gatherv-test/coll.c`, run with
  `mpirun -bootstrap fork`, not `ibrun`).
- **Loading an Intel module alongside `gcc/13.2.0` clobbers `LIBRARY_PATH`**
  enough that the linker can't find `-lssp` — a second, independent way to
  hit the same symptom as above. Fixed by simply not loading Intel in
  Qt6/ParaView's own `stampede3.env` (impi loads directly under gcc,
  doesn't need it).
- **VisIt's own `git clone` can fail on upstream's exhausted Git LFS
  budget** — `visit-dav/visit`'s regression-test data (`data/*.pdb`,
  `*.silo`, unused by this build) is LFS-tracked; if upstream's LFS quota is
  exhausted, a plain clone aborts mid-checkout even though every file the
  build actually needs already transferred. Fixed everywhere (all four
  systems) via `GIT_LFS_SKIP_SMUDGE=1` around the clone/checkout/submodule
  steps in `Visit/*/setup_deps.sh` — leaves LFS pointer stubs for the
  untouched `data/` dir instead of downloading the real blobs.

### Vista

- **aarch64/GH200 — the only non-x86_64 system.** ispc/ospray need
  aarch64-specific patches (`patch-ispc-aarch64.py`, applied idempotently
  before each ParaView cmake configure) that the paraview-superbuild
  doesn't support natively.
- **OptiX GPU raytracing is effectively a dead end on the current
  superbuild pin (v6.1.1) — don't chase it without patching the superbuild
  itself.** `pv.bld`'s `-DOptiX_INSTALL_DIR=${OPTIXDIR}` extra CMake arg is
  inert: the only raytracing module actually enabled
  (`VTK_MODULE_ENABLE_VTK_RenderingRayTracing`) is 100% OSPRay
  (CPU/Embree), never touches OptiX. The superbuild's *own* OptiX path
  (`visrtx`+`nvidiaoptix` projects, both hardcoded `OFF`) is pinned to
  **OptiX SDK 6.0.0** and **VisRTX v0.1.6** — both ancient, x86_64-only
  (the platform-selection logic in `versions.cmake` doesn't even
  distinguish aarch64 from x86_64), and API-incompatible with the modern
  OptiX 9.1.0 SDK this project installs (OptiX's API was completely
  redesigned at v7). The only real path to modern GPU raytracing would be
  VTK's `RenderingAnari` module + a current (≥0.2.0, ANARI-based) VisRTX —
  and `paraview-superbuild` v6.1.1 has **no `anari` project at all**, so
  that's a real feature addition (a new superbuild external-project file),
  not a flag change. OSPRay CPU raytracing works regardless and is
  unaffected either way.
- **NVIDIA's OptiX installer doesn't `mkdir -p` its own `--prefix`** — unlike
  most installers, it just fails/misbehaves silently if the target
  directory doesn't already exist. Create it first.
- **Untested: whether an OptiX-linked build would even launch on a
  GraceGrace (Grace-only, no Hopper GPU) node**, if OptiX support is ever
  actually wired up here. Depends on whether NVIDIA driver libraries end up
  as hard `NEEDED` entries on the core executable (`ldd` check) vs. an
  optional plugin loaded on demand — genuinely unknown until it's built and
  checked.
- **DNS resolution cloning `paraview-superbuild` can fail transiently** —
  confirmed (`hostname -f` + direct `curl` test) this is not a systemic
  block on Vista's login node, just an occasional blip; safe to just retry
  `setup_deps.sh`, no partial-clone cleanup needed (a failed clone never
  leaves a `.git` dir behind).
- **VTK's external JPEG detection is broken here** — `Could NOT find JPEG`
  / `IMPORTED_LOCATION not set` regardless of hinting approach tried;
  resolved by vendoring VTK's own libjpeg instead
  (`VTK_MODULE_USE_EXTERNAL_VTK_jpeg=OFF`) rather than chasing the root
  cause further.
- **OIDN (OpenImageDenoise) disabled** — needs an x86 cpuid intrinsic that
  doesn't exist on aarch64.

### All four systems

- **Stack-protector/PIE linker flags are load-bearing everywhere, not just
  Qt6/ParaView.** Every `qt6.bld`/`pv.bld`/`pvo.bld`/`vtk.bld` passes
  `-fno-stack-protector` (C/CXX) plus `-lssp -no-pie` (exe/shared/module
  linker flags), forwarded into every superbuild sub-project down to
  autoconf/libtool-based ones like libffi. Standard workaround for
  PIE/`__stack_chk_fail` relocation errors from a distro toolchain's
  hardening defaults not matching a mix of newer GCC + older third-party
  sources.
- **`$ORIGIN` RPATH backfill is deliberately conditional, not blanket.**
  `prep_for_rpm.sh`'s `clean_rpaths()` only adds `$ORIGIN` to a file's RPATH
  if that file actually depends (via `DT_NEEDED`) on something else bundled
  in the *same* tarball — unconditionally backfilling every ELF, including
  ones with no bundled dependencies at all, previously corrupted large
  files (patchelf/chrpath miscomputing a grown LOAD segment's alignment,
  "ELF load command address/offset not properly aligned" at load time —
  hit live on an ls6 VisIt build, 12 bundled XCB/xkb/ICU libs corrupted by
  a backfill none of them needed). A "skipped \$ORIGIN backfill" log line
  just means that file's own deps aren't in this tarball — it says nothing
  about whether they're satisfied by base-OS libs (always present),
  declared `Requires:` on system RPMs, or a module the end user is expected
  to load (compiler runtime, MPI) — check `patchelf --print-needed` plus
  the relevant `*-tar.spec`'s `Requires:` line to tell which.
  See `Paraview/RPM-PACKAGING-NOTES.md` for the full RPATH story.
  See [copyout.sh](copyout.sh) note above for how tarballs feed the RPM tree.
- **Lmod compiler-family conflicts, especially around VisIt vs. Qt6/ParaView/VTK.**
  VisIt tracks each system's own latest Intel compiler; Qt6/ParaView/VTK
  build with gcc. Every `qt6-tar.spec`/`*.bld`'s runtime `module` guard uses
  `isloaded()` checks (real Lmod CLI subcommand, works from plain bash) so
  loading one doesn't force an unwanted swap-out of the other via Lmod's
  `family("compiler")` exclusivity — this whole mechanism exists because of
  a real bug hit on ls6 (VisIt's own intel19 vs. Qt6's gcc need).
- **`nproc` capped to 32 via a wrapper** on ls6/stampede3/vista — the
  superbuild sizes parallel subjobs off raw `nproc`, which can spin up
  thousands of processes and OOM a compute node.
- **`shutil.SameFileError` on `/work`/`/work2`** (same filesystem, different
  mount paths/symlinks) — `fixup_bundle.unix.py` can raise this copying a
  library to what it thinks is a different path. Worked around via an
  injected `sitecustomize.py` that swallows the specific error in
  `shutil.copyfile`.
- **Shared-sources `flock`.** Every `setup_deps.sh` holds a lock (typically
  `sources/.shared-sources.lock`) while cloning/downloading shared sources
  (paraview-superbuild, Qt source, VisIt source), so concurrent runs across
  systems sharing a clone over `/work` can't race into a corrupted checkout.
  Moot for a system cloned onto its own local disk (nothing else can be
  concurrently writing to it), but harmless to leave in place.

---

## Repo layout notes

Each project directory still preserves its own pre-severing commit history
as a second parent on its fold-in commit (`git log <fold-commit>^2 -- <path>`
— plain `git log`/`git blame` on a file only shows history from the fold-in
forward). See `SESSION-HANDOFF.md`'s "Submodules severed" section for the
full mechanics and why plain `git subtree` wasn't used.

`incs/` (real per-system RPM macro includes: `_topdir`, compiler/MPI `is_*`
defines) is deliberately **gitignored**, not tracked in this repo —
admin-owned, genuinely differs system to system, not this repo's to ship.
`package.sh` expects a local, per-developer copy under this repo's own
`incs/<system>/` (copied in by hand from that site's real RPM tree) purely
for the local-sanity-build path; the real RPM tree (`copyout.sh`'s
destination) has its own separate, authoritative copy that this repo never
touches.
