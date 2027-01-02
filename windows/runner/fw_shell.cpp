#include "fw_shell.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <algorithm>
#include <cwchar>
#include <vector>

#include "resource.h"

namespace {

constexpr UINT kTrayCallbackMessage = WM_APP + 101;
constexpr UINT kDestroyWindowMessage = WM_APP + 102;
constexpr UINT kTrayIconId = 1;
constexpr UINT kMenuIdShow = 1001;
constexpr UINT kMenuIdQuit = 1002;
constexpr int kOffscreenCoord = -10000;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), needed);
  return wide;
}

const flutter::EncodableMap* AsMap(const flutter::EncodableValue* value) {
  if (!value) return nullptr;
  return std::get_if<flutter::EncodableMap>(value);
}

std::optional<int> ReadIntField(const flutter::EncodableMap& map,
                                const char* key) {
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (const auto* v = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*v);
  }
  return std::nullopt;
}

std::optional<bool> ReadBoolField(const flutter::EncodableMap& map,
                                  const char* key) {
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* v = std::get_if<bool>(&it->second)) return *v;
  return std::nullopt;
}

std::optional<std::string> ReadStringField(const flutter::EncodableMap& map,
                                           const char* key) {
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* v = std::get_if<std::string>(&it->second)) return *v;
  return std::nullopt;
}

void WriteStdoutLineNative(const std::string& line) {
  HANDLE h_out = ::GetStdHandle(STD_OUTPUT_HANDLE);
  if (h_out == nullptr || h_out == INVALID_HANDLE_VALUE) {
    return;
  }
  const DWORD file_type = ::GetFileType(h_out);
  if (file_type == FILE_TYPE_UNKNOWN) {
    return;
  }
  std::string payload = line;
  payload.push_back('\n');
  DWORD total_written = 0;
  const DWORD total_len = static_cast<DWORD>(payload.size());
  while (total_written < total_len) {
    DWORD written = 0;
    if (!::WriteFile(h_out, payload.data() + total_written,
                     total_len - total_written, &written, nullptr) ||
        written == 0) {
      break;
    }
    total_written += written;
  }
  if (file_type == FILE_TYPE_DISK) {
    ::FlushFileBuffers(h_out);
  }
}

struct MonitorEntry {
  bool primary;
  int x;
  int y;
  int width;
  int height;
};

BOOL CALLBACK EnumMonitorProc(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
  auto* entries = reinterpret_cast<std::vector<MonitorEntry>*>(data);
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  if (::GetMonitorInfoW(monitor, &info)) {
    const int width = info.rcMonitor.right - info.rcMonitor.left;
    const int height = info.rcMonitor.bottom - info.rcMonitor.top;
    if (width > 0 && height > 0) {
      entries->push_back(MonitorEntry{
          (info.dwFlags & MONITORINFOF_PRIMARY) != 0,
          info.rcMonitor.left,
          info.rcMonitor.top,
          width,
          height,
      });
    }
  }
  return TRUE;
}

}  // namespace

FwShellBridge::FwShellBridge(HWND hwnd, flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd),
      taskbar_created_message_(::RegisterWindowMessageW(L"TaskbarCreated")) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.fastwindow.v5_reference_app_flutter/shell",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        this->HandleMethodCall(call, std::move(result));
      });
}

FwShellBridge::~FwShellBridge() {
  *alive_ = false;
  RemoveTray();
  ReleaseTaskbarList();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

bool FwShellBridge::EnsureTaskbarList() {
  if (taskbar_list_ != nullptr) {
    return true;
  }
  ITaskbarList* raw = nullptr;
  const HRESULT hr = ::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                        CLSCTX_INPROC_SERVER,
                                        IID_PPV_ARGS(&raw));
  if (FAILED(hr) || raw == nullptr) {
    return false;
  }
  if (FAILED(raw->HrInit())) {
    raw->Release();
    return false;
  }
  taskbar_list_ = raw;
  return true;
}

void FwShellBridge::ReleaseTaskbarList() {
  if (taskbar_list_ != nullptr) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
}

void FwShellBridge::ApplyTaskbarVisibility() {
  if (!EnsureTaskbarList()) {
    return;
  }
  if (skip_taskbar_) {
    taskbar_list_->DeleteTab(hwnd_);
  } else {
    taskbar_list_->AddTab(hwnd_);
  }
}

void FwShellBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "writeStdoutLine") {
    if (const auto* map = AsMap(call.arguments())) {
      if (const auto line = ReadStringField(*map, "line")) {
        WriteStdoutLineNative(*line);
      }
    }
    result->Success();
    return;
  }

  if (method == "getPhysicalBounds") {
    RECT rc = {};
    if (!::GetWindowRect(hwnd_, &rc)) {
      result->Success(flutter::EncodableValue());
      return;
    }
    flutter::EncodableMap map;
    map[flutter::EncodableValue("x")] =
        flutter::EncodableValue(static_cast<int32_t>(rc.left));
    map[flutter::EncodableValue("y")] =
        flutter::EncodableValue(static_cast<int32_t>(rc.top));
    map[flutter::EncodableValue("width")] =
        flutter::EncodableValue(static_cast<int32_t>(rc.right - rc.left));
    map[flutter::EncodableValue("height")] =
        flutter::EncodableValue(static_cast<int32_t>(rc.bottom - rc.top));
    result->Success(flutter::EncodableValue(map));
    return;
  }

  if (method == "setPhysicalBounds") {
    const auto* map = AsMap(call.arguments());
    if (!map) {
      result->Error("INVALID_ARGS", "Missing bounds map");
      return;
    }
    const auto x = ReadIntField(*map, "x");
    const auto y = ReadIntField(*map, "y");
    const auto width = ReadIntField(*map, "width");
    const auto height = ReadIntField(*map, "height");
    if (!x || !y || !width || !height) {
      result->Error("INVALID_ARGS", "Incomplete bounds map");
      return;
    }
    if (::IsZoomed(hwnd_) || ::IsIconic(hwnd_)) {
      WINDOWPLACEMENT wp = {};
      wp.length = sizeof(wp);
      if (::GetWindowPlacement(hwnd_, &wp)) {
        wp.rcNormalPosition.left = *x;
        wp.rcNormalPosition.top = *y;
        wp.rcNormalPosition.right = *x + *width;
        wp.rcNormalPosition.bottom = *y + *height;
        ::SetWindowPlacement(hwnd_, &wp);
      }
      result->Success();
      return;
    }
    ::SetWindowPos(hwnd_, nullptr, *x, *y, *width, *height,
                   SWP_NOZORDER | SWP_NOACTIVATE);
    // Re-apply once if moving across mixed-DPI monitors triggered WM_DPICHANGED
    // rescaling inside Win32Window::MessageHandler.
    RECT actual = {};
    if (::GetWindowRect(hwnd_, &actual)) {
      const int actual_w = actual.right - actual.left;
      const int actual_h = actual.bottom - actual.top;
      if (actual.left != *x || actual.top != *y || actual_w != *width ||
          actual_h != *height) {
        ::SetWindowPos(hwnd_, nullptr, *x, *y, *width, *height,
                       SWP_NOZORDER | SWP_NOACTIVATE);
      }
    }
    result->Success();
    return;
  }

  if (method == "getMonitorRects") {
    std::vector<MonitorEntry> entries;
    ::EnumDisplayMonitors(nullptr, nullptr, EnumMonitorProc,
                          reinterpret_cast<LPARAM>(&entries));
    std::stable_sort(entries.begin(), entries.end(),
                     [](const MonitorEntry& a, const MonitorEntry& b) {
                       return a.primary && !b.primary;
                     });
    flutter::EncodableList list;
    for (const auto& entry : entries) {
      flutter::EncodableMap item;
      item[flutter::EncodableValue("x")] =
          flutter::EncodableValue(static_cast<int32_t>(entry.x));
      item[flutter::EncodableValue("y")] =
          flutter::EncodableValue(static_cast<int32_t>(entry.y));
      item[flutter::EncodableValue("width")] =
          flutter::EncodableValue(static_cast<int32_t>(entry.width));
      item[flutter::EncodableValue("height")] =
          flutter::EncodableValue(static_cast<int32_t>(entry.height));
      list.push_back(flutter::EncodableValue(item));
    }
    result->Success(flutter::EncodableValue(list));
    return;
  }

  if (method == "hideOffscreenNoAnim") {
    if (!::IsZoomed(hwnd_)) {
      ::SetWindowPos(hwnd_, nullptr, kOffscreenCoord, kOffscreenCoord, 0, 0,
                     SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    }
    ::ShowWindow(hwnd_, SW_HIDE);
    result->Success();
    return;
  }

  if (method == "showAndFocus") {
    bool maximize = false;
    if (const auto* map = AsMap(call.arguments())) {
      maximize = ReadBoolField(*map, "maximize").value_or(false);
    }
    if (maximize) {
      ::ShowWindow(hwnd_, SW_SHOWMAXIMIZED);
    } else if (::IsIconic(hwnd_) || ::IsZoomed(hwnd_)) {
      ::ShowWindow(hwnd_, SW_RESTORE);
    } else {
      ::ShowWindow(hwnd_, SW_SHOW);
    }
    if (skip_taskbar_) {
      ApplyTaskbarVisibility();
    }
    ::SetForegroundWindow(hwnd_);
    HWND child = ::GetWindow(hwnd_, GW_CHILD);
    ::SetFocus(child ? child : hwnd_);
    result->Success();
    return;
  }

  if (method == "setAlwaysOnTop") {
    bool on_top = false;
    if (const auto* map = AsMap(call.arguments())) {
      on_top = ReadBoolField(*map, "value").value_or(false);
    }
    ::SetWindowPos(hwnd_, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success();
    return;
  }

  if (method == "setSkipTaskbar") {
    bool skip = false;
    if (const auto* map = AsMap(call.arguments())) {
      skip = ReadBoolField(*map, "value").value_or(false);
    }
    skip_taskbar_ = skip;
    ApplyTaskbarVisibility();
    result->Success();
    return;
  }

  if (method == "isVisible") {
    result->Success(flutter::EncodableValue(::IsWindowVisible(hwnd_) != FALSE));
    return;
  }

  if (method == "isFocused") {
    HWND fg = ::GetForegroundWindow();
    bool focused = (fg == hwnd_);
    if (!focused && fg != nullptr) {
      DWORD fg_pid = 0;
      ::GetWindowThreadProcessId(fg, &fg_pid);
      focused = (fg_pid != 0 && fg_pid == ::GetCurrentProcessId());
    }
    result->Success(flutter::EncodableValue(focused));
    return;
  }

  if (method == "isMinimized") {
    result->Success(flutter::EncodableValue(::IsIconic(hwnd_) != FALSE));
    return;
  }

  if (method == "isMaximized") {
    result->Success(flutter::EncodableValue(::IsZoomed(hwnd_) != FALSE));
    return;
  }

  if (method == "installTray") {
    std::wstring tooltip = tooltip_;
    std::wstring show_label = show_label_;
    std::wstring quit_label = quit_label_;
    if (const auto* map = AsMap(call.arguments())) {
      if (const auto t = ReadStringField(*map, "tooltip")) {
        tooltip = Utf8ToWide(*t);
      }
      if (const auto s = ReadStringField(*map, "showLabel")) {
        show_label = Utf8ToWide(*s);
      }
      if (const auto q = ReadStringField(*map, "quitLabel")) {
        quit_label = Utf8ToWide(*q);
      }
    }
    InstallTray(tooltip, show_label, quit_label);
    result->Success();
    return;
  }

  if (method == "removeTray") {
    RemoveTray();
    result->Success();
    return;
  }

  if (method == "destroyWindow") {
    RemoveTray();
    result->Success();
    ::PostMessageW(hwnd_, kDestroyWindowMessage, 0, 0);
    return;
  }

  result->NotImplemented();
}

void FwShellBridge::InstallTray(const std::wstring& tooltip,
                                const std::wstring& show_label,
                                const std::wstring& quit_label) {
  tooltip_ = tooltip;
  show_label_ = show_label;
  quit_label_ = quit_label;
  tray_desired_ = true;

  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr),
                          MAKEINTRESOURCEW(IDI_APP_ICON));
  wcsncpy_s(nid.szTip, tooltip.c_str(), _TRUNCATE);

  const DWORD op = tray_installed_ ? NIM_MODIFY : NIM_ADD;
  if (::Shell_NotifyIconW(op, &nid)) {
    tray_installed_ = true;
  }
}

