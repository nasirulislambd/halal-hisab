#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <UserConsentVerifierInterop.h>
#include <wtsapi32.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <optional>
#include <string>
#include <thread>

#include "flutter/generated_plugin_registrant.h"

namespace {

namespace wscui = winrt::Windows::Security::Credentials::UI;

// Posted back to the window when a Windows Hello call has finished on its worker thread
// (Flutter must get the answer on the window's own thread).
constexpr UINT kHelloCheckDone = WM_APP + 0x51;
constexpr UINT kHelloUnlockDone = WM_APP + 0x52;

// kHelloUnlockDone values
constexpr WPARAM kUnlockOk = 0;
constexpr WPARAM kUnlockCanceled = 1;
constexpr WPARAM kUnlockUnavailable = 2;

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return std::wstring();
  int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(n, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), n);
  return out;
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  lock_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "halal_hisab/lock",
      &flutter::StandardMethodCodec::GetInstance());
  lock_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleLockCall(call, std::move(result));
      });

  // Tell the app when Windows itself is locked (Windows key + L, sleep, switching user),
  // so the app lock closes the app too.
  ::WTSRegisterSessionNotification(GetHandle(), NOTIFY_FOR_THIS_SESSION);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::HandleLockCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  HWND hwnd = GetHandle();
  if (call.method_name() == "canUnlock") {
    if (pending_check_) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    pending_check_ = std::move(result);
    std::thread([hwnd]() {
      bool available = false;
      try {
        winrt::init_apartment(winrt::apartment_type::multi_threaded);
        available = wscui::UserConsentVerifier::CheckAvailabilityAsync().get() ==
                    wscui::UserConsentVerifierAvailability::Available;
      } catch (...) {
        available = false;
      }
      ::PostMessage(hwnd, kHelloCheckDone, available ? 1 : 0, 0);
    }).detach();
    return;
  }
  if (call.method_name() == "unlock") {
    if (pending_unlock_) {
      result->Success(flutter::EncodableValue(std::string("busy")));
      return;
    }
    std::wstring title = L"Halal Hisab";
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue(std::string("title")));
      if (it != args->end()) {
        if (const auto* t = std::get_if<std::string>(&it->second)) title = Utf8ToWide(*t);
      }
    }
    pending_unlock_ = std::move(result);
    std::thread([hwnd, title]() {
      WPARAM status = kUnlockUnavailable;
      try {
        winrt::init_apartment(winrt::apartment_type::multi_threaded);
        if (wscui::UserConsentVerifier::CheckAvailabilityAsync().get() ==
            wscui::UserConsentVerifierAvailability::Available) {
          auto interop = winrt::get_activation_factory<wscui::UserConsentVerifier,
                                                       IUserConsentVerifierInterop>();
          winrt::Windows::Foundation::IAsyncOperation<wscui::UserConsentVerificationResult> op{nullptr};
          winrt::check_hresult(interop->RequestVerificationForWindowAsync(
              hwnd, reinterpret_cast<HSTRING>(winrt::get_abi(winrt::hstring(title))),
              winrt::guid_of<decltype(op)>(), winrt::put_abi(op)));
          status = op.get() == wscui::UserConsentVerificationResult::Verified ? kUnlockOk
                                                                               : kUnlockCanceled;
        }
      } catch (...) {
        status = kUnlockCanceled;
      }
      ::PostMessage(hwnd, kHelloUnlockDone, status, 0);
    }).detach();
    return;
  }
  result->NotImplemented();
}

void FlutterWindow::OnDestroy() {
  if (GetHandle() != nullptr) ::WTSUnRegisterSessionNotification(GetHandle());
  lock_channel_ = nullptr;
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
    case WM_WTSSESSION_CHANGE:
      if (wparam == WTS_SESSION_LOCK && lock_channel_) {
        lock_channel_->InvokeMethod("sessionLocked", nullptr);
      }
      break;
    case kHelloCheckDone:
      if (pending_check_) {
        pending_check_->Success(flutter::EncodableValue(wparam == 1));
        pending_check_ = nullptr;
      }
      return 0;
    case kHelloUnlockDone:
      if (pending_unlock_) {
        const char* text = wparam == kUnlockOk         ? "ok"
                           : wparam == kUnlockCanceled ? "canceled"
                                                       : "unavailable";
        pending_unlock_->Success(flutter::EncodableValue(std::string(text)));
        pending_unlock_ = nullptr;
      }
      return 0;
    case WM_GETMINMAXINFO: {
      // Not smaller than a phone-sized window (scaled for the screen's DPI).
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      UINT dpi = ::GetDpiForWindow(hwnd);
      info->ptMinTrackSize.x = ::MulDiv(400, dpi, 96);
      info->ptMinTrackSize.y = ::MulDiv(600, dpi, 96);
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
