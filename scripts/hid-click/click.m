// click: a real left click, through the window server as a mouse sends it, for scenarios about what a click on
// an app that isn't in front does (#659: Weft comes forward for it before AppKit makes it active).
//   click <pid> <x> <y> [n]   top-left screen points, n clicks (2 a double click, as a mouse sends it: click states 1
//                         then 2 at the system's pace; 0 only moves the pointer there, #743); clicks only when the window in front at that point is <pid>'s
//                         (the Dock's and Notification Centre's full-screen layers aside), so it never lands in
//                         another app; prints "clicked <x> <y>", or what is there instead and exits 3
//   click <pid> - <n>          read the point from stdin as "x y" while the app finds it
// Built by scripts/scenario.sh's `click` lines.
#import <AppKit/AppKit.h>

static NSString* OwnerAt(CGPoint p, pid_t* pid) {
  NSArray* list = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
                                                               kCGNullWindowID));
  for (NSDictionary* w in list) {
    NSString* owner = w[(id)kCGWindowOwnerName];
    if ([w[(id)kCGWindowLayer] intValue] >= 1000 || [w[(id)kCGWindowAlpha] doubleValue] <= 0) continue;
    CGRect r;
    if (!CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(id)kCGWindowBounds], &r) || !CGRectContainsPoint(r, p)) continue;
    if ([owner isEqualToString:@"Window Server"]) continue;
    pid_t candidate = [w[(id)kCGWindowOwnerPID] intValue];
    // Only resolve apps at the point. Names are localised ("Notification Centre" on a British Mac).
    NSString* bundle = [NSRunningApplication runningApplicationWithProcessIdentifier:candidate].bundleIdentifier;
    if ([@[ @"com.apple.dock", @"com.apple.notificationcenterui" ] containsObject:bundle ?: @""]) continue;
    *pid = candidate;
    return owner ?: @"?";
  }
  *pid = 0;
  return @"nothing";
}

static BOOL ReadPoint(CGPoint* point) {
  char line[64], space, end;
  int x, y;
  if (!fgets(line, sizeof(line), stdin) ||
      sscanf(line, "%9d%c%9d%c", &x, &space, &y, &end) != 4 || space != ' ' || end != '\n' || x < 0 || y < 0) return NO;
  *point = CGPointMake(x, y);
  return YES;
}

int main(int argc, const char* argv[]) {
  @autoreleasepool {
    if (argc < 4) { fprintf(stderr, "usage: click <pid> <x> <y> [clicks]\n"); return 2; }
    pid_t want = atoi(argv[1]);
    if (want <= 0) { fprintf(stderr, "expected a positive process id\n"); return 2; }
    double started = NSProcessInfo.processInfo.systemUptime;
    CGPoint p;
    int clicks;
    if (!strcmp(argv[2], "-")) {
      if (!ReadPoint(&p)) { printf("no click point\n"); return 2; }
      clicks = MAX(0, atoi(argv[3]));
    } else {
      p = CGPointMake(atof(argv[2]), atof(argv[3]));
      clicks = argc > 4 ? MAX(0, atoi(argv[4])) : 1;
    }
    double gotPoint = NSProcessInfo.processInfo.systemUptime;
    pid_t pid;
    NSString* owner = OwnerAt(p, &pid);
    if (pid != want) { printf("not clicked: %s (pid %d) is in front at %.0f %.0f\n", owner.UTF8String, pid, p.x, p.y); return 3; }
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    double ready = NSProcessInfo.processInfo.systemUptime;
    CGEventRef move = CGEventCreateMouseEvent(src, kCGEventMouseMoved, p, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, move);
    CFRelease(move);
    // A single click follows the move directly (#807). A move alone still gives hover time to settle.
    if (clicks != 1) [NSThread sleepForTimeInterval:0.15];
    for (int n = 1; n <= clicks; n++) {
      CGEventType types[] = {kCGEventLeftMouseDown, kCGEventLeftMouseUp};
      for (int i = 0; i < 2; i++) {
        CGEventRef e = CGEventCreateMouseEvent(src, types[i], p, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(e, kCGMouseEventClickState, n);
        CGEventPost(kCGHIDEventTap, e);
        CFRelease(e);
        [NSThread sleepForTimeInterval:0.08];
      }
    }
    CFRelease(src);
    fprintf(stderr, "helper probe start %.4f point %.4f ready %.4f\n", started, gotPoint, ready);
    printf("%s %.0f %.0f%s\n", clicks == 0 ? "moved" : "clicked", p.x, p.y, clicks == 2 ? " twice" : "");
    return 0;
  }
}
