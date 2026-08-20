// cone_osmesa_test — minimal vtk-osmesa smoke test.
// Renders a cone entirely offscreen (no X display, no Qt) and writes it to
// a PNG, to confirm libOSMesa.so actually resolves and renders at runtime
// -- this build never links OSMesa directly; VTK's offscreen render window
// dlopen()s it on demand (see VTK/NOTES.md's own note on this).

#include <iostream>

#include <vtkActor.h>
#include <vtkConeSource.h>
#include <vtkNamedColors.h>
#include <vtkNew.h>
#include <vtkPNGWriter.h>
#include <vtkPolyDataMapper.h>
#include <vtkProperty.h>
#include <vtkRenderWindow.h>
#include <vtkRenderer.h>
#include <vtkWindowToImageFilter.h>

int main(int argc, char** argv)
{
    const char* outfile = argc > 1 ? argv[1] : "cone_osmesa.png";

    vtkNew<vtkNamedColors> colors;

    vtkNew<vtkConeSource> coneSource;
    coneSource->SetResolution(64);

    vtkNew<vtkPolyDataMapper> mapper;
    mapper->SetInputConnection(coneSource->GetOutputPort());

    vtkNew<vtkActor> actor;
    actor->SetMapper(mapper);
    actor->GetProperty()->SetColor(colors->GetColor3d("Tomato").GetData());

    vtkNew<vtkRenderer> renderer;
    renderer->AddActor(actor);
    renderer->SetBackground(colors->GetColor3d("SlateGray").GetData());

    vtkNew<vtkRenderWindow> renderWindow;
    renderWindow->SetOffScreenRendering(1);
    renderWindow->SetSize(400, 400);
    renderWindow->AddRenderer(renderer);
    renderWindow->Render();

    vtkNew<vtkWindowToImageFilter> windowToImage;
    windowToImage->SetInput(renderWindow);
    windowToImage->Update();

    vtkNew<vtkPNGWriter> writer;
    writer->SetFileName(outfile);
    writer->SetInputConnection(windowToImage->GetOutputPort());
    writer->Write();

    std::cout << "Wrote " << outfile << std::endl;
    return 0;
}
