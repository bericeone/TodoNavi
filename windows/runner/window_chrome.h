#ifndef RUNNER_WINDOW_CHROME_H_
#define RUNNER_WINDOW_CHROME_H_

#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>

// Extends the Flutter view into the title area while retaining the system frame
// behavior for resize, drag, maximize, and Windows Snap.
class WindowChrome {
 public:
  void Initialize(HWND window, HWND view, flutter::BinaryMessenger* messenger);
  void Reset();

  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  struct Layout {
    double height;
    double button_top;
    double button_right;
    double button_width;
    double drag_start;
  };

  bool Configure(const flutter::EncodableValue* arguments);
  LRESULT HitTest(LPARAM position) const;
  void UpdateMaximizeHover(bool hovered);
  bool ToggleMaximize();

  static LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wparam,
                                    LPARAM lparam, UINT_PTR id, DWORD_PTR data);

  HWND window_ = nullptr;
  HWND view_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  Layout layout_{};
  bool enabled_ = false;
  bool maximized_ = false;
  bool maximize_hovered_ = false;
  bool maximize_pressed_ = false;
};

#endif  // RUNNER_WINDOW_CHROME_H_
