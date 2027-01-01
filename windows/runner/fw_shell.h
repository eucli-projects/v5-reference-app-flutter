#ifndef RUNNER_FW_SHELL_H_
#define RUNNER_FW_SHELL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <shobjidl.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

// FastWindow Win32 native shell bridge:
// handles raw stdout pipe output, standalone tray icon, COM ITaskbarList
// taskbar visibility (preserving standard titlebar & Alt+Tab), mixed-DPI safe
// physical pixel bounds, multi-monitor queries, and safe async teardown.
class FwShellBridge {
 public:
  FwShellBridge(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~FwShellBridge();

  FwShellBridge(const FwShellBridge&) = delete;
  FwShellBridge& operator=(const FwShellBridge&) = delete;

  std::optional<LRESULT> HandleWindowMessage(HWND hwnd, UINT message,
                                             WPARAM wparam, LPARAM lparam);

  void RemoveTray();

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void InstallTray(const std::wstring& tooltip, const std::wstring& show_label,
                   const std::wstring& quit_label);
  void ShowTrayContextMenu();
  bool EnsureTaskbarList();
  void ReleaseTaskbarList();
  void ApplyTaskbarVisibility();

  HWND hwnd_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
  ITaskbarList* taskbar_list_ = nullptr;
  UINT taskbar_created_message_ = 0;
  bool skip_taskbar_ = false;
  bool tray_desired_ = false;
  bool tray_installed_ = false;
  std::wstring tooltip_ = L"v5 Reference App Flutter";
  std::wstring show_label_ = L"\x663E\x793A\x7A97\x53E3";
  std::wstring quit_label_ = L"\x9000\x51FA";
};

#endif  // RUNNER_FW_SHELL_H_
