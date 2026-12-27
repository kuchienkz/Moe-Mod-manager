// moe_input_helper.exe: presses keys in games that run as administrator.
//
// Windows drops input sent from a normal process to an elevated one
// (UIPI). The desktop app starts this helper elevated (one UAC prompt),
// then asks it over a named pipe to press keys.
//
//   moe_input_helper.exe <pipe name> <parent pid> <exe> [<exe> ...]
//
// It accepts one client, and only the parent process; it presses keys only
// in the listed game processes, only while one is in front; it exits when
// the parent disconnects or exits, or if no client comes within 60 s.
//
// Request (one message): "press <vk> <mod,mod,...|->"
// Reply: a game_bridge::PressResultName, e.g. "sent".

#include <windows.h>
#include <sddl.h>

#include <atomic>
#include <cstdlib>
#include <string>
#include <thread>
#include <vector>

#include "game_bridge.h"

namespace {

std::atomic<bool> g_connected{false};

std::wstring UserSidString() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return L"";
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> buffer(size);
  std::wstring result;
  if (size > 0 &&
      GetTokenInformation(token, TokenUser, buffer.data(), size, &size)) {
    LPWSTR text = nullptr;
    auto* user = reinterpret_cast<TOKEN_USER*>(buffer.data());
    if (ConvertSidToStringSidW(user->User.Sid, &text)) {
      result = text;
      LocalFree(text);
    }
  }
  CloseHandle(token);
  return result;
}

// System and the current user only; medium integrity may write (the app
// runs at medium, the helper at high).
PSECURITY_DESCRIPTOR PipeSecurity() {
  std::wstring sid = UserSidString();
  if (sid.empty()) return nullptr;
  std::wstring sddl =
      L"D:P(A;;GA;;;SY)(A;;GRGW;;;" + sid + L")S:(ML;;NW;;;ME)";
  PSECURITY_DESCRIPTOR sd = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &sd, nullptr)) {
    return nullptr;
  }
  return sd;
}

std::string Handle(const std::string& request,
                   const std::vector<std::wstring>& exes) {
  // "press <vk> <mods>"
  if (request.rfind("press ", 0) != 0) return "failed";
  size_t a = 6;
  size_t b = request.find(' ', a);
  if (b == std::string::npos) return "failed";
  long vk = std::strtol(request.substr(a, b - a).c_str(), nullptr, 10);
  if (vk <= 0 || vk > 0xFE) return "failed";
  std::vector<WORD> mods;
  std::string list = request.substr(b + 1);
  if (list != "-") {
    size_t start = 0;
    while (start <= list.size()) {
      size_t comma = list.find(',', start);
      std::string part = list.substr(
          start, comma == std::string::npos ? std::string::npos
                                            : comma - start);
      long m = std::strtol(part.c_str(), nullptr, 10);
      if (m > 0 && m <= 0xFE) mods.push_back(static_cast<WORD>(m));
      if (comma == std::string::npos) break;
      start = comma + 1;
    }
  }
  auto result = game_bridge::PressKey(exes, static_cast<WORD>(vk), mods);
  return game_bridge::PressResultName(result);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ wchar_t*,
                      _In_ int) {
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (!argv || argc < 4) return 2;
  std::wstring pipe_name = argv[1];
  DWORD parent = static_cast<DWORD>(wcstoul(argv[2], nullptr, 10));
  std::vector<std::wstring> exes;
  for (int i = 3; i < argc; i++) exes.push_back(argv[i]);
  LocalFree(argv);
  if (pipe_name.rfind(L"\\\\.\\pipe\\moe-input-", 0) != 0 || parent == 0) {
    return 2;
  }

  // Exit with the parent, and if nobody connects in time.
  HANDLE parent_process = OpenProcess(SYNCHRONIZE, FALSE, parent);
  if (!parent_process) return 3;
  std::thread([parent_process] {
    WaitForSingleObject(parent_process, INFINITE);
    ExitProcess(0);
  }).detach();

  PSECURITY_DESCRIPTOR sd = PipeSecurity();
  if (!sd) return 4;
  SECURITY_ATTRIBUTES sa{sizeof(sa), sd, FALSE};
  HANDLE pipe = CreateNamedPipeW(
      pipe_name.c_str(), PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
      PIPE_TYPE_MESSAGE | PIPE_READMODE_MESSAGE | PIPE_WAIT |
          PIPE_REJECT_REMOTE_CLIENTS,
      1, 256, 256, 0, &sa);
  LocalFree(sd);
  if (pipe == INVALID_HANDLE_VALUE) return 5;

  std::thread([] {
    Sleep(60000);
    if (!g_connected) ExitProcess(0);
  }).detach();

  BOOL ok = ConnectNamedPipe(pipe, nullptr) ||
            GetLastError() == ERROR_PIPE_CONNECTED;
  if (!ok) return 6;
  ULONG client = 0;
  if (!GetNamedPipeClientProcessId(pipe, &client) || client != parent) {
    return 7;  // Not our app.
  }
  g_connected = true;

  char buffer[256];
  for (;;) {
    DWORD read = 0;
    if (!ReadFile(pipe, buffer, sizeof(buffer) - 1, &read, nullptr)) break;
    std::string reply = Handle(std::string(buffer, read), exes);
    DWORD written = 0;
    if (!WriteFile(pipe, reply.data(), static_cast<DWORD>(reply.size()),
                   &written, nullptr)) {
      break;
    }
  }
  CloseHandle(pipe);
  return 0;
}
