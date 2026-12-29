#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cctype>

#include "flutter_window.h"
#include "utils.h"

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

  // `--minimized` (or `--tray`): start in the tray, window hidden.
  bool start_in_tray = false;
  for (const auto& arg : command_line_arguments) {
    std::string a = arg;
    for (auto& c : a) c = static_cast<char>(::tolower(static_cast<unsigned char>(c)));
    if (a == "--minimized" || a == "--tray" || a == "/minimized") {
      start_in_tray = true;
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // One copy per user session. A second start asks the first to show its
  // window (unless it was started for the tray), then exits.
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
  if (instance_mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (!start_in_tray) {
      ::AllowSetForegroundWindow(ASFW_ANY);
      ::PostMessage(HWND_BROADCAST,
                    ::RegisterWindowMessage(kShowInstanceMessageName), 0, 0);
    }
    ::CloseHandle(instance_mutex);
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  FlutterWindow window(project);
  window.SetStartInTray(start_in_tray);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Moe Mod Manager", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (instance_mutex) {
    ::ReleaseMutex(instance_mutex);
    ::CloseHandle(instance_mutex);
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
