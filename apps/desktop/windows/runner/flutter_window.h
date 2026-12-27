#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "input_helper_client.h"
#include "mdns_announcer.h"
#include "toast_window.h"
#include "win32_window.h"

// Held by the running copy of the app (see main.cpp).
inline constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\MoeModManager.Desktop.SingleInstance";

// Broadcast by a second copy: the running one shows its window.
inline constexpr wchar_t kShowInstanceMessageName[] =
    L"MoeModManager.Desktop.ShowWindow";

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Start in the tray: the window stays hidden until the tray icon is
  // clicked (command line `--minimized`). Call before Create.
  void SetStartInTray(bool in_tray) { start_in_tray_ = in_tray; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Handles the `moe/toast` channel (see lib/platform/toast.dart).
  void RegisterToastChannel();

  // Handles the `moe/game` channel (see lib/platform/game_bridge.dart).
  void RegisterGameChannel();

  // Handles the `moe/window` channel (see lib/platform/app_window.dart).
  void RegisterWindowChannel();

  // Handles the `moe/mdns` channel (see lib/platform/mdns.dart).
  void RegisterMdnsChannel();

  // Tray icon: always there while the app runs; click opens the window,
  // right-click shows Open / Quit.
  void AddTrayIcon();
  void RemoveTrayIcon();
  void HideToTray();
  void RestoreFromTray();
  void ShowTrayMenu();

  bool start_in_tray_ = false;
  bool minimize_to_tray_ = true;
  bool tray_added_ = false;
  UINT taskbar_created_ = 0;
  UINT show_instance_ = 0;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  ToastWindow toast_;
  InputHelperClient input_helper_;
  MdnsAnnouncer mdns_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      toast_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      game_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      mdns_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
