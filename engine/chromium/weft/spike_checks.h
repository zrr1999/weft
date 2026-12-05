// The engine test build's checks (docs/chromium-engine.md, step 1). With --weft-spike, the browser
// process runs them once Chrome has started and prints "WEFT-SPIKE PASS|FAIL <check>" lines, then quits.
#ifndef WEFT_SPIKE_CHECKS_H_
#define WEFT_SPIKE_CHECKS_H_

#include <memory>

class ChromeBrowserMainExtraParts;

namespace weft {

std::unique_ptr<ChromeBrowserMainExtraParts> MakeSpikeParts();

}  // namespace weft

#endif  // WEFT_SPIKE_CHECKS_H_
