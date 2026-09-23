/* egl_device_probe.c — minimal EGL_EXT_platform_device smoke test.
 *
 * Talks directly to /dev/nvidia* via EGL's device platform, completely
 * bypassing the X server (no DISPLAY needed) and any VTK/ParaView
 * capability-probe logic. Written 2026-09-03 to isolate whether a GH200
 * node's real hardware is reachable via EGL at all, independent of why
 * ParaView/pvserver was falling back to Mesa's llvmpipe despite a full
 * NVIDIA graphics driver stack (libGLX_nvidia.so, libEGL_nvidia.so,
 * glvnd vendor registration) being confirmed present on the node.
 *
 * If this reports a real NVIDIA GL_RENDERER: the driver/EGL stack itself
 * is fine, and the problem is specific to how VTK's own vtkEGLRenderWindow
 * selects a device/platform. If this ALSO falls back to llvmpipe: the
 * problem is more fundamental than anything in this repo's own build
 * scripts (system/driver/permissions), not VTK/ParaView-specific.
 *
 * Build:  gcc -o egl_device_probe egl_device_probe.c -lEGL -lGL -ldl
 * Run:    ./egl_device_probe
 */
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/gl.h>
#include <stdio.h>

typedef EGLBoolean (*PFN_eglQueryDevicesEXT)(EGLint, EGLDeviceEXT *, EGLint *);
typedef EGLDisplay  (*PFN_eglGetPlatformDisplayEXT)(EGLenum, void *, const EGLint *);
typedef const char *(*PFN_eglQueryDeviceStringEXT)(EGLDeviceEXT, EGLint);

