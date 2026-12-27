#ifndef RUNNER_GAME_BRIDGE_H_
#define RUNNER_GAME_BRIDGE_H_

#include <windows.h>

#include <string>
#include <vector>

// Finds a running game and presses keys in it. Driven from Dart over the
// `moe/game` channel (lib/platform/game_bridge.dart).
namespace game_bridge {

struct GameProcess {
  DWORD pid = 0;
  // Main top-level window, or nullptr if none is visible yet.
  HWND window = nullptr;
  bool foreground = false;
  // The game runs with a higher integrity level than this app: input from
  // here would be dropped silently (UIPI).
  bool elevated = false;
};

// The first running process whose exe name (case-insensitive) is one of
// |exe_names|. Returns false if none runs.
bool FindGame(const std::vector<std::wstring>& exe_names, GameProcess* out);

// Brings the game's window to the front, restoring it if minimized.
// Windows allows it only while this app has the foreground.
bool BringToFront(const std::vector<std::wstring>& exe_names);

// Is this app itself elevated?
bool SelfElevated();

enum class PressResult {
  kSent,
  kNotRunning,
  kNotForeground,
  kElevated,
  kFailed,
};

// Presses |vk| with |modifiers| (VK codes of Ctrl/Alt/Shift/Win held
// around it) if the game is in the foreground. Never steals focus.
PressResult PressKey(const std::vector<std::wstring>& exe_names, WORD vk,
                     const std::vector<WORD>& modifiers);

const char* PressResultName(PressResult r);

}  // namespace game_bridge

#endif  // RUNNER_GAME_BRIDGE_H_
