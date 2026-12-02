#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// An argument of a method call's map, if it is there.
const flutter::EncodableValue* Argument(
    const flutter::MethodCall<flutter::EncodableValue>& call, const char* name) {
  const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!map) return nullptr;
  auto found = map->find(flutter::EncodableValue(name));
  return found == map->end() ? nullptr : &found->second;
}

int64_t IntArgument(const flutter::MethodCall<flutter::EncodableValue>& call,
                    const char* name) {
  const auto* value = Argument(call, name);
  return value ? value->LongValue() : -1;
}

double DoubleArgument(const flutter::MethodCall<flutter::EncodableValue>& call,
                      const char* name, double fallback) {
  const auto* value = Argument(call, name);
  const auto* number = value ? std::get_if<double>(value) : nullptr;
  return number ? *number : fallback;
}

}  // namespace

MusicStream::~MusicStream() {
  Stop(std::nullopt);
  if (master_) master_->DestroyVoice();
  if (audio_) audio_->Release();
}

void MusicStream::Handle(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const int64_t id = IntArgument(call, "id");
  if (method == "start") {
    Stop(std::nullopt);
    if (!audio_ && (FAILED(XAudio2Create(&audio_, 0, XAUDIO2_DEFAULT_PROCESSOR)) ||
                    FAILED(audio_->CreateMasteringVoice(&master_)))) {
      result->Error("music", "XAudio2 is unavailable");
      return;
    }
    WAVEFORMATEX format = {};
    format.wFormatTag = WAVE_FORMAT_PCM;
    format.nChannels = 1;
    format.nSamplesPerSec = 22050;
    format.wBitsPerSample = 16;
    format.nBlockAlign = 2;
    format.nAvgBytesPerSec = 22050 * 2;
    if (FAILED(audio_->CreateSourceVoice(&voice_, &format, 0,
                                         XAUDIO2_DEFAULT_FREQ_RATIO, this))) {
      voice_ = nullptr;
      result->Error("music", "XAudio2 refused the voice");
      return;
    }
    voice_->SetVolume(static_cast<float>(DoubleArgument(call, "volume", 0.55)));
    voice_->Start(0);
    session_ = id;
    result->Success();
  } else if (method == "write") {
    const auto* value = Argument(call, "pcm");
    const auto* pcm = value ? std::get_if<std::vector<uint8_t>>(value) : nullptr;
    if (id != session_ || !voice_ || !pcm || pcm->size() < 2) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    queued_.push_back(*pcm);
    XAUDIO2_BUFFER buffer = {};
    buffer.AudioBytes = static_cast<UINT32>(queued_.back().size());
    buffer.pAudioData = queued_.back().data();
    buffer.pContext = reinterpret_cast<void*>(static_cast<intptr_t>(session_));
    if (FAILED(voice_->SubmitSourceBuffer(&buffer))) {
      queued_.pop_back();
      result->Success(flutter::EncodableValue(false));
      return;
    }
    if (queued_.size() < 2) {
      result->Success(flutter::EncodableValue(true));
    } else {
      waiting_ = std::move(result);
    }
  } else if (method == "volume") {
    if (id == session_ && voice_) {
      voice_->SetVolume(static_cast<float>(DoubleArgument(call, "volume", 0)));
    }
    result->Success();
  } else if (method == "stop") {
    Stop(id);
    result->Success();
  } else {
    result->NotImplemented();
  }
}

Effects::~Effects() {
  for (auto* voice : voices_) {
    if (voice) voice->DestroyVoice();
  }
  if (master_) master_->DestroyVoice();
  if (audio_) audio_->Release();
}

bool Effects::Ready() {
  if (voices_[0]) return true;
  if (!audio_ && (FAILED(XAudio2Create(&audio_, 0, XAUDIO2_DEFAULT_PROCESSOR)) ||
                  FAILED(audio_->CreateMasteringVoice(&master_)))) {
    return false;
  }
  WAVEFORMATEX format = {};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = 1;
  format.nSamplesPerSec = 22050;
  format.wBitsPerSample = 16;
  format.nBlockAlign = 2;
  format.nAvgBytesPerSec = 22050 * 2;
  for (auto*& voice : voices_) {
    if (FAILED(audio_->CreateSourceVoice(&voice, &format))) {
      voice = nullptr;
      return false;
    }
    voice->Start(0);
  }
  return true;
}

