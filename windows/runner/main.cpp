#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Only one copy of the app at a time: a second start brings the open window to the front.
  HANDLE single = ::CreateMutexW(nullptr, TRUE, L"HalalHisab.SingleInstance");
  if (single != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Halal Hisab");
    if (existing != nullptr) {
      if (::IsIconic(existing)) ::ShowWindow(existing, SW_RESTORE);
      ::SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // A comfortable size for overview and transactions side by side, centred on the screen
  // (sizes are in logical pixels; Win32Window scales them for the screen).
  RECT work{};
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  const int dpi = static_cast<int>(::GetDpiForSystem());
  const int screen_w = ::MulDiv(work.right - work.left, 96, dpi);
  const int screen_h = ::MulDiv(work.bottom - work.top, 96, dpi);
  int w = 1240, h = 800;
  if (w > screen_w - 40) w = screen_w - 40;
  if (h > screen_h - 40) h = screen_h - 40;
  int x = ::MulDiv(work.left, 96, dpi) + (screen_w - w) / 2;
  int y = ::MulDiv(work.top, 96, dpi) + (screen_h - h) / 2;
  if (x < 0) x = 0;
  if (y < 0) y = 0;
  Win32Window::Point origin(static_cast<unsigned int>(x), static_cast<unsigned int>(y));
  Win32Window::Size size(static_cast<unsigned int>(w), static_cast<unsigned int>(h));
  if (!window.Create(L"Halal Hisab", origin, size)) {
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
