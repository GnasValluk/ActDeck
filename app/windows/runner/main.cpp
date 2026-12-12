#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Opens the console at 1280x720 when it fits, but never larger than the monitor
// work area: at 125-150% display scaling the hardcoded size used to spill past
// the right and bottom screen edges and clip the inspector.
void PickDefaultBounds(Win32Window::Point* origin, Win32Window::Size* size) {
  const POINT target = {static_cast<LONG>(origin->x),
                        static_cast<LONG>(origin->y)};
  HMONITOR monitor = MonitorFromPoint(target, MONITOR_DEFAULTTONEAREST);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  RECT work_area{};
  if (scale <= 0.0 ||
      !SystemParametersInfo(SPI_GETWORKAREA, 0, &work_area, 0)) {
    return;
  }

  const int work_width =
      static_cast<int>((work_area.right - work_area.left) / scale);
  const int work_height =
      static_cast<int>((work_area.bottom - work_area.top) / scale);
  if (work_width < 800 || work_height < 560) {
    return;
  }

  const int width = std::min(1280, work_width - 24);
  const int height = std::min(720, work_height - 24);
  const double x =
      static_cast<double>(work_area.left) / scale +
      static_cast<double>(work_width - width) / 2.0;
  const double y =
      static_cast<double>(work_area.top) / scale +
      static_cast<double>(work_height - height) / 2.0;
  *origin = Win32Window::Point(
      static_cast<unsigned int>(std::max(0.0, x)),
      static_cast<unsigned int>(std::max(0.0, y)));
  *size = Win32Window::Size(width, height);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  PickDefaultBounds(&origin, &size);
  if (!window.Create(L"ActDeck", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
