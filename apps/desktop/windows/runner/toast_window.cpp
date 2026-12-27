#include "toast_window.h"

#include <ShellScalingApi.h>

#include <algorithm>
#include <cmath>

// GDI+ headers use min/max, which NOMINMAX removes.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#include <gdiplus.h>

namespace {

constexpr wchar_t kClassName[] = L"MoeToastWindow";
constexpr UINT_PTR kFadeTimer = 1;
constexpr UINT_PTR kHoldTimer = 2;
constexpr UINT kFrameMs = 16;
constexpr int kFadeInStep = 40;   // ~110 ms to full.
constexpr int kFadeOutStep = 20;  // ~220 ms to gone.

// Look, in 96-DPI pixels.
constexpr float kFontPx = 16.0f;
constexpr float kPadX = 22.0f;
constexpr float kPadY = 11.0f;
constexpr float kDot = 8.0f;
constexpr float kDotGap = 10.0f;
constexpr float kMarginTop = 28.0f;
constexpr float kMarginBottom = 110.0f;

const Gdiplus::Color kBackground(205, 22, 22, 28);
const Gdiplus::Color kBorder(55, 255, 255, 255);
const Gdiplus::Color kAccent(255, 236, 72, 153);
const Gdiplus::Color kText(255, 245, 245, 247);

}  // namespace

ToastWindow::ToastWindow() {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr);
}

ToastWindow::~ToastWindow() {
  if (hwnd_) {
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  FreeSurface();
  if (gdiplus_token_) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
  }
}

