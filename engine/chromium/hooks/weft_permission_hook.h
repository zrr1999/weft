// Weft's hook into Chrome's permission prompts (engine/chromium in the Weft repository; patches/weft-permissions.patch).
// //weft sets it; Chrome never does.
#ifndef CHROME_BROWSER_WEFT_PERMISSION_HOOK_H_
#define CHROME_BROWSER_WEFT_PERMISSION_HOOK_H_

#include <memory>

#include "components/permissions/permission_prompt.h"

namespace weft {

// The prompt for a page of Weft's: Weft's own (its app asks), or nullptr for a page that isn't Weft's, which gets
// Chrome's.
using PermissionPromptHook = std::unique_ptr<permissions::PermissionPrompt> (*)(
    content::WebContents* web_contents,
    permissions::PermissionPrompt::Delegate* delegate);
inline PermissionPromptHook g_permission_prompt = nullptr;

}  // namespace weft

#endif  // CHROME_BROWSER_WEFT_PERMISSION_HOOK_H_
