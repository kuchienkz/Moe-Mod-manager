#include "mdns_announcer.h"

#include <vector>

namespace {

void WINAPI OnRegistered(DWORD /*status*/, PVOID /*context*/,
                         PDNS_SERVICE_INSTANCE instance) {
  // Windows hands us a copy; nothing else to do on this thread.
  if (instance) ::DnsServiceFreeInstance(instance);
}

void WINAPI OnDeregistered(DWORD /*status*/, PVOID /*context*/,
                           PDNS_SERVICE_INSTANCE instance) {
  if (instance) ::DnsServiceFreeInstance(instance);
}

std::wstring HostName() {
  wchar_t buffer[256];
  DWORD size = 256;
  if (!::GetComputerNameExW(ComputerNameDnsHostname, buffer, &size)) {
    return L"moe-pc.local";
  }
  return std::wstring(buffer, size) + L".local";
}

}  // namespace

MdnsAnnouncer::~MdnsAnnouncer() {
  Unregister();
  for (auto& r : retired_) {
    if (r->instance) ::DnsServiceFreeInstance(r->instance);
  }
}

bool MdnsAnnouncer::Register(
    const std::wstring& name, const std::wstring& type, WORD port,
    const std::map<std::wstring, std::wstring>& txt) {
  Unregister();
  std::wstring instance_name = name + L"." + type + L".local";
  std::wstring host = HostName();
  std::vector<PCWSTR> keys;
  std::vector<PCWSTR> values;
  for (const auto& [k, v] : txt) {
    keys.push_back(k.c_str());
    values.push_back(v.c_str());
  }
  auto reg = std::make_unique<Registration>();
  reg->instance = ::DnsServiceConstructInstance(
      instance_name.c_str(), host.c_str(), nullptr, nullptr, port, 0, 0,
      static_cast<DWORD>(keys.size()), keys.data(), values.data());
  if (!reg->instance) return false;

  reg->request.Version = DNS_QUERY_REQUEST_VERSION1;
  reg->request.InterfaceIndex = 0;
  reg->request.pServiceInstance = reg->instance;
  reg->request.pRegisterCompletionCallback = OnRegistered;
  reg->request.pQueryContext = nullptr;
  reg->request.unicastEnabled = FALSE;
  DWORD status = ::DnsServiceRegister(&reg->request, nullptr);
  if (status != DNS_REQUEST_PENDING) {
    ::DnsServiceFreeInstance(reg->instance);
    return false;
  }
  current_ = std::move(reg);
  return true;
}

void MdnsAnnouncer::Unregister() {
  if (!current_) return;
  current_->request.pRegisterCompletionCallback = OnDeregistered;
  ::DnsServiceDeRegister(&current_->request, nullptr);
  retired_.push_back(std::move(current_));
}