void FwShellBridge::RemoveTray() {
  tray_desired_ = false;
  if (!tray_installed_) return;
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_installed_ = false;
}

void FwShellBridge::ShowTrayContextMenu() {
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, kMenuIdShow, show_label_.c_str());
  ::AppendMenuW(menu, MF_STRING, kMenuIdQuit, quit_label_.c_str());

  const auto alive = alive_;
  POINT pt = {};
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(hwnd_);
  const UINT cmd = ::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, pt.x, pt.y, 0,
      hwnd_, nullptr);
  ::DestroyMenu(menu);

  if (!*alive) return;
  ::PostMessageW(hwnd_, WM_NULL, 0, 0);
  if (cmd == kMenuIdShow && channel_) {
    channel_->InvokeMethod("onTrayShow", nullptr);
  } else if (cmd == kMenuIdQuit && channel_) {
    channel_->InvokeMethod("onTrayQuit", nullptr);
  }
}

std::optional<LRESULT> FwShellBridge::HandleWindowMessage(
    HWND, UINT message, WPARAM, LPARAM lparam) {
  if (message == kDestroyWindowMessage) {
    ::DestroyWindow(hwnd_);
    return 0;
  }
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    ReleaseTaskbarList();
    if (skip_taskbar_) {
      ApplyTaskbarVisibility();
    }
    if (tray_desired_) {
      tray_installed_ = false;
      InstallTray(tooltip_, show_label_, quit_label_);
    }
    return 0;
  }
  if (message != kTrayCallbackMessage) {
    return std::nullopt;
  }
  const UINT event = LOWORD(static_cast<DWORD>(lparam));
  if (event == WM_LBUTTONUP && channel_) {
    channel_->InvokeMethod("onTrayShow", nullptr);
    return 0;
  }
  if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
    ShowTrayContextMenu();
    return 0;
  }
  return 0;
}
