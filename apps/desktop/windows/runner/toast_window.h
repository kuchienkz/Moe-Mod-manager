#ifndef RUNNER_TOAST_WINDOW_H_
#define RUNNER_TOAST_WINDOW_H_

#include <windows.h>

#include <string>

// A short notice drawn over the game: a semi-transparent pill on the monitor
// that holds the foreground window. It is topmost, ignores the mouse, never
// takes focus and stays out of the taskbar, so the game keeps all input.
class ToastWindow {
 public:
  enum class Position { kTop, kBottom };

  ToastWindow();
  ~ToastWindow();

  ToastWindow(const ToastWindow&) = delete;
  ToastWindow& operator=(const ToastWindow&) = delete;

  // Shows |text| for |duration_ms|, then fades out. A toast already on
  // screen is replaced in place and its timer restarts.
  void Show(const std::wstring& text, UINT duration_ms, Position position);

  // Hides at once, without fading.
  void Hide();

 private:
  enum class Phase { kHidden, kFadeIn, kVisible, kFadeOut };

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  bool EnsureWindow();
  bool Render(const std::wstring& text, Position position);
  void Apply();
  void OnTimer(UINT_PTR id);
  void FreeSurface();

  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;

  // Premultiplied BGRA surface handed to UpdateLayeredWindow.
  HDC mem_dc_ = nullptr;
  HBITMAP bitmap_ = nullptr;
  HGDIOBJ old_bitmap_ = nullptr;

  POINT pos_{};
  SIZE size_{};
  int alpha_ = 0;
  Phase phase_ = Phase::kHidden;
};

#endif  // RUNNER_TOAST_WINDOW_H_
