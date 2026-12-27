#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "game_bridge.h"
#include "resource.h"
#include "utils.h"

#include <shellapi.h>

namespace {

constexpr UINT kTrayMessage = WM_APP + 42;
constexpr UINT kTrayId = 1;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuQuit = 2;

const flutter::EncodableValue* Arg(const flutter::EncodableMap& args,
                                   const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  return it == args.end() ? nullptr : &it->second;
}

int64_t IntArg(const flutter::EncodableMap& args, const char* key,
               int64_t fallback) {
  const auto* v = Arg(args, key);
  if (!v) return fallback;
  if (const auto* v32 = std::get_if<int32_t>(v)) return *v32;
  if (const auto* v64 = std::get_if<int64_t>(v)) return *v64;
  return fallback;
}

std::vector<std::wstring> ExeNames(const flutter::EncodableMap& args) {
  std::vector<std::wstring> names;
  if (const auto* list = std::get_if<flutter::EncodableList>(Arg(args, "exes"))) {
    for (const auto& v : *list) {
      if (const auto* s = std::get_if<std::string>(&v)) {
        names.push_back(Utf16FromUtf8(*s));
      }
    }
  }
  return names;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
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
  RegisterToastChannel();
  RegisterGameChannel();
  RegisterWindowChannel();
  RegisterMdnsChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  taskbar_created_ = ::RegisterWindowMessage(L"TaskbarCreated");
  show_instance_ = ::RegisterWindowMessage(kShowInstanceMessageName);
  AddTrayIcon();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!start_in_tray_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  toast_channel_ = nullptr;
  game_channel_ = nullptr;
  window_channel_ = nullptr;
  mdns_channel_ = nullptr;
  mdns_.Unregister();
  input_helper_.Stop();
  toast_.Hide();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_SIZE && wparam == SIZE_MINIMIZED && minimize_to_tray_) {
    // Minimized: leave the taskbar, stay in the tray.
    ::ShowWindow(hwnd, SW_HIDE);
  }
  if (message == kTrayMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        RestoreFromTray();
        break;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        ShowTrayMenu();
        break;
    }
    return 0;
  }
  if (show_instance_ != 0 && message == show_instance_) {
    // The app was started again: show this copy instead.
    RestoreFromTray();
    return 0;
  }
  if (taskbar_created_ != 0 && message == taskbar_created_) {
    // Explorer restarted: the icon is gone, add it again.
    tray_added_ = false;
    AddTrayIcon();
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::RegisterToastChannel() {
  toast_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moe/toast",
          &flutter::StandardMethodCodec::GetInstance());

  toast_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "hide") {
          toast_.Hide();
          result->Success();
          return;
        }
        if (call.method_name() != "show") {
          result->NotImplemented();
          return;
        }

        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        const auto* text =
            args ? std::get_if<std::string>(Arg(*args, "text")) : nullptr;
        if (!text) {
          result->Error("bad_args", "show needs a 'text' string.");
          return;
        }

        int64_t duration_ms = 3000;
        if (const auto* d = Arg(*args, "durationMs")) {
          if (const auto* v32 = std::get_if<int32_t>(d)) duration_ms = *v32;
          if (const auto* v64 = std::get_if<int64_t>(d)) duration_ms = *v64;
        }
        duration_ms = duration_ms < 500 ? 500 : duration_ms;
        duration_ms = duration_ms > 60000 ? 60000 : duration_ms;

        auto position = ToastWindow::Position::kTop;
        if (const auto* p = std::get_if<std::string>(Arg(*args, "position"))) {
          if (*p == "bottom") position = ToastWindow::Position::kBottom;
        }

        toast_.Show(Utf16FromUtf8(*text), static_cast<UINT>(duration_ms),
                    position);
        result->Success();
      });
}

void FlutterWindow::RegisterGameChannel() {
  game_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moe/game",
          &flutter::StandardMethodCodec::GetInstance());

  game_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        using flutter::EncodableMap;
        using flutter::EncodableValue;
        if (call.method_name() == "selfElevated") {
          result->Success(EncodableValue(game_bridge::SelfElevated()));
          return;
        }
        if (call.method_name() == "helperRunning") {
          result->Success(EncodableValue(input_helper_.running()));
          return;
        }
        if (call.method_name() == "stopHelper") {
          input_helper_.Stop();
          result->Success();
          return;
        }
        const auto* args = std::get_if<EncodableMap>(call.arguments());
        if (!args) {
          result->Error("bad_args", "Arguments must be a map.");
          return;
        }
        auto exes = ExeNames(*args);

        if (call.method_name() == "startHelper") {
          // Blocks while the UAC prompt is up (secure desktop).
          result->Success(EncodableValue(input_helper_.Start(exes)));
          return;
        }

        if (call.method_name() == "find") {
          game_bridge::GameProcess game;
          if (!game_bridge::FindGame(exes, &game)) {
            result->Success();
            return;
          }
          result->Success(EncodableValue(EncodableMap{
              {EncodableValue("pid"),
               EncodableValue(static_cast<int64_t>(game.pid))},
              {EncodableValue("hasWindow"),
               EncodableValue(game.window != nullptr)},
              {EncodableValue("foreground"), EncodableValue(game.foreground)},
              {EncodableValue("elevated"), EncodableValue(game.elevated)},
          }));
          return;
        }

        if (call.method_name() == "toFront") {
          result->Success(EncodableValue(game_bridge::BringToFront(exes)));
          return;
        }

        if (call.method_name() == "pressKey") {
          int64_t vk = IntArg(*args, "vk", 0);
          if (vk <= 0 || vk > 0xFE) {
            result->Error("bad_args", "pressKey needs a 'vk' code.");
            return;
          }
          std::vector<WORD> mods;
          if (const auto* list =
                  std::get_if<flutter::EncodableList>(Arg(*args, "mods"))) {
            for (const auto& v : *list) {
              if (const auto* m = std::get_if<int32_t>(&v)) {
                if (*m > 0 && *m <= 0xFE) mods.push_back(static_cast<WORD>(*m));
              }
            }
          }
          auto r = game_bridge::PressKey(exes, static_cast<WORD>(vk), mods);
          if (r == game_bridge::PressResult::kElevated &&
              input_helper_.running()) {
            result->Success(EncodableValue(
                input_helper_.Press(static_cast<WORD>(vk), mods)));
            return;
          }
          result->Success(EncodableValue(game_bridge::PressResultName(r)));
          return;
        }

        result->NotImplemented();
      });
}

