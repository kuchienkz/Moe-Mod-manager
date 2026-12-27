#include "game_bridge.h"

#include <tlhelp32.h>

#include <algorithm>
#include <cwctype>

namespace game_bridge {

namespace {

bool SameName(const std::wstring& a, const wchar_t* b) {
  std::wstring lb(b);
  if (a.size() != lb.size()) return false;
  for (size_t i = 0; i < a.size(); i++) {
    if (std::towlower(a[i]) != std::towlower(lb[i])) return false;
  }
  return true;
}

// Integrity level RID of a process token, or -1 if it cannot be read.
// Reading another user's or an elevated process's token from a normal
// process fails with access denied: callers treat that as "higher".
long IntegrityLevel(HANDLE process) {
  HANDLE token = nullptr;
  if (!OpenProcessToken(process, TOKEN_QUERY, &token)) return -1;
  long level = -1;
  DWORD size = 0;
  GetTokenInformation(token, TokenIntegrityLevel, nullptr, 0, &size);
  if (size > 0) {
    std::vector<BYTE> buffer(size);
    auto* label = reinterpret_cast<TOKEN_MANDATORY_LABEL*>(buffer.data());
    if (GetTokenInformation(token, TokenIntegrityLevel, label, size, &size)) {
      PSID sid = label->Label.Sid;
      level = static_cast<long>(*GetSidSubAuthority(
          sid, *GetSidSubAuthorityCount(sid) - 1));
    }
  }
  CloseHandle(token);
  return level;
}

long SelfLevel() {
  static long level = IntegrityLevel(GetCurrentProcess());
  return level;
}

struct WindowSearch {
  DWORD pid;
  HWND best;
  long best_area;
};

BOOL CALLBACK FindMainWindow(HWND hwnd, LPARAM param) {
  auto* search = reinterpret_cast<WindowSearch*>(param);
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid != search->pid || !IsWindowVisible(hwnd) ||
      GetWindow(hwnd, GW_OWNER) != nullptr) {
    return TRUE;
  }
  RECT r{};
  GetWindowRect(hwnd, &r);
  long area = (r.right - r.left) * (r.bottom - r.top);
  if (area > search->best_area) {
    search->best = hwnd;
    search->best_area = area;
  }
  return TRUE;
}

void AddKey(std::vector<INPUT>* inputs, WORD vk, bool up) {
  INPUT in{};
  in.type = INPUT_KEYBOARD;
  in.ki.wVk = vk;
  in.ki.wScan = static_cast<WORD>(MapVirtualKeyW(vk, MAPVK_VK_TO_VSC));
  in.ki.dwFlags = up ? KEYEVENTF_KEYUP : 0;
  // Arrows, Insert, Delete, Home, End, Page keys, Win, Divide, NumLock.
  switch (vk) {
    case VK_LEFT: case VK_RIGHT: case VK_UP: case VK_DOWN:
    case VK_INSERT: case VK_DELETE: case VK_HOME: case VK_END:
    case VK_PRIOR: case VK_NEXT: case VK_LWIN: case VK_RWIN:
    case VK_DIVIDE: case VK_NUMLOCK:
      in.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
      break;
  }
  inputs->push_back(in);
}

}  // namespace

bool FindGame(const std::vector<std::wstring>& exe_names, GameProcess* out) {
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snap == INVALID_HANDLE_VALUE) return false;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  DWORD pid = 0;
  for (BOOL ok = Process32FirstW(snap, &entry); ok;
       ok = Process32NextW(snap, &entry)) {
    for (const auto& name : exe_names) {
      if (SameName(name, entry.szExeFile)) {
        pid = entry.th32ProcessID;
        break;
      }
    }
    if (pid != 0) break;
  }
  CloseHandle(snap);
  if (pid == 0) return false;

  GameProcess game;
  game.pid = pid;
  WindowSearch search{pid, nullptr, -1};
  EnumWindows(FindMainWindow, reinterpret_cast<LPARAM>(&search));
  game.window = search.best;

  HWND fg = GetForegroundWindow();
  DWORD fg_pid = 0;
  if (fg) GetWindowThreadProcessId(fg, &fg_pid);
  game.foreground = fg_pid == pid;

  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  long level = process ? IntegrityLevel(process) : -1;
  if (process) CloseHandle(process);
  game.elevated = level < 0 || level > SelfLevel();

  *out = game;
  return true;
}

bool BringToFront(const std::vector<std::wstring>& exe_names) {
  GameProcess game;
  if (!FindGame(exe_names, &game) || game.window == nullptr) return false;
  if (game.foreground) return true;
  if (IsIconic(game.window)) ShowWindowAsync(game.window, SW_RESTORE);
  return SetForegroundWindow(game.window) != FALSE;
}

bool SelfElevated() { return SelfLevel() >= SECURITY_MANDATORY_HIGH_RID; }

PressResult PressKey(const std::vector<std::wstring>& exe_names, WORD vk,
                     const std::vector<WORD>& modifiers) {
  GameProcess game;
  if (!FindGame(exe_names, &game)) return PressResult::kNotRunning;
  if (!game.foreground) return PressResult::kNotForeground;
  // SendInput reports success even when UIPI drops the input, so check.
  if (game.elevated) return PressResult::kElevated;

  std::vector<INPUT> inputs;
  for (WORD m : modifiers) AddKey(&inputs, m, false);
  AddKey(&inputs, vk, false);
  AddKey(&inputs, vk, true);
  for (auto it = modifiers.rbegin(); it != modifiers.rend(); ++it) {
    AddKey(&inputs, *it, true);
  }
  // 3DMigoto polls key state once per frame: hold the key down across a
  // few frames so it is seen.
  size_t downs = modifiers.size() + 1;
  UINT sent = SendInput(static_cast<UINT>(downs), inputs.data(), sizeof(INPUT));
  Sleep(60);
  sent += SendInput(static_cast<UINT>(inputs.size() - downs),
                    inputs.data() + downs, sizeof(INPUT));
  return sent == inputs.size() ? PressResult::kSent : PressResult::kFailed;
}

const char* PressResultName(PressResult r) {
  switch (r) {
    case PressResult::kSent: return "sent";
    case PressResult::kNotRunning: return "notRunning";
    case PressResult::kNotForeground: return "notForeground";
    case PressResult::kElevated: return "elevated";
    case PressResult::kFailed: return "failed";
  }
  return "failed";
}

}  // namespace game_bridge
