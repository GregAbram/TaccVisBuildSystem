#!/usr/bin/env python
"""Smoke test for a freshly built VTK: render a sphere, save a PNG.

Usage:
    <vtk-install>/bin/vtkpython test_sphere.py [output.png]

Uses off-screen rendering explicitly so this works the same whether it's
run against the GUI (X11/Qt) or osmesa/headless VTK variant, with no
display required either way.
"""
import sys
import vtk

out_path = sys.argv[1] if len(sys.argv) > 1 else "sphere.png"

sphere = vtk.vtkSphereSource()
sphere.SetThetaResolution(64)
sphere.SetPhiResolution(64)

mapper = vtk.vtkPolyDataMapper()
mapper.SetInputConnection(sphere.GetOutputPort())

actor = vtk.vtkActor()
actor.SetMapper(mapper)
actor.GetProperty().SetColor(0.2, 0.6, 1.0)

renderer = vtk.vtkRenderer()
renderer.AddActor(actor)
renderer.SetBackground(1.0, 1.0, 1.0)

render_window = vtk.vtkRenderWindow()
render_window.SetOffScreenRendering(1)
render_window.AddRenderer(renderer)
render_window.SetSize(640, 480)
render_window.Render()

w2i = vtk.vtkWindowToImageFilter()
w2i.SetInput(render_window)
w2i.Update()

writer = vtk.vtkPNGWriter()
writer.SetFileName(out_path)
writer.SetInputConnection(w2i.GetOutputPort())
writer.Write()

print(f"Wrote {out_path}")