void Effects::Handle(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* key_value = Argument(call, "key");
  const auto* key = key_value ? std::get_if<std::string>(key_value) : nullptr;
  if (method == "load") {
    const auto* value = Argument(call, "pcm");
    const auto* pcm = value ? std::get_if<std::vector<uint8_t>>(value) : nullptr;
    if (key && pcm) clips_.emplace(*key, *pcm);
    result->Success();
  } else if (method == "play") {
    auto clip = key ? clips_.find(*key) : clips_.end();
    if (clip != clips_.end() && clip->second.size() >= 2 && Ready()) {
      IXAudio2SourceVoice* voice = voices_[next_];
      next_ = (next_ + 1) % 8;
      voice->FlushSourceBuffers();
      XAUDIO2_BUFFER buffer = {};
      buffer.AudioBytes = static_cast<UINT32>(clip->second.size());
      buffer.pAudioData = clip->second.data();
      buffer.Flags = XAUDIO2_END_OF_STREAM;
      voice->SetVolume(static_cast<float>(DoubleArgument(call, "volume", 1)));
      voice->SubmitSourceBuffer(&buffer);
    }
    result->Success();
  } else if (method == "forget") {
    retired_.clear();
    if (const auto* keys = std::get_if<flutter::EncodableList>(call.arguments())) {
      for (const auto& item : *keys) {
        const auto* name = std::get_if<std::string>(&item);
        auto clip = name ? clips_.find(*name) : clips_.end();
        if (clip == clips_.end()) continue;
        retired_.push_back(std::move(clip->second));
        clips_.erase(clip);
      }
    }
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void STDMETHODCALLTYPE MusicStream::OnBufferEnd(void* context) {
  PostMessage(window_, kPlayed,
              static_cast<WPARAM>(reinterpret_cast<intptr_t>(context)), 0);
}

void MusicStream::Played(int64_t session) {
  if (session != session_ || queued_.empty()) return;
  queued_.pop_front();
  if (queued_.size() < 2 && waiting_) {
    waiting_->Success(flutter::EncodableValue(true));
    waiting_ = nullptr;
  }
}

void MusicStream::Stop(std::optional<int64_t> session) {
  if (session && *session != session_) return;
  session_ = -1;
  if (voice_) {
    voice_->Stop(0);
    voice_->FlushSourceBuffers();
    voice_->DestroyVoice();  // waits for XAudio2 to let go of the bars
    voice_ = nullptr;
  }
  queued_.clear();
  if (waiting_) {
    waiting_->Success(flutter::EncodableValue(false));
    waiting_ = nullptr;
  }
}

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

  auto* messenger = flutter_controller_->engine()->messenger();
  const auto& codec = flutter::StandardMethodCodec::GetInstance();
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "monkey_fist/window", &codec);
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "toggleFullscreen") return result->NotImplemented();
    ToggleFullscreen();
    result->Success();
  });
  music_ = std::make_unique<MusicStream>(GetHandle());
  music_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "monkey_fist/music", &codec);
  music_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    music_->Handle(call, std::move(result));
  });
  effects_ = std::make_unique<Effects>();
  effects_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "monkey_fist/sfx", &codec);
  effects_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    effects_->Handle(call, std::move(result));
  });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ToggleFullscreen() {
  HWND window = GetHandle();
  LONG style = GetWindowLong(window, GWL_STYLE);
  if (!fullscreen_) {
    MONITORINFO monitor = {sizeof(monitor)};
    if (!GetWindowPlacement(window, &placement_) ||
        !GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor)) {
      return;
    }
    SetWindowLong(window, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
    const RECT& r = monitor.rcMonitor;
    SetWindowPos(window, HWND_TOP, r.left, r.top, r.right - r.left, r.bottom - r.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLong(window, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
    SetWindowPlacement(window, &placement_);
    SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
  }
  fullscreen_ = !fullscreen_;
  window_channel_->InvokeMethod(
      "fullscreen", std::make_unique<flutter::EncodableValue>(fullscreen_));
}

void FlutterWindow::OnDestroy() {
  effects_channel_ = nullptr;
  effects_ = nullptr;
  music_channel_ = nullptr;
  music_ = nullptr;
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
    case MusicStream::kPlayed:
      if (music_) music_->Played(static_cast<int64_t>(static_cast<intptr_t>(wparam)));
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
