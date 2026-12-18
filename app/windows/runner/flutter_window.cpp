#include "flutter_window.h"

#include <cwchar>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include <flutter/standard_method_codec.h>
#include "resource.h"

namespace {

constexpr wchar_t kStartupRegistryPath[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kStartupRegistryValue[] = L"Besiro";
constexpr UINT kTrayCallbackMessage = WM_APP + 1;
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayShowCommand = 40001;
constexpr UINT kTrayExitCommand = 40002;

std::wstring GetExecutablePath() {
  std::wstring path(MAX_PATH, L'\0');
  for (;;) {
    const DWORD length = GetModuleFileNameW(
        nullptr, path.data(), static_cast<DWORD>(path.size()));
    if (length == 0) {
      return std::wstring();
    }
    if (static_cast<size_t>(length) < path.size()) {
      path.resize(length);
      return path;
    }
    if (path.size() >= 32768) {
      return std::wstring();
    }
    path.resize(path.size() * 2);
  }
}

std::wstring GetStartupCommand() {
  const std::wstring executable = GetExecutablePath();
  if (executable.empty()) {
    return std::wstring();
  }
  return L"\"" + executable + L"\" --minimized";
}

bool SetStartupEnabled(bool enabled) {
  HKEY key = nullptr;
  LONG status = RegCreateKeyExW(HKEY_CURRENT_USER, kStartupRegistryPath, 0,
                                nullptr, 0, KEY_WRITE, nullptr, &key,
                                nullptr);
  if (status != ERROR_SUCCESS) {
    return false;
  }

  if (!enabled) {
    status = RegDeleteValueW(key, kStartupRegistryValue);
    if (status == ERROR_FILE_NOT_FOUND) {
      status = ERROR_SUCCESS;
    }
    RegCloseKey(key);
    return status == ERROR_SUCCESS;
  }

  const std::wstring command = GetStartupCommand();
  if (command.empty()) {
    RegCloseKey(key);
    return false;
  }
  const DWORD command_bytes = static_cast<DWORD>(
      (command.size() + 1) * sizeof(wchar_t));
  status = RegSetValueExW(
      key, kStartupRegistryValue, 0, REG_SZ,
      reinterpret_cast<const BYTE*>(command.c_str()), command_bytes);
  RegCloseKey(key);
  return status == ERROR_SUCCESS;
}

bool IsStartupEnabled() {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kStartupRegistryPath, 0, KEY_QUERY_VALUE,
                    &key) != ERROR_SUCCESS) {
    return false;
  }
  DWORD type = 0;
  DWORD size = 0;
  const LONG status = RegQueryValueExW(key, kStartupRegistryValue, nullptr,
                                       &type, nullptr, &size);
  RegCloseKey(key);
  return status == ERROR_SUCCESS &&
         (type == REG_SZ || type == REG_EXPAND_SZ) &&
         size > sizeof(wchar_t);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_minimized)
    : project_(project), start_minimized_(start_minimized) {}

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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "besiro/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const HWND window = GetHandle();
        if (call.method_name() == "drag") {
          ReleaseCapture();
          SendMessage(window, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
          return;
        }
        if (call.method_name() == "minimize") {
          HideToTray();
          result->Success();
          return;
        }
        if (call.method_name() == "setStartupEnabled") {
          const bool* enabled = std::get_if<bool>(call.arguments());
          if (enabled == nullptr) {
            result->Error("invalid_argument", "Expected a boolean value.");
            return;
          }
          if (!SetStartupEnabled(*enabled)) {
            result->Error("startup_error",
                          "Failed to update startup registration.");
            return;
          }
          result->Success();
          return;
        }
        if (call.method_name() == "getStartupEnabled") {
          result->Success(flutter::EncodableValue(IsStartupEnabled()));
          return;
        }
        if (call.method_name() == "toggleMaximize") {
          ShowWindow(window, IsZoomed(window) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success(flutter::EncodableValue(IsZoomed(window) != 0));
          return;
        }
        if (call.method_name() == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(window) != 0));
          return;
        }
        if (call.method_name() == "close") {
          HideToTray();
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  RegisterPlugins(flutter_controller_->engine());
  child_window_ = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child_window_);
  SetWindowSubclass(child_window_, &FlutterWindow::ChildWndProc, 1,
                    reinterpret_cast<DWORD_PTR>(this));
  AddTrayIcon();

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (start_minimized_) {
      HideToTray();
    } else {
      Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  if (child_window_ != nullptr) {
    RemoveWindowSubclass(child_window_, &FlutterWindow::ChildWndProc, 1);
    child_window_ = nullptr;
  }
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kTrayCallbackMessage) {
    const UINT event = LOWORD(lparam);
    if (event == WM_LBUTTONUP || event == WM_LBUTTONDBLCLK) {
      ShowFromTray();
    } else if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
      ShowTrayMenu();
    }
    return 0;
  }

  if (message == WM_CLOSE && !exiting_) {
    HideToTray();
    return 0;
  }

  if (message == WM_QUERYENDSESSION) {
    exiting_ = true;
    return TRUE;
  }

  if (message == WM_SYSCOMMAND && (wparam & 0xFFF0) == SC_MINIMIZE) {
    HideToTray();
    return 0;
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

LRESULT CALLBACK FlutterWindow::ChildWndProc(HWND window,
                                             UINT message,
                                             WPARAM wparam,
                                             LPARAM lparam,
                                             UINT_PTR subclass_id,
                                             DWORD_PTR ref_data) {
  if (message == WM_NCHITTEST) {
    auto* flutter_window = reinterpret_cast<FlutterWindow*>(ref_data);
    if (flutter_window != nullptr && flutter_window->GetHandle() != nullptr) {
      return flutter_window->HitTestBorder(lparam);
    }
  }
  return DefSubclassProc(window, message, wparam, lparam);
}

void FlutterWindow::AddTrayIcon() {
  if (tray_icon_added_) {
    return;
  }
  tray_icon_data_ = {};
  tray_icon_data_.cbSize = sizeof(tray_icon_data_);
  tray_icon_data_.hWnd = GetHandle();
  tray_icon_data_.uID = kTrayIconId;
  tray_icon_data_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray_icon_data_.uCallbackMessage = kTrayCallbackMessage;
  tray_icon_data_.hIcon = LoadIconW(
      GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(tray_icon_data_.szTip, L"Besiro");
  tray_icon_added_ =
      Shell_NotifyIconW(NIM_ADD, &tray_icon_data_) != FALSE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_icon_added_) {
    return;
  }
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_data_);
  tray_icon_added_ = false;
}

void FlutterWindow::HideToTray() {
  const HWND window = GetHandle();
  if (window != nullptr) {
    ShowWindow(window, SW_HIDE);
  }
}

void FlutterWindow::ShowFromTray() {
  const HWND window = GetHandle();
  if (window == nullptr) {
    return;
  }
  ShowWindow(window, SW_SHOW);
  if (IsIconic(window)) {
    ShowWindow(window, SW_RESTORE);
  }
  SetForegroundWindow(window);
}

void FlutterWindow::ShowTrayMenu() {
  const HWND window = GetHandle();
  if (window == nullptr) {
    return;
  }
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kTrayShowCommand, L"显示主窗口");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kTrayExitCommand, L"退出 Besiro");

  POINT cursor{};
  GetCursorPos(&cursor);
  SetForegroundWindow(window);
  const UINT command = static_cast<UINT>(TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY,
      cursor.x, cursor.y, 0, window, nullptr));
  PostMessageW(window, WM_NULL, 0, 0);
  DestroyMenu(menu);

  if (command == kTrayShowCommand) {
    ShowFromTray();
  } else if (command == kTrayExitCommand) {
    exiting_ = true;
    PostMessageW(window, WM_CLOSE, 0, 0);
  }
}