bool ToastWindow::EnsureWindow() {
  if (hwnd_) return true;

  HINSTANCE instance = GetModuleHandle(nullptr);
  static bool registered = false;
  if (!registered) {
    WNDCLASSEX wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = WndProc;
    wc.hInstance = instance;
    wc.lpszClassName = kClassName;
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    if (!RegisterClassEx(&wc)) return false;
    registered = true;
  }

  hwnd_ = CreateWindowEx(WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST |
                             WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                         kClassName, L"Moe toast", WS_POPUP, 0, 0, 0, 0,
                         nullptr, nullptr, instance, nullptr);
  if (!hwnd_) return false;
  SetWindowLongPtr(hwnd_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  return true;
}

void ToastWindow::Show(const std::wstring& text, UINT duration_ms,
                       Position position) {
  if (!EnsureWindow()) return;
  if (!Render(text, position)) return;

  if (phase_ == Phase::kHidden || phase_ == Phase::kFadeOut) {
    phase_ = Phase::kFadeIn;
    SetTimer(hwnd_, kFadeTimer, kFrameMs, nullptr);
  }
  Apply();
  // Re-assert topmost each time: borderless games often sit topmost too.
  SetWindowPos(hwnd_, HWND_TOPMOST, pos_.x, pos_.y, size_.cx, size_.cy,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  SetTimer(hwnd_, kHoldTimer, duration_ms, nullptr);
}

void ToastWindow::Hide() {
  if (!hwnd_) return;
  KillTimer(hwnd_, kFadeTimer);
  KillTimer(hwnd_, kHoldTimer);
  ShowWindow(hwnd_, SW_HIDE);
  phase_ = Phase::kHidden;
  alpha_ = 0;
}

bool ToastWindow::Render(const std::wstring& text, Position position) {
  // Place on the monitor of the foreground window: the game, when playing.
  HWND foreground = GetForegroundWindow();
  HMONITOR monitor =
      MonitorFromWindow(foreground, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(monitor, &info)) return false;
  UINT dpi_x = 96, dpi_y = 96;
  if (FAILED(GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y))) {
    dpi_x = 96;
  }
  const float scale = dpi_x / 96.0f;
  const RECT& screen = info.rcMonitor;
  const int screen_w = screen.right - screen.left;

  Gdiplus::FontFamily semibold(L"Segoe UI Semibold");
  Gdiplus::FontFamily regular(L"Segoe UI");
  Gdiplus::Font font(semibold.IsAvailable() ? &semibold : &regular,
                     kFontPx * scale, Gdiplus::FontStyleRegular,
                     Gdiplus::UnitPixel);
  Gdiplus::StringFormat format(Gdiplus::StringFormat::GenericTypographic());
  format.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap |
                        Gdiplus::StringFormatFlagsMeasureTrailingSpaces);
  format.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
  format.SetLineAlignment(Gdiplus::StringAlignmentCenter);

  const float pad_x = kPadX * scale;
  const float pad_y = kPadY * scale;
  const float dot = kDot * scale;
  const float dot_gap = kDotGap * scale;
  const float max_text_w = screen_w * 0.8f - 2 * pad_x - dot - dot_gap;

  Gdiplus::RectF measured;
  {
    Gdiplus::Bitmap probe(1, 1, PixelFormat32bppPARGB);
    Gdiplus::Graphics g(&probe);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.MeasureString(text.c_str(), -1, &font, Gdiplus::PointF(0, 0), &format,
                    &measured);
  }
  const float text_w = std::min(measured.Width, max_text_w);
  const float text_h = std::max(measured.Height, font.GetHeight(96.0f));

  const int width =
      static_cast<int>(std::ceil(pad_x + dot + dot_gap + text_w + pad_x));
  const int height = static_cast<int>(std::ceil(text_h + 2 * pad_y));

  FreeSurface();
  BITMAPINFO bi{};
  bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth = width;
  bi.bmiHeader.biHeight = -height;  // Top-down.
  bi.bmiHeader.biPlanes = 1;
  bi.bmiHeader.biBitCount = 32;
  bi.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HDC screen_dc = GetDC(nullptr);
  bitmap_ = CreateDIBSection(screen_dc, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
  mem_dc_ = CreateCompatibleDC(screen_dc);
  ReleaseDC(nullptr, screen_dc);
  if (!bitmap_ || !mem_dc_ || !bits) {
    FreeSurface();
    return false;
  }
  old_bitmap_ = SelectObject(mem_dc_, bitmap_);

  {
    Gdiplus::Bitmap canvas(width, height, width * 4, PixelFormat32bppPARGB,
                           static_cast<BYTE*>(bits));
    Gdiplus::Graphics g(&canvas);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    // Pill.
    const float w = static_cast<float>(width) - 1.0f;
    const float h = static_cast<float>(height) - 1.0f;
    const float d = h;  // Diameter of the round ends.
    Gdiplus::GraphicsPath pill;
    pill.AddArc(0.5f, 0.5f, d, d, 90.0f, 180.0f);
    pill.AddArc(w - d + 0.5f, 0.5f, d, d, 270.0f, 180.0f);
    pill.CloseFigure();
    Gdiplus::SolidBrush background(kBackground);
    g.FillPath(&background, &pill);
    Gdiplus::Pen border(kBorder, 1.0f);
    g.DrawPath(&border, &pill);

    // Accent dot.
    Gdiplus::SolidBrush accent(kAccent);
    g.FillEllipse(&accent, pad_x, (height - dot) / 2.0f, dot, dot);

    // Text.
    Gdiplus::SolidBrush ink(kText);
    Gdiplus::RectF layout(pad_x + dot + dot_gap, 0.0f, text_w + 1.0f,
                          static_cast<float>(height));
    g.DrawString(text.c_str(), -1, &font, layout, &format, &ink);
  }

  size_.cx = width;
  size_.cy = height;
  pos_.x = screen.left + (screen_w - width) / 2;
  pos_.y = position == Position::kTop
               ? screen.top + static_cast<int>(kMarginTop * scale)
               : screen.bottom - height -
                     static_cast<int>(kMarginBottom * scale);
  return true;
}

void ToastWindow::Apply() {
  BLENDFUNCTION blend{};
  blend.BlendOp = AC_SRC_OVER;
  blend.SourceConstantAlpha = static_cast<BYTE>(alpha_);
  blend.AlphaFormat = AC_SRC_ALPHA;
  POINT source{0, 0};
  UpdateLayeredWindow(hwnd_, nullptr, &pos_, &size_, mem_dc_, &source, 0,
                      &blend, ULW_ALPHA);
}

void ToastWindow::OnTimer(UINT_PTR id) {
  if (id == kHoldTimer) {
    KillTimer(hwnd_, kHoldTimer);
    phase_ = Phase::kFadeOut;
    SetTimer(hwnd_, kFadeTimer, kFrameMs, nullptr);
    return;
  }
  if (id != kFadeTimer) return;

  if (phase_ == Phase::kFadeIn) {
    alpha_ = std::min(255, alpha_ + kFadeInStep);
    Apply();
    if (alpha_ == 255) {
      phase_ = Phase::kVisible;
      KillTimer(hwnd_, kFadeTimer);
    }
  } else if (phase_ == Phase::kFadeOut) {
    alpha_ = std::max(0, alpha_ - kFadeOutStep);
    Apply();
    if (alpha_ == 0) Hide();
  } else {
    KillTimer(hwnd_, kFadeTimer);
  }
}

void ToastWindow::FreeSurface() {
  if (mem_dc_) {
    if (old_bitmap_) SelectObject(mem_dc_, old_bitmap_);
    DeleteDC(mem_dc_);
  }
  if (bitmap_) DeleteObject(bitmap_);
  mem_dc_ = nullptr;
  bitmap_ = nullptr;
  old_bitmap_ = nullptr;
}

LRESULT CALLBACK ToastWindow::WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                      LPARAM lparam) {
  auto* self =
      reinterpret_cast<ToastWindow*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  switch (message) {
    case WM_TIMER:
      if (self) self->OnTimer(static_cast<UINT_PTR>(wparam));
      return 0;
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_NCHITTEST:
      return HTTRANSPARENT;
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}
