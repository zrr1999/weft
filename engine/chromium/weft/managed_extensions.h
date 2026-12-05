// Shared extensions (GitHub discussion #595): an extension Weft's Settings ▸ Extensions keeps in every profile, or
// every one the person left it in. Weft decides which; Chrome keeps it installed there (a ManagementPolicy provider:
// chrome://extensions has no Remove for it, chrome.management.uninstall and the Web Store's "Remove from Chrome"
// are refused) and chrome://extensions says it is managed by Weft (patches/extension-managed-by-weft.patch).
#ifndef WEFT_MANAGED_EXTENSIONS_H_
#define WEFT_MANAGED_EXTENSIONS_H_

#include <map>
#include <set>
#include <string>

class Profile;

namespace weft {

// Profile folder name ("Default", "Profile <id>") → the extension IDs Weft manages there. Replaces the whole map;
// profiles that load later take theirs as they load.
void SetManagedExtensions(std::map<std::string, std::set<std::string>> ids_by_profile);

// A profile loaded (weft/profile_prefs.mm): its management policy asks Weft from now on.
void WatchManagedExtensions(Profile* profile);

// Whether Weft manages `extension_id` in `profile`.
bool IsManagedExtension(const Profile* profile, const std::string& extension_id);

// A shared extension whose data is one profile's (discussion #595's follow-up): `home`, the profile folder it was set
// up in, and the folders that use its chrome.storage (home among them).
struct SharedStorage {
  std::string home;
  std::set<std::string> profiles;
};

// Extension ID → its shared storage. Replaces the whole map. Sets the storage hooks (patches/extension-shared-storage.patch).
void SetSharedExtensionStorage(std::map<std::string, SharedStorage> by_extension);

// chrome://extensions' words for it.
inline constexpr char kManagedByWeft[] = "Managed by Weft";

}  // namespace weft

#endif  // WEFT_MANAGED_EXTENSIONS_H_
