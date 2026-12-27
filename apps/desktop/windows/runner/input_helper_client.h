#ifndef RUNNER_INPUT_HELPER_CLIENT_H_
#define RUNNER_INPUT_HELPER_CLIENT_H_

#include <windows.h>

#include <string>
#include <vector>

// The app's side of moe_input_helper.exe (input_helper_main.cpp): starts
// it elevated and forwards key presses to it.
class InputHelperClient {
 public:
  InputHelperClient() = default;
  ~InputHelperClient();

  InputHelperClient(const InputHelperClient&) = delete;
  InputHelperClient& operator=(const InputHelperClient&) = delete;

  // Starts the helper (UAC prompt) for |exes| and connects. Returns
  // "running", "started", "declined" or "failed".
  std::string Start(const std::vector<std::wstring>& exes);

  bool running() const { return pipe_ != INVALID_HANDLE_VALUE; }

  // Asks the helper to press. Returns a game_bridge::PressResultName, or
  // "failed" (and forgets the helper) if it is gone.
  std::string Press(WORD vk, const std::vector<WORD>& modifiers);

  void Stop();

 private:
  HANDLE pipe_ = INVALID_HANDLE_VALUE;
};

#endif  // RUNNER_INPUT_HELPER_CLIENT_H_
