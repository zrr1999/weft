#ifndef WEFT_PAGE_DIALOG_H_
#define WEFT_PAGE_DIALOG_H_

#include <string>

#include "base/functional/callback_forward.h"
#include "base/memory/weak_ptr.h"
#include "content/public/browser/javascript_dialog_manager.h"

namespace javascript_dialogs {
class TabModalDialogView;
}

namespace weft {

base::WeakPtr<javascript_dialogs::TabModalDialogView> ShowPageDialog(
    content::WebContents* contents,
    const std::u16string& title,
    content::JavaScriptDialogType type,
    const std::u16string& message,
    const std::u16string& default_prompt,
    content::JavaScriptDialogManager::DialogClosedCallback reply,
    base::OnceClosure force_close);

}  // namespace weft

#endif  // WEFT_PAGE_DIALOG_H_