int main(void) {
    PFN_eglQueryDevicesEXT eglQueryDevicesEXT =
        (PFN_eglQueryDevicesEXT)eglGetProcAddress("eglQueryDevicesEXT");
    PFN_eglGetPlatformDisplayEXT eglGetPlatformDisplayEXT =
        (PFN_eglGetPlatformDisplayEXT)eglGetProcAddress("eglGetPlatformDisplayEXT");
    PFN_eglQueryDeviceStringEXT eglQueryDeviceStringEXT =
        (PFN_eglQueryDeviceStringEXT)eglGetProcAddress("eglQueryDeviceStringEXT");

    if (!eglQueryDevicesEXT || !eglGetPlatformDisplayEXT) {
        fprintf(stderr, "EGL_EXT_platform_device / EGL_EXT_device_base not "
                        "available (eglGetProcAddress returned NULL) -- this "
                        "libEGL doesn't support device-direct EGL at all.\n");
        return 1;
    }

    EGLint num_devices = 0;
    if (!eglQueryDevicesEXT(0, NULL, &num_devices) || num_devices == 0) {
        fprintf(stderr, "eglQueryDevicesEXT found 0 EGL devices.\n");
        return 1;
    }
    printf("Found %d EGL device(s)\n\n", num_devices);

    EGLDeviceEXT devices[16];
    if (num_devices > 16) num_devices = 16;
    eglQueryDevicesEXT(num_devices, devices, &num_devices);

    for (EGLint i = 0; i < num_devices; i++) {
        printf("== Device %d ==\n", i);
        if (eglQueryDeviceStringEXT) {
            const char *vendor = eglQueryDeviceStringEXT(devices[i], EGL_EXTENSIONS);
            if (vendor) printf("  device extensions: %s\n", vendor);
        }

        EGLDisplay dpy = eglGetPlatformDisplayEXT(EGL_PLATFORM_DEVICE_EXT, devices[i], NULL);
        if (dpy == EGL_NO_DISPLAY) {
            printf("  eglGetPlatformDisplayEXT failed (EGL error 0x%x)\n\n", eglGetError());
            continue;
        }

        EGLint major, minor;
        if (!eglInitialize(dpy, &major, &minor)) {
            printf("  eglInitialize failed (EGL error 0x%x)\n\n", eglGetError());
            continue;
        }
        printf("  EGL version: %d.%d\n", major, minor);
        printf("  EGL_VENDOR:  %s\n", eglQueryString(dpy, EGL_VENDOR));

        eglBindAPI(EGL_OPENGL_API);
        EGLint cfg_attribs[] = {
            EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
            EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
            EGL_NONE
        };
        EGLConfig cfg;
        EGLint num_cfg = 0;
        if (!eglChooseConfig(dpy, cfg_attribs, &cfg, 1, &num_cfg) || num_cfg == 0) {
            printf("  eglChooseConfig failed (EGL error 0x%x)\n\n", eglGetError());
            eglTerminate(dpy);
            continue;
        }

        EGLContext ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, NULL);
        if (ctx == EGL_NO_CONTEXT) {
            printf("  eglCreateContext failed (EGL error 0x%x)\n\n", eglGetError());
            eglTerminate(dpy);
            continue;
        }

        if (!eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) {
            printf("  eglMakeCurrent failed (EGL error 0x%x)\n\n", eglGetError());
        } else {
            printf("  GL_VENDOR:   %s\n", glGetString(GL_VENDOR));
            printf("  GL_RENDERER: %s\n", glGetString(GL_RENDERER));
            printf("  GL_VERSION:  %s\n", glGetString(GL_VERSION));
        }

        eglDestroyContext(dpy, ctx);
        eglTerminate(dpy);
        printf("\n");
    }

    /* ── Legacy path: eglGetDisplay(EGL_DEFAULT_DISPLAY) ────────────────
     * This is what vtkEGLRenderWindowInternals actually falls back to
     * when its device index is -1 (per the exact warning text seen on
     * Frontera: "Setting an EGL display to device index: -1 ...
     * Attempting to use the default egl display for the current
     * platform..."). Reproducing it here in isolation, with full EGL
     * error visibility, to confirm/deny whether THIS specific API lands
     * on real hardware or Mesa on this node -- independent of anything
     * VTK-internal we can't see into directly.
     */
    printf("== Legacy eglGetDisplay(EGL_DEFAULT_DISPLAY) path (what VTK's\n");
    printf("   device-index -1 fallback actually uses) ==\n");
    EGLDisplay legacy_dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (legacy_dpy == EGL_NO_DISPLAY) {
        printf("  eglGetDisplay(EGL_DEFAULT_DISPLAY) returned EGL_NO_DISPLAY (EGL error 0x%x)\n", eglGetError());
        return 0;
    }
    EGLint lmajor, lminor;
    if (!eglInitialize(legacy_dpy, &lmajor, &lminor)) {
        printf("  eglInitialize failed (EGL error 0x%x)\n", eglGetError());
        return 0;
    }
    printf("  EGL version: %d.%d\n", lmajor, lminor);
    printf("  EGL_VENDOR:  %s\n", eglQueryString(legacy_dpy, EGL_VENDOR));

    eglBindAPI(EGL_OPENGL_API);
    EGLint lcfg_attribs[] = {
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_NONE
    };
    EGLConfig lcfg;
    EGLint lnum_cfg = 0;
    if (!eglChooseConfig(legacy_dpy, lcfg_attribs, &lcfg, 1, &lnum_cfg) || lnum_cfg == 0) {
        printf("  eglChooseConfig failed (EGL error 0x%x)\n", eglGetError());
        eglTerminate(legacy_dpy);
        return 0;
    }
    EGLContext lctx = eglCreateContext(legacy_dpy, lcfg, EGL_NO_CONTEXT, NULL);
    if (lctx == EGL_NO_CONTEXT) {
        printf("  eglCreateContext failed (EGL error 0x%x)\n", eglGetError());
        eglTerminate(legacy_dpy);
        return 0;
    }
    if (!eglMakeCurrent(legacy_dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, lctx)) {
        printf("  eglMakeCurrent failed (EGL error 0x%x)\n", eglGetError());
    } else {
        printf("  GL_VENDOR:   %s\n", glGetString(GL_VENDOR));
        printf("  GL_RENDERER: %s\n", glGetString(GL_RENDERER));
        printf("  GL_VERSION:  %s\n", glGetString(GL_VERSION));
    }
    eglDestroyContext(legacy_dpy, lctx);
    eglTerminate(legacy_dpy);

    return 0;
}
