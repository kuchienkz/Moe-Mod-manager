#include "input_helper_client.h"

#include <shellapi.h>

#include <random>

InputHelperClient::~InputHelperClient() { Stop(); }

void InputHelperClient::Stop() {
  if (pipe_ != INVALID_HANDLE_VALUE) {
    CloseHandle(pipe_);  // The helper exits when the pipe breaks.
    pipe_ = INVALID_HANDLE_VALUE;
  }
}

std::string InputHelperClient::Start(const std::vector<std::wstring>& exes) {
  if (running()) return "running";

  wchar_t self[MAX_PATH];
  DWORD len = GetModuleFileNameW(nullptr, self, MAX_PATH);
  if (len == 0 || len == MAX_PATH) return "failed";
  std::wstring dir(self, len);
  dir = dir.substr(0, dir.find_last_of(L'\\') + 1);
  std::wstring helper = dir + L"moe_input_helper.exe";

  std::random_device rd;
  std::wstring pipe_name = L"\\\\.\\pipe\\moe-input-" +
                           std::to_wstring(GetCurrentProcessId()) + L"-" +
                           std::to_wstring(rd()) + std::to_wstring(rd());
  std::wstring params = L"\"" + pipe_name + L"\" " +
                        std::to_wstring(GetCurrentProcessId());
  for (const auto& e : exes) params += L" \"" + e + L"\"";

  SHELLEXECUTEINFOW info{};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
  info.lpVerb = L"runas";
  info.lpFile = helper.c_str();
  info.lpParameters = params.c_str();
  info.nShow = SW_HIDE;
  if (!ShellExecuteExW(&info)) {
    return GetLastError() == ERROR_CANCELLED ? "declined" : "failed";
  }

  // The helper creates the pipe right after it starts.
  HANDLE pipe = INVALID_HANDLE_VALUE;
  for (int i = 0; i < 100 && pipe == INVALID_HANDLE_VALUE; i++) {
    if (info.hProcess &&
        WaitForSingleObject(info.hProcess, 0) == WAIT_OBJECT_0) {
      break;  // It quit.
    }
    pipe = CreateFileW(pipe_name.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                       nullptr, OPEN_EXISTING, 0, nullptr);
    if (pipe == INVALID_HANDLE_VALUE) Sleep(50);
  }
  if (info.hProcess) CloseHandle(info.hProcess);
  if (pipe == INVALID_HANDLE_VALUE) return "failed";
  DWORD mode = PIPE_READMODE_MESSAGE;
  SetNamedPipeHandleState(pipe, &mode, nullptr, nullptr);
  pipe_ = pipe;
  return "started";
}

std::string InputHelperClient::Press(WORD vk,
                                     const std::vector<WORD>& modifiers) {
  if (!running()) return "elevated";
  std::string request = "press " + std::to_string(vk) + " ";
  if (modifiers.empty()) {
    request += "-";
  } else {
    for (size_t i = 0; i < modifiers.size(); i++) {
      if (i > 0) request += ",";
      request += std::to_string(modifiers[i]);
    }
  }
  char reply[64];
  DWORD read = 0;
  if (!TransactNamedPipe(pipe_, request.data(),
                         static_cast<DWORD>(request.size()), reply,
                         sizeof(reply), &read, nullptr)) {
    Stop();
    return "failed";
  }
  return std::string(reply, read);
}
