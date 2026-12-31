#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "bridge.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool is_blank)
    : is_blank_(is_blank),
      project_(project),
      window_message_(BridgeFunction<WindowMessageFunction>(
          "flclash_window_message")) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  if (is_blank_) {
    const auto open = BridgeFunction<bool (*)(HWND)>("flclash_blank_open");
    is_blank_ = open != nullptr && open(GetHandle());
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  if (is_blank_) {
    BridgeFunction<void (*)()>("flclash_blank_raise")();
    flutter_controller_->engine()->SetNextFrameCallback(
        BridgeFunction<void (*)()>("flclash_blank_end"));
  }

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    // The engine hides the view only once it is sized to zero, and hiding or
    // minimizing the top-level window never resizes it: `bridge` consumes a
    // minimize's WM_SIZE.
    if (message == WM_SHOWWINDOW || message == WM_SIZE) {
      flutter_controller_->engine()->ProcessExternalWindowMessage(
          flutter_controller_->view()->GetNativeWindow(), message, wparam,
          lparam);
    }
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
    if (message == WM_FONTCHANGE) {
      flutter_controller_->engine()->ReloadSystemFonts();
    }
  }
  // Null once the window is destroyed.
  if (GetHandle() != nullptr && window_message_ != nullptr) {
    LRESULT window_result = 0;
    if (window_message_(hwnd, message, wparam, lparam, &window_result)) {
      return window_result;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
