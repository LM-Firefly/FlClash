#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "bridge.h"
#include "utils.h"

// In the Run value `services/host/src/desktop/autostart` writes.
constexpr char kAtLoginArgument[] = "--login";

HWND FindRunningWindow() {
  const auto find_running_window =
      BridgeFunction<HWND (*)()>("flclash_find_running_window");
  return find_running_window == nullptr ? nullptr : find_running_window();
}

void ForwardLinks(HWND window) {
  if (const auto forward_links =
          BridgeFunction<void (*)(HWND)>("flclash_forward_links")) {
    forward_links(window);
  }
}

void ActivateWindow(HWND window) {
  if (const auto activate_window =
          BridgeFunction<void (*)(HWND)>("flclash_activate_window")) {
    activate_window(window);
  }
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const auto has_argument = [&](const char *argument) {
    return std::find(command_line_arguments.begin(),
                     command_line_arguments.end(),
                     argument) != command_line_arguments.end();
  };

  // An app about to end does so first, and is not taken for a running one.
  if (!has_argument(kAtLoginArgument)) {
    if (const auto make_way = BridgeFunction<void (*)()>("flclash_make_way")) {
      make_way();
    }
  }

  if (HWND running = FindRunningWindow()) {
    ForwardLinks(running);
    if (!has_argument(kAtLoginArgument)) {
      ActivateWindow(running);
    }
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  const bool is_blank = !has_argument(kAtLoginArgument);
  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, is_blank);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"FlClash", origin, size)) {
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
