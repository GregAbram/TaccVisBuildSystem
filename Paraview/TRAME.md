# trame with the ParaView 6.1 builds

Written 2026-10-22 on `staff.stampede3`, after getting a trame app running
against the Stampede3 `paraview-osmesa` 6.1.1 RPM
(`tacc-paraview-osmesa-gcc13-impi21-package-6.1.1-0`, unpacked with
`rpm2cpio | cpio` into `/work/01249/gda/stampede3/rpm-test`). A browser
connected through an ssh tunnel showed the rendered cone.

## What the install has and lacks

- **Has:** ParaViewWeb (`paraview.web`, `wslink`, `aiohttp`, from
  `ENABLE_paraviewweb` / `ENABLE_pythonwslinkasync` in every `.bld`),
  ParaView's trame launcher (`paraview/apps/trame.py`) and its venv hook
  (`paraview/web/venv.py`).
- **Lacks trame itself.** None of `trame`, `trame_client`, `trame_server`,
  `trame_vtk`, `trame_vuetify` is bundled. ParaView expects them from an
  external venv passed as `--venv DIR` or `PV_VENV=DIR`; `venv.py` puts that
  venv's `site-packages` ahead of the bundled one, so the venv's newer
  `wslink`/`aiohttp` win. That is intended -- trame needs the newer wslink.
- **Lacks numpy (this RPM only).** `trame_vtk` imports
  `vtkmodules.util.numpy_support`, which needs numpy. The tested RPM was built
  2026-08-18, before `ab63527` (2026-10-06) added `-DENABLE_numpy=ON` and
  friends to the Stampede3 `.bld`s (see `STAMPEDE3-PYTHON-PACKAGES.md`).
  Until the RPMs are rebuilt, install numpy into the venv.
- **`paraview.apps.glance` is a stub** in 6.1 (`is_supported()` returns
  False, `-m paraview.apps.glance` exits silently). The Glance `www` files
  ship, but there is no server script for it.

Use the `paraview-osmesa` build as the trame backend; that is what it is
for. The Qt `paraview` build renders through X. On the staff node, with no
display, it segfaulted at the first render (not isolated from the memory
limit below).

## Venv recipe

**RPMs packaged after 2026-10-23** ship ParaView's own `python3` (see
`RPM-PACKAGING-NOTES.md`, "Bundled python3 and RPATH") and, on Stampede3, numpy.
Make the venv from that, so it sees ParaView's numpy/scipy:

```bash
module load paraview-osmesa
python3 -m venv --system-site-packages $SCRATCH/trame_venv
$SCRATCH/trame_venv/bin/pip install trame trame-vtk trame-vuetify
```

The venv's `python` is ParaView's interpreter, so a trame app can also run
directly as `$SCRATCH/trame_venv/bin/python app.py`, without
`paraview.apps.trame`. Both ways served the cone app in a prototype of this
packaging.

**Older RPMs** (like the 2026-08-18 one tested here) have no `python3`. Make
the venv with TACC's Python 3.12 instead, plus numpy. It must be 3.12 to match
the superbuild's bundled CPython 3.12. Use the TACC module's interpreter by
full path, so a personal venv on `PATH` isn't picked up.

```bash
export PV=/work/01249/gda/stampede3/rpm-test/opt/apps/gcc13/impi21/paraview-osmesa/6.1.1   # /opt/apps/... once installed
export VENV=$SCRATCH/trame_venv
/opt/apps/python/3.12.11/bin/python3.12 -m venv $VENV
$VENV/bin/pip install --upgrade pip trame trame-vtk trame-vuetify numpy
```

Tested with trame 4.0.0, trame-vtk 2.11.17, trame-vuetify 3.3.0,
wslink 2.6.0, numpy 2.5.4.

Minimal test app (`app/pv_cone_app.py`; the launcher calls its `main()`):

```python
from paraview import simple
from trame.app import get_server
from trame.ui.vuetify3 import SinglePageLayout
from trame.widgets import paraview as pv_widgets

def main():
    server = get_server(client_type="vue3")
    simple.Show(simple.Cone())
    view = simple.Render()
    with SinglePageLayout(server) as layout:
        layout.title.set_text("PV trame smoke test")
        with layout.content:
            pv_widgets.VtkRemoteView(view, interactive_ratio=1)
    server.start(open_browser=False)
```

Launch (staff-node settings explained below), then
`ssh -L 8080:localhost:8080 <host>` and browse to `http://localhost:8080/`:

```bash
export FI_OPX_UUID=$(python3 -c 'import uuid;print(uuid.uuid4().hex)')
env PYTHONPATH=$PWD/app OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 MALLOC_ARENA_MAX=2 LP_NUM_THREADS=1 \
    $PV/bin/pvpython --venv $VENV -m paraview.apps.trame --trame-app pv_cone_app \
    --server --host 127.0.0.1 --port 8080
```

On a compute node under Slurm, drop `FI_OPX_UUID` and the four thread/arena
settings.

## `FI_OPX_UUID`: serial Intel MPI outside Slurm

The osmesa `pvpython` is an Intel MPI program (RUNPATH points at
`/scratch/projects/compilers/intel23.1/mpi/2021.9.0`). Run serially (singleton
init, no `mpirun`) on the staff node, it aborts in `MPI_Init`:

```
MPIDI_OFI_mpi_init_hook(1558):
create_vni_context(2143).....: OFI EP enable failed (ofi_init.c:2143:create_vni_context:No such file or directory)
```

followed by a segfault in `MPIR_Err_return_comm`. This is not ParaView-specific:
a hello-world built with the same `mpicc` fails identically, and runs with
`FI_PROVIDER` unset, `=psm2`, or `I_MPI_FABRICS=shm`.

Cause: the environment sets `FI_PROVIDER=opx`. Outside a Slurm job OPX has no
job ID to key its shared memory on, so it uses the fixed default key
`00112233445566778899aabbccddeeff`. Another user's run left
`/dev/shm/opx.shm.00112233445566778899aabbccddeeff-00.0.2816` (mode 0600, not
ours) on the staff node, so every later serial OPX run gets `File exists`
creating the same object (visible with `FI_LOG_LEVEL=warn`).

Fix: give OPX a unique key with `FI_OPX_UUID`, as above. Worth considering in
the osmesa modulefile when `SLURM_JOB_ID` is unset; not done yet.

## Staff-node limits

`staff.stampede3` has a hard `ulimit -v` of 8 GB. Each thread reserves a
stack and a glibc malloc arena, and ParaView + OSMesa (llvmpipe) + numpy's
OpenBLAS start enough threads to exceed it. Depending on which allocation
fails first, the server dies with `std::system_error: Resource temporarily
unavailable`, `std::bad_alloc`, `MemoryError` while importing, or a segfault.
With `MALLOC_ARENA_MAX=2 LP_NUM_THREADS=1 OMP_NUM_THREADS=1
OPENBLAS_NUM_THREADS=1` the server ran at about 1.7 GB virtual with 103
threads. Without them (`FI_OPX_UUID` set) it still segfaulted.
`LP_NUM_THREADS=1` makes llvmpipe render single-threaded -- fine for testing.
