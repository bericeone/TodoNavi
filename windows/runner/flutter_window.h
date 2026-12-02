#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>
#include <oleidl.h>

#include <memory>
#include <string>

#include "sound_player.h"
#include "win32_window.h"
#include "window_chrome.h"

// A window that does nothing but host a Flutter view.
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
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      file_dialog_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_theme_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      activation_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      spell_check_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      file_drop_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      widget_preview_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      sound_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_attention_channel_;
  SoundPlayer sound_player_;
  WindowChrome window_chrome_;
  IDropTarget* file_drop_target_ = nullptr;
  HWND file_drop_window_ = nullptr;
  bool file_drop_available_ = false;
  std::string pending_activation_;
  bool activation_ready_ = false;
  void DeliverActivation();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
