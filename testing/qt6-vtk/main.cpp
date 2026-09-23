// cone_test — minimal Qt6 + VTK smoke test.
// A cone rendered in a QVTKOpenGLNativeWidget; left-click-drag tumbles it
// via the standard VTK trackball-camera interactor style.

#include <QApplication>
#include <QMainWindow>
#include <QSurfaceFormat>

#include <QVTKOpenGLNativeWidget.h>
#include <vtkActor.h>
#include <vtkConeSource.h>
#include <vtkGenericOpenGLRenderWindow.h>
#include <vtkInteractorStyleTrackballCamera.h>
#include <vtkNamedColors.h>
#include <vtkNew.h>
#include <vtkPolyDataMapper.h>
#include <vtkProperty.h>
#include <vtkRenderWindowInteractor.h>
#include <vtkRenderer.h>

int main(int argc, char** argv)
{
    // Must be set before QApplication is constructed.
    QSurfaceFormat::setDefaultFormat(QVTKOpenGLNativeWidget::defaultFormat());

    QApplication app(argc, argv);

    QMainWindow window;
    window.setWindowTitle("Tumbling Cone (Qt6 + VTK)");
    window.resize(800, 600);

    auto* vtkWidget = new QVTKOpenGLNativeWidget(&window);
    window.setCentralWidget(vtkWidget);

    vtkNew<vtkGenericOpenGLRenderWindow> renderWindow;
    vtkWidget->setRenderWindow(renderWindow);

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
    renderWindow->AddRenderer(renderer);

    // Trackball camera style: left-click-drag tumbles the scene with the mouse.
    vtkNew<vtkInteractorStyleTrackballCamera> style;
    renderWindow->GetInteractor()->SetInteractorStyle(style);

    window.show();
    renderWindow->GetInteractor()->Initialize();

    return app.exec();
}
