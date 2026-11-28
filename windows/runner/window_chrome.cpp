#include "window_chrome.h"

#include <commctrl.h>
#include <windowsx.h>

#include <flutter/standard_method_codec.h>

#include <cmath>

namespace {

constexpr UINT_PTR kChromeViewSubclass = 0x544F444F;

int Scale(double value, UINT dpi) {
  return static_cast<int>(std::lround(value * dpi / 96.0));
}

}  // namespace

void WindowChrome::Initialize(HWND window, HWND view,
                              flutter::BinaryMessenger* messenger) {
  window_ = window;
  view_ = view;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "life_manager/window_frame", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto& method = call.method_name();
        if (method == "configure") {
          if (!Configure(call.arguments())) {
            result->Error("window_frame", "Could not configure the window frame");
            return;
          }
          result->Success(flutter::EncodableValue(maximized_));
          return;
        }
        if (!enabled_) {
          result->Error("window_frame", "The custom frame is unavailable");
          return;
        }
        if (method == "minimize") {
          ::PostMessage(window_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
          result->Success();
        } else if (method == "toggleMaximize") {
          result->Success(flutter::EncodableValue(ToggleMaximize()));
        } else if (method == "close") {
          ::PostMessage(window_, WM_CLOSE, 0, 0);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

bool WindowChrome::Configure(const flutter::EncodableValue* arguments) {
  const auto* values = arguments ? std::get_if<flutter::EncodableList>(arguments) : nullptr;
  if (!values || values->size() != 5) return false;

  double dimensions[5];
  for (size_t i = 0; i < 5; ++i) {
    const auto* value = std::get_if<double>(&(*values)[i]);
    if (!value || !std::isfinite(*value) || *value < 0 || *value > 4096) {
      return false;
    }
    dimensions[i] = *value;
  }
  if (dimensions[0] <= dimensions[1] || dimensions[3] <= 0) return false;
  layout_ = {dimensions[0], dimensions[1], dimensions[2], dimensions[3], dimensions[4]};
  if (enabled_) return true;

  if (!::SetWindowSubclass(view_, ViewProc, kChromeViewSubclass,
                           reinterpret_cast<DWORD_PTR>(this))) {
    return false;
  }
  enabled_ = true;
  maximized_ = ::IsZoomed(window_) != FALSE;
  if (::SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                         SWP_FRAMECHANGED)) {
    return true;
  }
  enabled_ = false;
  ::RemoveWindowSubclass(view_, ViewProc, kChromeViewSubclass);
  return false;
}

void WindowChrome::Reset() {
  if (view_) ::RemoveWindowSubclass(view_, ViewProc, kChromeViewSubclass);
  channel_.reset();
  enabled_ = false;
  maximized_ = false;
  maximize_hovered_ = false;
  maximize_pressed_ = false;
  window_ = nullptr;
  view_ = nullptr;
}

LRESULT CALLBACK WindowChrome::ViewProc(HWND view, UINT message, WPARAM wparam,
                                      LPARAM lparam, UINT_PTR id, DWORD_PTR data) {
  auto* chrome = reinterpret_cast<WindowChrome*>(data);
  if (message == WM_NCHITTEST && chrome->enabled_) {
    const auto hit = chrome->HitTest(lparam);
    // Let Windows retarget non-client input from the Flutter child to its frame.
    if (hit != HTCLIENT && hit != HTNOWHERE) return HTTRANSPARENT;
  } else if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(view, ViewProc, id);
    chrome->view_ = nullptr;
  }
  return ::DefSubclassProc(view, message, wparam, lparam);
}

LRESULT WindowChrome::HitTest(LPARAM position) const {
  POINT point{GET_X_LPARAM(position), GET_Y_LPARAM(position)};
  RECT client{};
  if (!::ScreenToClient(window_, &point) || !::GetClientRect(window_, &client) ||
      !::PtInRect(&client, point)) {
    return HTNOWHERE;
  }

  const UINT dpi = ::GetDpiForWindow(window_);
  const int button_right = client.right - Scale(layout_.button_right, dpi);
  const int max_left =
      client.right - Scale(layout_.button_right + 2 * layout_.button_width, dpi);
  const int max_right =
      client.right - Scale(layout_.button_right + layout_.button_width, dpi);
  const int buttons_left =
      client.right - Scale(layout_.button_right + 3 * layout_.button_width, dpi);
  const int caption_height = Scale(layout_.height, dpi);
  if (point.y >= Scale(layout_.button_top, dpi) && point.y < caption_height &&
      point.x >= buttons_left && point.x < button_right) {
    return point.x >= max_left && point.x < max_right ? HTMAXBUTTON : HTCLIENT;
  }

  if (!::IsZoomed(window_)) {
    const int padding = ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
    const int border_x = ::GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + padding;
    const int border_y = ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + padding;
    const bool left = point.x < border_x;
    const bool right = point.x >= client.right - border_x;
    if (point.y < border_y) return left ? HTTOPLEFT : right ? HTTOPRIGHT : HTTOP;
    if (point.y >= client.bottom - border_y) {
      return left ? HTBOTTOMLEFT : right ? HTBOTTOMRIGHT : HTBOTTOM;
    }
    if (left) return HTLEFT;
    if (right) return HTRIGHT;
  }

  if (point.y < caption_height && point.x >= Scale(layout_.drag_start, dpi) &&
      point.x < buttons_left) {
    return HTCAPTION;
  }
  return HTCLIENT;
}

void WindowChrome::UpdateMaximizeHover(bool hovered) {
  if (hovered == maximize_hovered_) return;
  maximize_hovered_ = hovered;
  channel_->InvokeMethod("maximizeHover",
                         std::make_unique<flutter::EncodableValue>(hovered));
}

bool WindowChrome::ToggleMaximize() {
  ::ShowWindow(window_, ::IsZoomed(window_) ? SW_RESTORE : SW_MAXIMIZE);
  return ::IsZoomed(window_) != FALSE;
}

std::optional<LRESULT> WindowChrome::HandleMessage(UINT message, WPARAM wparam,
                                                  LPARAM lparam) {
  if (!enabled_) return std::nullopt;
  switch (message) {
    case WM_NCCALCSIZE: {
      if (::IsZoomed(window_)) {
        auto* rect = wparam ? &reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0]
                            : reinterpret_cast<RECT*>(lparam);
        MONITORINFO monitor{};
        monitor.cbSize = sizeof(monitor);
        if (::GetMonitorInfo(::MonitorFromRect(rect, MONITOR_DEFAULTTONEAREST),
                             &monitor)) {
          ::IntersectRect(rect, rect, &monitor.rcWork);
        }
      }
      return 0;
    }
    case WM_NCHITTEST:
      return HitTest(lparam);
    case WM_NCMOUSEMOVE: {
      const bool hovered = wparam == HTMAXBUTTON;
      if (hovered && !maximize_hovered_) {
        TRACKMOUSEEVENT tracking{sizeof(tracking), TME_NONCLIENT | TME_LEAVE,
                                 window_, 0};
        ::TrackMouseEvent(&tracking);
      }
      if (!hovered) maximize_pressed_ = false;
      UpdateMaximizeHover(hovered);
      break;
    }
    case WM_NCMOUSELEAVE:
      maximize_pressed_ = false;
      UpdateMaximizeHover(false);
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (wparam == HTMAXBUTTON) {
        maximize_pressed_ = true;
        return 0;
      }
      break;
    case WM_NCLBUTTONUP:
      if (wparam == HTMAXBUTTON) {
        const bool pressed = maximize_pressed_;
        maximize_pressed_ = false;
        if (pressed) ToggleMaximize();
        return 0;
      }
      maximize_pressed_ = false;
      break;
    case WM_SIZE: {
      const bool maximized = ::IsZoomed(window_) != FALSE;
      if (maximized != maximized_) {
        maximized_ = maximized;
        channel_->InvokeMethod("maximized",
                               std::make_unique<flutter::EncodableValue>(maximized));
      }
      break;
    }
  }
  return std::nullopt;
}
