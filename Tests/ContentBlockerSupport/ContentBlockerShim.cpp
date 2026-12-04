#include "ContentBlockerShim.h"
#include "WeftContentBlocker.h"

extern "C" size_t weft_blocker_load(const char* text) {
    weft_blocker::Publish(weft_blocker::ParseList(text));
    weft_blocker::Enabled().store(true);
    return weft_blocker::Count();
}

extern "C" bool weft_blocker_should_block(const char* request_host, const char* page_host) {
    return weft_blocker::ShouldBlock(weft_blocker::NormalizeHost(request_host), weft_blocker::NormalizeHost(page_host));
}
