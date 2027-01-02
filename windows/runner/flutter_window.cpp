#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayCallbackMessage = WM_APP + 0x42;

constexpr UINT kCmdTrayShow = 41001;
constexpr UINT kCmdTrayToggle = 41002;
constexpr UINT kCmdTrayPrev = 41003;
constexpr UINT kCmdTrayNext = 41004;
constexpr UINT kCmdTrayRewind15 = 41005;
constexpr UINT kCmdTrayFf15 = 41006;
constexpr UINT kCmdTrayLike = 41007;
constexpr UINT kCmdTrayExit = 41008;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), needed);
  return wide;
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

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  taskbar_created_msg_ = RegisterWindowMessageW(L"TaskbarCreated");
  SetupTrayChannel();
  InstallTrayIcon();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  tray_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetupTrayChannel() {
  tray_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.gurara.flowmusic/windows_tray",
          &flutter::StandardMethodCodec::GetInstance());

  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "updateTray") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args != nullptr) {
            auto read_bool = [&](const char* key, bool fallback) {
              auto it = args->find(flutter::EncodableValue(key));
              if (it != args->end()) {
                if (const auto* b = std::get_if<bool>(&it->second)) {
                  return *b;
                }
              }
              return fallback;
            };
            auto read_str = [&](const char* key) {
              auto it = args->find(flutter::EncodableValue(key));
              if (it != args->end()) {
                if (const auto* s = std::get_if<std::string>(&it->second)) {
                  return Utf8ToWide(*s);
                }
              }
              return std::wstring();
            };

            close_to_tray_ = read_bool("closeToTray", true);
            has_track_ = read_bool("hasTrack", false);
            is_playing_ = read_bool("isPlaying", false);
            is_spoken_ = read_bool("isSpoken", false);
            is_liked_ = read_bool("isLiked", false);
            track_title_ = read_str("title");
            track_subtitle_ = read_str("subtitle");
            UpdateTrayTooltip();
          }
          result->Success();
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::InstallTrayIcon() {
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  ZeroMemory(&nid_, sizeof(nid_));
  nid_.cbSize = sizeof(NOTIFYICONDATAW);
  nid_.hWnd = hwnd;
  nid_.uID = 1;
  nid_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid_.uCallbackMessage = kTrayCallbackMessage;
  nid_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(nid_.szTip, L"流光音乐 · FlowMusic", _TRUNCATE);

  if (tray_installed_) {
    Shell_NotifyIconW(NIM_MODIFY, &nid_);
  } else {
    tray_installed_ = Shell_NotifyIconW(NIM_ADD, &nid_) == TRUE;
  }
  UpdateTrayTooltip();
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_installed_) {
    return;
  }
  Shell_NotifyIconW(NIM_DELETE, &nid_);
  tray_installed_ = false;
}

void FlutterWindow::UpdateTrayTooltip() {
  if (!tray_installed_) {
    return;
  }
  std::wstring tip = L"流光音乐";
  if (has_track_ && !track_title_.empty()) {
    tip += is_playing_ ? L" · 正在播放\n" : L" · 已暂停\n";
    tip += track_title_;
    if (!track_subtitle_.empty()) {
      tip += L" - ";
      tip += track_subtitle_;
    }
  } else {
    tip += L" · FlowMusic";
  }
  wcsncpy_s(nid_.szTip, tip.c_str(), _TRUNCATE);
  nid_.uFlags = NIF_TIP;
  Shell_NotifyIconW(NIM_MODIFY, &nid_);
}

void FlutterWindow::RestoreMainWindow(HWND hwnd) {
  if (!hwnd) {
    return;
  }
  if (!IsWindowVisible(hwnd)) {
    ShowWindow(hwnd, SW_SHOW);
  }
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  }
  SetForegroundWindow(hwnd);
}

void FlutterWindow::SendTrayAction(const char* action) {
  if (!tray_channel_) {
    return;
  }
  tray_channel_->InvokeMethod(
      "onTrayAction",
      std::make_unique<flutter::EncodableValue>(std::string(action)));
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) {
    return;
  }

  if (has_track_ && !track_title_.empty()) {
    std::wstring header = track_title_;
    if (!track_subtitle_.empty()) {
      header += L" · ";
      header += track_subtitle_;
    }
    if (header.size() > 42) {
      header = header.substr(0, 41) + L"…";
    }
    AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, header.c_str());
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  }

  AppendMenuW(menu, MF_STRING, kCmdTrayShow, L"打开流光音乐主窗口");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);

  const UINT track_flag = has_track_ ? MF_STRING : (MF_STRING | MF_GRAYED);
  AppendMenuW(menu, track_flag, kCmdTrayToggle,
              is_playing_ ? L"暂停播放" : L"继续播放");

  if (is_spoken_) {
    AppendMenuW(menu, track_flag, kCmdTrayRewind15, L"快退 15 秒");
    AppendMenuW(menu, track_flag, kCmdTrayFf15, L"快进 15 秒");
    AppendMenuW(menu, track_flag, kCmdTrayNext, L"下一集");
  } else {
    AppendMenuW(menu, track_flag, kCmdTrayPrev, L"上一首");
    AppendMenuW(menu, track_flag, kCmdTrayNext, L"下一首");
    AppendMenuW(menu, track_flag, kCmdTrayLike,
                is_liked_ ? L"♥ 取消红心喜欢" : L"♡ 加入红心喜欢");
  }

  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdTrayExit, L"彻底退出");

  POINT cursor{};
  GetCursorPos(&cursor);
  SetForegroundWindow(hwnd);
  const UINT chosen = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, cursor.x, cursor.y,
      0, hwnd, nullptr);
  PostMessage(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);

  switch (chosen) {
    case kCmdTrayShow:
      RestoreMainWindow(hwnd);
      break;
    case kCmdTrayToggle:
      SendTrayAction("toggle");
      break;
    case kCmdTrayPrev:
      SendTrayAction("prev");
      break;
    case kCmdTrayNext:
      SendTrayAction("next");
      break;
    case kCmdTrayRewind15:
      SendTrayAction("rewind15");
      break;
    case kCmdTrayFf15:
      SendTrayAction("ff15");
      break;
    case kCmdTrayLike:
      SendTrayAction("like");
      break;
    case kCmdTrayExit:
      SendTrayAction("beforeExit");
      force_exit_ = true;
      PostMessage(hwnd, WM_CLOSE, 0, 0);
      break;
    default:
      break;
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    tray_installed_ = false;
    InstallTrayIcon();
    return 0;
  }

  if (message == kTrayCallbackMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        RestoreMainWindow(hwnd);
        return 0;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        ShowTrayContextMenu(hwnd);
        return 0;
    }
    return 0;
  }

  if (message == WM_CLOSE && close_to_tray_ && !force_exit_ &&
      tray_installed_) {
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }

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