void FlutterWindow::AddTrayIcon() {
  if (tray_added_) return;
  NOTIFYICONDATA data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = kTrayId;
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  data.uCallbackMessage = kTrayMessage;
  // The size the tray shows, so the small drawing of the icon is used.
  data.hIcon = static_cast<HICON>(::LoadImage(
      ::GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
  wcscpy_s(data.szTip, L"Moe Mod Manager");
  tray_added_ = ::Shell_NotifyIcon(NIM_ADD, &data) == TRUE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_added_) return;
  NOTIFYICONDATA data{};
  data.cbSize = sizeof(data);
  data.hWnd = GetHandle();
  data.uID = kTrayId;
  ::Shell_NotifyIcon(NIM_DELETE, &data);
  tray_added_ = false;
}

void FlutterWindow::HideToTray() {
  AddTrayIcon();
  ::ShowWindow(GetHandle(), SW_HIDE);
}

void FlutterWindow::RestoreFromTray() {
  HWND hwnd = GetHandle();
  start_in_tray_ = false;
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayMenu() {
  HWND hwnd = GetHandle();
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenu(menu, MF_STRING, kMenuOpen, L"Open Moe Mod Manager");
  ::AppendMenu(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenu(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  POINT pt;
  ::GetCursorPos(&pt);
  // Without this the menu does not close when clicking elsewhere.
  ::SetForegroundWindow(hwnd);
  UINT cmd = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON |
                                        TPM_BOTTOMALIGN,
                              pt.x, pt.y, 0, hwnd, nullptr);
  ::PostMessage(hwnd, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  if (cmd == kMenuOpen) {
    RestoreFromTray();
  } else if (cmd == kMenuQuit) {
    ::DestroyWindow(hwnd);
  }
}

void FlutterWindow::RegisterWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moe/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        using flutter::EncodableValue;
        const auto& name = call.method_name();
        if (name == "setMinimizeToTray") {
          const auto* on = std::get_if<bool>(call.arguments());
          if (!on) {
            result->Error("bad_args", "setMinimizeToTray needs a bool.");
            return;
          }
          minimize_to_tray_ = *on;
          result->Success();
          return;
        }
        if (name == "hideToTray") {
          HideToTray();
          result->Success();
          return;
        }
        if (name == "show") {
          RestoreFromTray();
          result->Success();
          return;
        }
        if (name == "startedInTray") {
          result->Success(EncodableValue(start_in_tray_));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::RegisterMdnsChannel() {
  mdns_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "moe/mdns",
          &flutter::StandardMethodCodec::GetInstance());

  mdns_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        using flutter::EncodableMap;
        using flutter::EncodableValue;
        if (call.method_name() == "unregister") {
          mdns_.Unregister();
          result->Success();
          return;
        }
        if (call.method_name() != "register") {
          result->NotImplemented();
          return;
        }
        const auto* args = std::get_if<EncodableMap>(call.arguments());
        const auto* name =
            args ? std::get_if<std::string>(Arg(*args, "name")) : nullptr;
        const auto* type =
            args ? std::get_if<std::string>(Arg(*args, "type")) : nullptr;
        int64_t port = args ? IntArg(*args, "port", 0) : 0;
        if (!name || !type || port <= 0 || port > 65535) {
          result->Error("bad_args", "register needs name, type and port.");
          return;
        }
        std::map<std::wstring, std::wstring> txt;
        if (const auto* map = std::get_if<EncodableMap>(Arg(*args, "txt"))) {
          for (const auto& [k, v] : *map) {
            const auto* ks = std::get_if<std::string>(&k);
            const auto* vs = std::get_if<std::string>(&v);
            if (ks && vs) txt[Utf16FromUtf8(*ks)] = Utf16FromUtf8(*vs);
          }
        }
        bool ok = mdns_.Register(Utf16FromUtf8(*name), Utf16FromUtf8(*type),
                                 static_cast<WORD>(port), txt);
        result->Success(EncodableValue(ok));
      });
}
