#ifndef RUNNER_MDNS_ANNOUNCER_H_
#define RUNNER_MDNS_ANNOUNCER_H_

#include <windows.h>
#include <windns.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

// Announces one DNS-SD service over mDNS with the Windows DNS API
// (DnsServiceRegister). The API's completion callback runs on another
// thread and does nothing here, so no channel message leaves the platform
// thread.
class MdnsAnnouncer {
 public:
  MdnsAnnouncer() = default;
  ~MdnsAnnouncer();

  MdnsAnnouncer(const MdnsAnnouncer&) = delete;
  MdnsAnnouncer& operator=(const MdnsAnnouncer&) = delete;

  // Announces `name.type.local` on `port` with TXT `properties`, replacing
  // an earlier announcement. Returns false if Windows refused.
  bool Register(const std::wstring& name, const std::wstring& type,
                WORD port, const std::map<std::wstring, std::wstring>& txt);

  // Stops the announcement, if any.
  void Unregister();

 private:
  struct Registration {
    DNS_SERVICE_REGISTER_REQUEST request{};
    PDNS_SERVICE_INSTANCE instance = nullptr;
  };

  std::unique_ptr<Registration> current_;

  // Deregistered ones: Windows may still read them while it says goodbye
  // on the network, so they are freed only when the app exits.
  std::vector<std::unique_ptr<Registration>> retired_;
};

#endif  // RUNNER_MDNS_ANNOUNCER_H_
