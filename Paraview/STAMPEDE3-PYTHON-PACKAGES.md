# Bootstrap: numpy/scipy/matplotlib/pandas in Stampede3's ParaView

Written 2026-10-06 on vista, for starting a fresh Claude session on a
Stampede3 login node. Point the new session at this file ("read
Paraview/STAMPEDE3-PYTHON-PACKAGES.md and do it"). It records what was done
and learned on vista; anything not yet confirmed on Stampede3 is marked as a
check to run first, not a fact.

## Goal

`pvpython` from Stampede3's ParaView builds has no numpy. Build numpy, scipy,
matplotlib and pandas into both Stampede3 ParaView variants (`paraview` GUI
and `paraview-osmesa`), the same way vista now does, then restage the RPMs.

## What vista did (all pushed to origin `master`, head `f18f361`)

| Commit | Change |
|---|---|
| `35124a3` | `Paraview/vista/{paraview/pv.bld,paraview-osmesa/pvo.bld}`: add `-DENABLE_numpy=ON -DENABLE_scipy=ON -DENABLE_matplotlib=ON -DENABLE_pythonpandas=ON` right after `-Dparaview_additional_python_modules=wslink`. |
| `6e1abac` | `Paraview/patch-sysconfigdata-aarch64.sh`, run by the vista `.bld`s: adds `_sysconfigdata__linux_aarch64-linux-gnu` to the superbuild's hardcoded stdlib install list. **aarch64-only problem** -- see below. |
| `f18f361` | vista-only RPM tree change (GUI into gcc14). **Not relevant to Stampede3** -- leave Stampede3's packaging (`is_gcc132`, gcc13 tree, impi) alone. |

Result on vista: numpy 1.26.4, scipy 1.15.0, matplotlib 3.7.2, pandas 2.0.3
in both installs, from an incremental rebuild (no `-c`) of both variants.

## How Python works in these builds (verified on vista)

- No `.bld` sets `USE_SYSTEM_python3`; it defaults OFF, and on Linux the
  superbuild uses `superbuild/projects/apple-unix/python3.cmake` (despite the
  name), which **builds CPython 3.12.7 from source**. The generic
  `superbuild/projects/python3.cmake` says `MUST_USE_SYSTEM` but is
  overridden. `Paraview/RPM-PACKAGING-NOTES.md` used to say libpython was a
  copy of the TACC `python/3.12.11` module; corrected in `c1ef1fa`, which
  marks Stampede3/ls6 as expected-but-unchecked -- step 1 below checks it,
  so update that note with what you find.
- Optional Python packages are superbuild projects, all OFF by default.
  Enabled ones are bundled into `<install>/lib/python3.12/site-packages`
  automatically by `projects/paraview.bundle.common.cmake`
  (`check_for_python_module`); no `prep_for_rpm.sh` change was needed.
- Superbuild package versions (ParaView 6.1.1 superbuild): numpy 1.26.4,
  scipy 1.15.0 (pulls in `lapack` + `fortran`), matplotlib 3.7.2 (pillow,
  contourpy, kiwisolver, fonttools, ...), pandas 2.0.3 (dateutil, pytz,
  tzdata).

## The aarch64 `_sysconfigdata` bug -- probably not an issue on Stampede3

`superbuild/projects/python3.functions.cmake` lists only
`_sysconfigdata__linux_x86_64-linux-gnu` and `_sysconfigdata__darwin_darwin`.
On vista (aarch64) the module was never installed, so `import scipy` and pip
under pvpython failed with
`ModuleNotFoundError: No module named '_sysconfigdata__linux_aarch64-linux-gnu'`.
Stampede3 is x86_64, so its variant **is** on the list -- don't wire
`patch-sysconfigdata-aarch64.sh` into Stampede3's `.bld`s. Just confirm with
the verification step below that `import scipy` works.

## Steps on Stampede3

0. **Sync and inspect first.**
   - `git pull --ff-only origin master` in the Stampede3 checkout; confirm
     HEAD is at or after `f18f361`.
   - Check for root-owned files in `.git` before and after (vista's merge was
     once run as root and broke git for the build user):
     `find .git -user root`.
   - Read `Paraview/stampede3/stampede3.env`, `paraview/pv.bld`,
     `paraview-osmesa/pvo.bld`. Differences from vista worth knowing:
     build dir is `build/stampede3/paraview/paraview-build` (hyphen; vista
     uses `paraview_build`), env loads `gcc/13.2.0 cmake/3.31.9 impi/21.9
     python/3.12.11`, OpenImageDenoise is ON.

1. **Confirm the current state** before changing anything:
   - `grep -E '^(USE_SYSTEM_python3|python3_SOURCE_SELECTION|ENABLE_numpy)[:=]' build/stampede3/paraview/paraview-build/CMakeCache.txt`
     (expect `USE_SYSTEM_python3=OFF`, `3.12`, `numpy OFF`). If
     `USE_SYSTEM_python3` is ON, stop and ask the user -- the plan differs.
   - `build/stampede3/paraview-install/bin/pvpython -c "import sys; print(sys.version)"`
     (vista: 3.12.7 built with GCC 13.2.0, i.e. the superbuild's own).
   - `ls build/stampede3/paraview-install/lib/python3.12/ | grep sysconfigdata`
     (expect the x86_64 file present).
   - `cat build/stampede3/*.state`.
   - Check `gfortran` exists after sourcing `stampede3/stampede3.env`
     (scipy needs it; on vista gcc/13.2.0 provides it).

2. **Edit** `Paraview/stampede3/paraview/pv.bld` and
   `Paraview/stampede3/paraview-osmesa/pvo.bld`: add, right after the
   `-Dparaview_additional_python_modules=wslink \` line,

   ```
     -DENABLE_numpy=ON \
     -DENABLE_scipy=ON \
     -DENABLE_matplotlib=ON \
     -DENABLE_pythonpandas=ON \
   ```

   Commit (message style: `stampede3: build numpy, scipy, matplotlib, pandas
   into ParaView's Python`). Ask the user before pushing.

3. **Rebuild both variants, incrementally.** `build.sh` skips variants whose
   `.state` is `done`, and `-c` wipes all built deps (don't use it). From
   `Paraview/`:

   ```bash
   echo not-started > build/stampede3/paraview.state && echo not-started > build/stampede3/paraview-osmesa.state && bash build.sh all
   ```

   Note `Paraview/build.sh paraview` builds only the GUI variant; use `all`.
   (Top-level `build.sh paraview` does both.) The build takes hours: the
   user may prefer a batch job (`sbatch -p <queue> -A <account> build.slurm
   paraview` from the repo root) or their usual build venue -- ask. Logs:
   `Paraview/build/stampede3/logs/{pv,pvo}.log`.

4. **Things that might break on Stampede3 specifically** (unverified there):
   - The `python/3.12.11` module in `stampede3.env` sets `PYTHONPATH` /
     other Python env vars that could leak into the superbuild's pip builds
     of numpy/scipy and pick up the module's site-packages. If a package
     build fails oddly, look for the module's paths in the log first.
   - scipy builds LAPACK and needs Fortran; most likely failure point.
   - `-fno-stack-protector` / `-lssp` linker flags are in the cmake line;
     they also apply to the Python extension builds.

5. **Verify** in both installs (`paraview-install`, `paraview-osmesa-install`;
   run from a scratch dir, `env -u PYTHONPATH` so nothing leaks in):

   ```bash
   env -u PYTHONPATH build/stampede3/paraview-install/bin/pvpython -c "
   import numpy, scipy, matplotlib, pandas, scipy.linalg
   print(numpy.__version__, scipy.__version__, matplotlib.__version__, pandas.__version__, scipy.linalg.det([[1,2],[3,4]]))
   from paraview.simple import *
   s=Sphere(); c=PythonCalculator(Input=s, Expression='inputs[0].Points[:,0]**2'); c.UpdatePipeline()
   print('calc', c.PointData['result'].GetRange())"
   ```

   Vista's output: `1.26.4 1.15.0 3.7.2 2.0.3 -2.0` and
   `calc (0.0, 0.23762109875679016)`. The osmesa pvpython may print an
   MPI warning first; that's fine.

6. **Repackage** (after the user confirms verification is good):
   `bash stage-rpm.sh paraview` from the repo root, then the check that the
   tarballs actually contain the packages (vista's first staging silently
   missed `_sysconfigdata`):

   ```bash
   tar tzf Paraview/rpm-tarballs/paraview-install-stampede3.tar.gz | grep -E 'site-packages/(numpy|scipy|matplotlib|pandas)/__init__\.py$|_sysconfigdata'
   ```

   Then the user runs `copyout.sh` / `build-vis-rpms.sh` as the RPM-tree
   owner. If a 6.1.1 RPM with the same name already exists for Stampede3,
   suggest `RELEASE_NUM=1` (it's read by `build-vis-rpms.sh`).

## User-side workaround (any system, no rebuild)

pvpython can use pip-installed wheels if they're cp312: with any pip,
`pip install --target DIR --python-version 3.12 --implementation cp --abi
cp312 --platform manylinux2014_x86_64 --only-binary=:all: numpy` (use
`manylinux2014_aarch64` + `manylinux_2_28_aarch64` on vista), then
`export PYTHONPATH=DIR`. Tested on vista. `pvpython -m pip` itself only works
where `_sysconfigdata` is installed.

## Housekeeping notes

- Every shell on vista printed an Lmod "cannot load python3" error from the
  user's profile; harmless, ignore if it shows up.
- Don't run git operations in the build checkouts as root.
