// The framework implements the bridge in engine/chromium/weft/bridge.mm.
// SwiftPM links this AppKit shim.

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
