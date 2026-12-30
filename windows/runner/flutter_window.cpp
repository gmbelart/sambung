#include "flutter_window.h"

#include <windows.h>
#include <wincred.h>

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr wchar_t kSecretTarget[] = L"dev.sambung.sambung/kunci-brankas";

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
  RegisterSecretChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  secret_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::RegisterSecretChannel() {
  secret_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "sambung/kunci",
          &flutter::StandardMethodCodec::GetInstance());

  secret_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        const std::string& method = call.method_name();

        if (method == "exists") {
          PCREDENTIALW cred = nullptr;
          if (CredReadW(kSecretTarget, CRED_TYPE_GENERIC, 0, &cred)) {
            CredFree(cred);
            result->Success(flutter::EncodableValue(true));
          } else if (GetLastError() == ERROR_NOT_FOUND) {
            result->Success(flutter::EncodableValue(false));
          } else {
            result->Error("tidak_tersedia",
                          "Gagal memeriksa Windows Credential Manager.");
          }
          return;
        }

        if (method == "read") {
          PCREDENTIALW cred = nullptr;
          if (!CredReadW(kSecretTarget, CRED_TYPE_GENERIC, 0, &cred)) {
            if (GetLastError() == ERROR_NOT_FOUND) {
              result->Success(flutter::EncodableValue());
            } else {
              result->Error("tidak_tersedia",
                            "Gagal membaca dari Windows Credential Manager.");
            }
            return;
          }
          std::string value;
          if (cred->CredentialBlob && cred->CredentialBlobSize > 0) {
            value.assign(reinterpret_cast<const char*>(cred->CredentialBlob),
                         cred->CredentialBlobSize);
          }
          CredFree(cred);
          result->Success(flutter::EncodableValue(value));
          return;
        }

        if (method == "write") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("tidak_tersedia", "Argumen tidak valid.");
            return;
          }
          const auto it = args->find(flutter::EncodableValue("value"));
          if (it == args->end()) {
            result->Error("tidak_tersedia", "Nilai tidak ditemukan.");
            return;
          }
          const auto* value = std::get_if<std::string>(&it->second);
          if (!value || value->size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
            result->Error("tidak_tersedia", "Nilai tidak valid.");
            return;
          }

          // Salin ke buffer non-const agar field LPWSTR/LPBYTE bebas const_cast.
          std::wstring target(kSecretTarget);
          std::wstring user(L"kunci-brankas");
          std::wstring comment(L"Sambung: vault key");
          std::string bytes(*value);

          CREDENTIALW cred = {};
          cred.Type = CRED_TYPE_GENERIC;
          cred.TargetName = target.data();
          cred.Comment = comment.data();
          cred.CredentialBlobSize = static_cast<DWORD>(bytes.size());
          cred.CredentialBlob =
              bytes.empty() ? nullptr : reinterpret_cast<LPBYTE>(bytes.data());
          cred.Persist = CRED_PERSIST_LOCAL_MACHINE;
          cred.UserName = user.data();

          if (!CredWriteW(&cred, 0)) {
            result->Error("tidak_tersedia",
                          "Gagal menyimpan ke Windows Credential Manager.");
            return;
          }
          result->Success();
          return;
        }

        if (method == "clear") {
          if (CredDeleteW(kSecretTarget, CRED_TYPE_GENERIC, 0) ||
              GetLastError() == ERROR_NOT_FOUND) {
            result->Success();
          } else {
            result->Error("tidak_tersedia",
                          "Gagal menghapus dari Windows Credential Manager.");
          }
          return;
        }

        result->NotImplemented();
      });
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
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
