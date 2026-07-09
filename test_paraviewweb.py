#!/usr/bin/env pvpython
"""
ParaViewWeb smoke test.

Run with the pvpython from the build you want to test, e.g.:

    /work/01249/gda/PV-superbuild/ls6/paraview-install/bin/pvpython \
        test_paraviewweb.py --port 8080

    /work/01249/gda/PV-superbuild/ls6/paraview-osmesa-install/bin/pvpython \
        test_paraviewweb.py --port 8080

Then, either on the same machine or through an ssh -L 8080:localhost:8080
tunnel from ls6, open:

    http://localhost:8080/

You should see a grey viewport containing a rotatable/zoomable cone. If
that renders, ParaViewWeb (wslink + protocols + image delivery) is working
end-to-end for this build. Errors below tell you which layer is broken:

  - "ModuleNotFoundError: wslink"        -> wslink not installed in this
                                             pvpython's site-packages
  - "ModuleNotFoundError: paraview.web"  -> ParaView itself wasn't built
                                             with web support
  - import succeeds but server won't start / browser can't connect
                                          -> networking/port/tunnel issue,
                                             not a build issue
  - page loads but cone never appears    -> rendering backend (osmesa/EGL)
                                             issue in the web pipeline
"""
import argparse
import sys


def check_imports():
    missing = []
    try:
        import wslink  # noqa: F401
        print("[OK] wslink importable (version=%s)" % getattr(wslink, "__version__", "?"))
    except ImportError as e:
        missing.append(("wslink", e))

    try:
        from paraview.web import pv_wslink  # noqa: F401
        print("[OK] paraview.web.pv_wslink importable")
    except ImportError as e:
        missing.append(("paraview.web.pv_wslink", e))

    try:
        from paraview.web import protocols as pv_protocols  # noqa: F401
        print("[OK] paraview.web.protocols importable")
    except ImportError as e:
        missing.append(("paraview.web.protocols", e))

    if missing:
        print("\nMissing/broken pieces:")
        for name, err in missing:
            print("  - %s: %s" % (name, err))
        print("\nParaViewWeb is not usable with this pvpython. Fix the above "
              "before re-running (pip install into this pvpython's env, or "
              "rebuild with web support enabled).")
        sys.exit(1)


def main():
    check_imports()

    from paraview import simple
    from paraview.web import pv_wslink
    from paraview.web import protocols as pv_protocols
    from wslink import server

    class SmokeTestServer(pv_wslink.PVServerProtocol):
        authKey = "wslink-secret"

        def initialize(self):
            self.registerVtkWebProtocol(pv_protocols.ParaViewWebMouseHandler())
            self.registerVtkWebProtocol(pv_protocols.ParaViewWebViewPort())
            self.registerVtkWebProtocol(
                pv_protocols.ParaViewWebPublishImageDelivery(decode=True)
            )
            self.updateSecret(SmokeTestServer.authKey)

    # Let wslink itself define/parse the flags it needs -- this keeps the
    # script working across wslink versions instead of guessing field names.
    parser = argparse.ArgumentParser(description="ParaViewWeb smoke test")
    server.add_arguments(parser)
    args = parser.parse_args()
    args.authKey = SmokeTestServer.authKey

    cone = simple.Cone()
    simple.Show(cone)
    simple.Render()

    print("\nStarting ParaViewWeb server on %s:%s ..." % (args.host, args.port))
    print("Open http://<this-host>:%s/ in a browser (tunnel if remote).\n" % args.port)

    server.start_webserver(options=args, protocol=SmokeTestServer)


if __name__ == "__main__":
    main()
