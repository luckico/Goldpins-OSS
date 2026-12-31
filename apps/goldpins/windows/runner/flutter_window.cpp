#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <ole2.h>
#include <shellapi.h>

#include <atomic>
#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

// OLE IDropTarget that forwards Explorer file drag-and-drop events to
// FlutterWindow.
class FileDropTarget final : public IDropTarget {
 public:
  explicit FileDropTarget(FlutterWindow* owner) : owner_(owner) {}

  void Detach() { owner_ = nullptr; }

  // IUnknown:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (!ppv_object) return E_POINTER;
    if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IDropTarget)) {
      *ppv_object = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppv_object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(++ref_count_);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = static_cast<ULONG>(--ref_count_);
    if (count == 0) {
      delete this;
    }
    return count;
  }

  // IDropTarget:
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data_obj, DWORD /*key_state*/,
                                      POINTL /*pt*/, DWORD* effect) override {
    has_files_ = HasFiles(data_obj);
    if (effect) {
      *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }
    if (has_files_ && owner_) {
      owner_->OnDropHover(true);
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD /*key_state*/, POINTL /*pt*/,
                                     DWORD* effect) override {
    if (effect) {
      *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (has_files_ && owner_) {
      owner_->OnDropHover(false);
    }
    has_files_ = false;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data_obj, DWORD /*key_state*/,
                                 POINTL /*pt*/, DWORD* effect) override {
    if (owner_) {
      owner_->OnDropHover(false);
    }
    has_files_ = false;

    std::vector<std::string> paths;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg = {};
    if (data_obj && SUCCEEDED(data_obj->GetData(&fmt, &stg))) {
      HDROP hdrop = static_cast<HDROP>(::GlobalLock(stg.hGlobal));
      if (hdrop) {
        UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
        paths.reserve(count);
        for (UINT i = 0; i < count; ++i) {
          UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
          if (len == 0) continue;
          std::wstring wide(len + 1, L'\0');
          if (::DragQueryFileW(hdrop, i, wide.data(), len + 1) > 0) {
            std::string utf8 = Utf8FromUtf16(wide.c_str());
            if (!utf8.empty()) {
              paths.push_back(std::move(utf8));
            }
          }
        }
        ::GlobalUnlock(stg.hGlobal);
      }
      ::ReleaseStgMedium(&stg);
    }

    if (effect) {
      *effect = paths.empty() ? DROPEFFECT_NONE : DROPEFFECT_COPY;
    }
    if (!paths.empty() && owner_) {
      owner_->OnFilesDropped(std::move(paths));
    }
    return S_OK;
  }

 private:
  static bool HasFiles(IDataObject* data_obj) {
    if (!data_obj) return false;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    return data_obj->QueryGetData(&fmt) == S_OK;
  }

  std::atomic<long> ref_count_{1};
  FlutterWindow* owner_;
  bool has_files_ = false;
};

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::OnDropHover(bool active) {
  if (!incoming_channel_) return;
  incoming_channel_->InvokeMethod(
      "dropHover", std::make_unique<flutter::EncodableValue>(active));
}

void FlutterWindow::OnFilesDropped(std::vector<std::string> paths) {
  for (auto& path : paths) {
    pending_incoming_files_.push_back(std::move(path));
  }
  if (incoming_channel_) {
    incoming_channel_->InvokeMethod("incomingFilesAvailable", nullptr);
  }
}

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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.luckico.goldpins/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "setAppearance") {
          const auto* mode = std::get_if<std::string>(call.arguments());
          if (mode && *mode == "light") {
            SetAppearanceMode(AppearanceMode::kLight);
          } else if (mode && *mode == "dark") {
            SetAppearanceMode(AppearanceMode::kDark);
          } else {
            SetAppearanceMode(AppearanceMode::kSystem);
          }
          result->Success();
          return;
        }
        result->NotImplemented();
      });

  incoming_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.luckico.goldpins/windows_incoming",
          &flutter::StandardMethodCodec::GetInstance());
  incoming_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "takeIncomingFiles") {
          flutter::EncodableList list;
          list.reserve(pending_incoming_files_.size());
          for (const auto& path : pending_incoming_files_) {
            list.emplace_back(path);
          }
          pending_incoming_files_.clear();
          result->Success(flutter::EncodableValue(std::move(list)));
          return;
        }
        result->NotImplemented();
      });

  HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(view_hwnd);

  drop_target_ = new FileDropTarget(this);
  if (SUCCEEDED(::RegisterDragDrop(view_hwnd, drop_target_))) {
    drop_target_hwnd_ = view_hwnd;
  } else {
    drop_target_->Detach();
    drop_target_->Release();
    drop_target_ = nullptr;
  }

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
  if (drop_target_hwnd_ != nullptr) {
    ::RevokeDragDrop(drop_target_hwnd_);
    drop_target_hwnd_ = nullptr;
  }
  if (drop_target_ != nullptr) {
    drop_target_->Detach();
    drop_target_->Release();
    drop_target_ = nullptr;
  }
  incoming_channel_ = nullptr;
  window_channel_ = nullptr;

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
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
