#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

// Hosts the Flutter view and manages the native Windows notification-area tray.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupTrayChannel();
  void InstallTrayIcon();
  void RemoveTrayIcon();
  void UpdateTrayTooltip();
  void ShowTrayContextMenu(HWND hwnd);
  void RestoreMainWindow(HWND hwnd);
  void SendTrayAction(const char* action);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      tray_channel_;

  NOTIFYICONDATAW nid_{};
  bool tray_installed_ = false;
  bool close_to_tray_ = true;
  bool force_exit_ = false;
  bool has_track_ = false;
  bool is_playing_ = false;
  bool is_spoken_ = false;
  bool is_liked_ = false;
  std::wstring track_title_;
  std::wstring track_subtitle_;
  UINT taskbar_created_msg_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
