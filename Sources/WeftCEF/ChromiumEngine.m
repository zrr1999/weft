// On Chrome's own framework (WEFT_ENGINE=chromium in Package.swift) the bridge is built into the framework
// (engine/chromium/weft/bridge.mm); SwiftPM still wants a source file for the WeftCEF module.

#import "WeftCEF.h"

// WeftCEF.h: Picture in Picture's overlay goes on with AppKit's exceptions caught (crash-pip-attach-exception).
NSString *WeftAttachChildWindow(NSWindow *parent, NSWindow *child, NSWindowOrderingMode place) {
  @try {
    [parent addChildWindow:child ordered:place];
    [child orderFront:nil];
    return nil;
  } @catch (NSException *exception) {
    return [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason];
  }
}

#ifdef WEFT_UPSTREAM_ENGINE
@implementation WeftBrowser (UpstreamProtocol)
- (void)sendWeftDevToolsMethod:(NSString *)method params:(NSString *)params
                    completion:(void (^)(NSString *, NSString *))completion {
  if ([method hasPrefix:@"Weft."]) {
    method = [@"Cra." stringByAppendingString:[method substringFromIndex:@"Weft.".length]];
  }
  [self sendDevToolsMethod:method params:params completion:completion];
}
@end

// Chrome reads these at startup, before Swift receives its first page.
__attribute__((constructor)) static void configureUpstreamEngine(void) {
  const char *background = getenv("WEFT_TEST_BACKGROUND");
  const char *allowlist = getenv("WEFT_AUTH_SERVER_ALLOWLIST");
  if (background) setenv("CRA_TEST_BACKGROUND", background, 1);
  if (allowlist) setenv("CRA_AUTH_SERVER_ALLOWLIST", allowlist, 1);
}
#endif
