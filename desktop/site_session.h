#pragma once

#include <map>
#include <set>
#include <string>

namespace stroom {
// Only the active provider in a newly created, private sign-in window.
inline const std::map<std::string, std::set<std::string>>& SiteFields() {
  static const std::map<std::string, std::set<std::string>> fields = {
      {"claude.ai", {"sessionKey", "lastActiveOrg"}},
      {"gemini.google.com", {"__Secure-1PSID", "__Secure-1PSIDTS"}},
      {"grok.com", {"sso", "sso-rw"}},
      {"www.poe.com", {"p-b"}},
      {"arena.ai", {"arena-auth-prod-v1"}},
      {"www.perplexity.ai", {"__Secure-next-auth.session-token"}},
      {"zenmux.ai", {"ctoken"}},
      {"v0.dev", {"__vercel_session"}},
      {"conol.ai", {"__Secure-better-auth.session_token"}},
      {"yuanbao.tencent.com", {"hy_user", "hy_token"}},
      {"app.blackbox.ai", {"__Secure-next-auth.session-token", "next-auth.session-token"}},
      {"notrack.ai", {"uid", "si_usr_id", "si_ses_id"}},
  };
  return fields;
}

inline bool SiteField(const std::string& host, const std::string& name) {
  auto it = SiteFields().find(host);
  if (it == SiteFields().end()) return false;
  if (it->second.count(name)) return true;
  return host == "www.perplexity.ai" &&
         name.find("__Secure-next-auth.session-token.") == 0;
}

inline bool SiteDomain(const std::string& host, const std::string& domain) {
  return domain == host || domain == "." + host ||
         (host == "app.blackbox.ai" && domain == ".blackbox.ai") ||
         (host.find("www.") == 0 && domain == host.substr(3));
}
}  // namespace stroom
