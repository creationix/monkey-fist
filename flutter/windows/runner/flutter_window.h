#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <xaudio2.h>

#include <deque>
#include <map>
#include <memory>
#include <string>
#include <optional>
#include <vector>

#include "win32_window.h"

// The `monkey_fist/music` channel (MainActivity.kt on Android, AppDelegate.swift
// on iOS): plays the synthesized bars, 22.05 kHz mono 16-bit PCM, through
// XAudio2. A write is answered once the bar before it has played, so one bar
// plays while the next waits.
class MusicStream : public IXAudio2VoiceCallback {
 public:
  // Finished bars are reported to |window| as kPlayed messages.
  static constexpr UINT kPlayed = WM_APP + 1;
  explicit MusicStream(HWND window) : window_(window) {}
  ~MusicStream();
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  // A bar of |session| finished playing (on the window's thread).
  void Played(int64_t session);

  // IXAudio2VoiceCallback, on XAudio2's thread.
  void STDMETHODCALLTYPE OnBufferEnd(void* context) override;
  void STDMETHODCALLTYPE OnVoiceProcessingPassStart(UINT32) override {}
  void STDMETHODCALLTYPE OnVoiceProcessingPassEnd() override {}
  void STDMETHODCALLTYPE OnStreamEnd() override {}
  void STDMETHODCALLTYPE OnBufferStart(void*) override {}
  void STDMETHODCALLTYPE OnLoopEnd(void*) override {}
  void STDMETHODCALLTYPE OnVoiceError(void*, HRESULT) override {}

 private:
  void Stop(std::optional<int64_t> session);

  HWND window_;
  IXAudio2* audio_ = nullptr;
  IXAudio2MasteringVoice* master_ = nullptr;
  IXAudio2SourceVoice* voice_ = nullptr;
  int64_t session_ = -1;
  std::deque<std::vector<uint8_t>> queued_;  // bars XAudio2 is still reading
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> waiting_;
};

// The `monkey_fist/sfx` channel (lib/ui/audio.dart): sound effects from memory
// through XAudio2, which start at once where a media player would start late.
// `load` keeps a clip's 22.05 kHz mono 16-bit samples by name, `play` plays one
// on the next of eight voices, and `forget` drops clips of old chords.
class Effects {
 public:
  ~Effects();
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

 private:
  bool Ready();

  IXAudio2* audio_ = nullptr;
  IXAudio2MasteringVoice* master_ = nullptr;
  IXAudio2SourceVoice* voices_[8] = {};
  size_t next_ = 0;
  std::map<std::string, std::vector<uint8_t>> clips_;
  // Forgotten clips, freed at the next forget: long after a voice last read them.
  std::vector<std::vector<uint8_t>> retired_;
};

// A window that hosts a Flutter view, with fullscreen (lib/ui/desktop_window.dart),
// music and sound effects.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Fills the monitor without a frame, or puts the window back as it was.
  void ToggleFullscreen();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> music_channel_;
  std::unique_ptr<MusicStream> music_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> effects_channel_;
  std::unique_ptr<Effects> effects_;
  bool fullscreen_ = false;
  WINDOWPLACEMENT placement_ = {sizeof(WINDOWPLACEMENT)};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
