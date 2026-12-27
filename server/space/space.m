// mecua space: a second display for the agent, and a small window into it.
//
// The preview is a portal, not a remote control. Step in and the real cursor moves into the space, so clicks,
// typing and menus are the real thing. Push past an edge to come back.
//
// Built and run by `mecua space`.
#import <Cocoa/Cocoa.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Carbon/Carbon.h>
#import <spawn.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <sys/un.h>

// CGVirtualDisplay is a private Apple API. Everything that depends on it is in makeDisplay.
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)w height:(NSUInteger)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned int hiDPI;
@property(nonatomic, strong) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, strong) NSString *name;
@property(nonatomic) unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property(nonatomic) CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(nonatomic, readonly) unsigned int displayID;
@end

static const CGFloat W = 1440, H = 900;       // the space
static const CGFloat kSmall = 320, kBar = 40, kMargin = 20, kRadius = 14, kSliver = 12;
static const CGFloat kPull = 110;             // how far to pull a tucked preview before it lets go of the edge
static const CGFloat kPush = 24, kPushTop = 120; // how far to push past an edge to leave; more at the menu bar

typedef void (^Reply)(NSString *text, int code);

#pragma mark - Views

static NSView *glass(NSView *content, CGFloat radius) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) { NSGlassEffectView *v = [[NSGlassEffectView alloc] initWithFrame:content.frame]; v.cornerRadius = radius; v.contentView = content; return v; }
#endif
    NSVisualEffectView *v = [[NSVisualEffectView alloc] initWithFrame:content.frame]; v.material = NSVisualEffectMaterialHUDWindow; v.blendingMode = NSVisualEffectBlendingModeWithinWindow; v.state = NSVisualEffectStateActive;
    v.wantsLayer = YES; v.layer.cornerRadius = radius; v.layer.masksToBounds = YES; content.frame = v.bounds; [v addSubview:content]; return v;
}
static NSImage *symbol(NSString *name, NSString *label, CGFloat size) {
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:label] imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightSemibold]];
}

// A glass button that brightens under the pointer.
@interface Glyph : NSButton
@end
@implementation Glyph
+ (instancetype)symbol:(NSString *)name label:(NSString *)label title:(NSString *)title size:(NSSize)size target:(id)t action:(SEL)a {
    Glyph *b = [[Glyph alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    b.bordered = NO; b.target = t; b.action = a; b.toolTip = label; b.contentTintColor = NSColor.whiteColor; b.image = symbol(name, label, title ? 13 : 12); b.accessibilityLabel = label;
    b.imagePosition = title ? NSImageLeading : NSImageOnly; b.imageHugsTitle = YES;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:title ? [@" " stringByAppendingString:title] : @"" attributes:@{NSForegroundColorAttributeName: NSColor.whiteColor, NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]}];
    b.wantsLayer = YES; b.layer.cornerRadius = size.height / 2; [(NSButtonCell *)b.cell setHighlightsBy:NSNoCellMask];
    [b addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:b userInfo:nil]];
    return b;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseEntered:(NSEvent *)e { self.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.22].CGColor; }
- (void)mouseExited:(NSEvent *)e { self.layer.backgroundColor = nil; }
@end

@interface TapButton : NSButton
@end
@implementation TapButton
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
@end

// Holds the live picture. The picture keeps its shape and hangs from the inner side, so the preview can slide
// out of the screen edge and grow without ever squashing.
@interface Root : NSView
@property(strong) NSView *picture, *strip;
@property(nonatomic) CGFloat bar;
@property(nonatomic) BOOL right;
@property(copy) void (^onHover)(void);
@property(copy) void (^onDrag)(NSPoint p, BOOL began);
@property(copy) void (^onDragEnd)(void);
@property(readonly) BOOL dragging;
@end
@implementation Root { NSPoint _down; NSTimer *_follow; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)layout {
    [super layout];
    NSSize s = self.bounds.size; CGFloat w = MAX(kSmall, s.width), h = w * H / W;
    CGFloat x = self.right ? 0 : s.width - w;
    self.picture.frame = NSMakeRect(x, self.bar, w, h); self.strip.frame = NSMakeRect(x, 0, w, kBar);
}
- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; self.needsLayout = YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas.copy) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)e { self.onHover(); }
- (void)mouseExited:(NSEvent *)e { self.onHover(); }
- (void)mouseDown:(NSEvent *)e { _down = NSEvent.mouseLocation; }
// macOS stops sending drag events when the window changes size under the button, as the tucked strip does.
// So a drag, once begun, follows the pointer until the button is up.
- (void)mouseDragged:(NSEvent *)e {
    NSPoint p = NSEvent.mouseLocation; if (_dragging || hypot(p.x - _down.x, p.y - _down.y) < 4) return;
    _dragging = YES; self.onDrag(_down, YES);
    __weak Root *me = self;
    _follow = [NSTimer timerWithTimeInterval:1 / 120. repeats:YES block:^(NSTimer *t) { if (NSEvent.pressedMouseButtons & 1) me.onDrag(NSEvent.mouseLocation, NO); else [me finish]; }];
    [NSRunLoop.mainRunLoop addTimer:_follow forMode:NSRunLoopCommonModes];
}
- (void)mouseUp:(NSEvent *)e { [self finish]; }
- (void)finish { if (!_dragging) return; self.onDrag(NSEvent.mouseLocation, NO); [_follow invalidate]; _dragging = NO; self.onDragEnd(); }
@end

#pragma mark - Space

typedef NS_ENUM(int, Preview) { Shown, Tucked, Hidden };

@interface Space : NSObject <NSApplicationDelegate, NSMenuDelegate, SCStreamOutput, SCStreamDelegate>
- (void)handle:(NSArray<NSString *> *)args reply:(Reply)reply;
- (void)cancelAsk;
- (void)windowAppeared:(AXUIElementRef)w;
- (void)toggle;
- (void)letGo;
@end

static Space *gSpace;
static void serve(void);
static void onWindow(AXObserverRef o, AXUIElementRef el, CFStringRef n, void *ctx) { [gSpace windowAppeared:el]; }
static OSStatus onHotKey(EventHandlerCallRef c, EventRef e, void *ctx) {
    EventHotKeyID k; GetEventParameter(e, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof k, NULL, &k);
    if (k.id == 2) [gSpace letGo]; else [gSpace toggle]; return noErr;
}

static double since(CGEventType t) { return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, t); }
static CGPoint cursor(void) { CGEventRef e = CGEventCreate(NULL); CGPoint p = CGEventGetLocation(e); CFRelease(e); return p; }
static void warp(CGPoint p) { CGWarpMouseCursorPosition(p); CGAssociateMouseAndMouseCursorPosition(true); }

// The pointer is never left in the space. Safe from any thread.
static CGRect gRect; static CGDirectDisplayID gSpaceID; static _Atomic double gBeat;
static BOOL pointerInSpace(void) { return CGRectContainsPoint(gRect, cursor()); }
static void bringBack(void) {
    CGPoint p = cursor(), to = CGPointZero; CGFloat least = CGFLOAT_MAX; CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n);
    for (int i = 0; i < (int)n; i++) if (ids[i] != gSpaceID) {
        CGRect r = CGRectInset(CGDisplayBounds(ids[i]), 3, 3); CGPoint q = CGPointMake(MIN(MAX(p.x, CGRectGetMinX(r)), CGRectGetMaxX(r)), MIN(MAX(p.y, CGRectGetMinY(r)), CGRectGetMaxY(r)));
        CGFloat d = hypot(p.x - q.x, p.y - q.y); if (d < least) { least = d; to = q; }
    }
    // Slipped in through the corner: put it back there. Otherwise the middle of the main display, where it is easy to find.
    CGRect m = CGDisplayBounds(CGMainDisplayID());
    warp(pointerInSpace() && least < 40 ? to : CGPointMake(CGRectGetMidX(m), CGRectGetMidY(m)));
}

@implementation Space {
    CGVirtualDisplay *_vd; NSString *_parkedBy; CGRect _rect;                 // the space, in global top-left coordinates
    SCStream *_stream; dispatch_queue_t _frames;
    NSPanel *_panel; Root *_root; NSView *_picture, *_bar, *_controls, *_enter, *_tuckView, *_hideView, *_grip, *_hint; Glyph *_tuck; NSTextField *_label;
    NSStatusItem *_status; NSMenu *_menu;
    Preview _preview; BOOL _right, _inside, _grown, _hover, _peek; int _hints;
    NSPoint _spot, _grab; CGFloat _lag; CFTimeInterval _loose; // the picture's centre; where it is held; easing off the edge
    id _moves; CGFloat _push; NSDate *_entered; dispatch_source_t _guard;
    NSRunningApplication *_userApp;                      // whatever the user was last in, outside the space
    NSMutableDictionary<NSNumber *, id> *_apps;          // pid -> AXObserver, for apps that live here
    int _placed, _bounces; NSDate *_bounceStart;
    Reply _ask; NSString *_askText;
}

- (BOOL)makeDisplay {
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings"), M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) return NO;
    CGVirtualDisplayDescriptor *d = [D new];
    d.queue = dispatch_get_main_queue(); d.name = @"Mecua space"; d.maxPixelsWide = W; d.maxPixelsHigh = H;
    d.sizeInMillimeters = CGSizeMake(W * 0.2, H * 0.2); d.productID = 0x5ACE; d.vendorID = 0x3456; d.serialNum = 1;
    _vd = [[V alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [S new]; s.hiDPI = 0; s.modes = @[[[M alloc] initWithWidth:W height:H refreshRate:60]];
    if (!_vd || ![_vd applySettings:s]) return NO;
    for (int i = 0; i < 60 && !CGDisplayIsActive(_vd.displayID); i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    if (!CGDisplayIsActive(_vd.displayID)) return NO;
    [self parkDisplay];
    return YES;
}

// A monitor came, went or moved. Park again only when it wasn't the space itself that moved.
- (NSString *)others {
    CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n); NSMutableString *s = [NSMutableString new];
    for (int i = 0; i < (int)n; i++) if (ids[i] != _vd.displayID) [s appendFormat:@"%u%@", ids[i], NSStringFromRect(NSRectFromCGRect(CGDisplayBounds(ids[i])))];
    return s;
}
- (void)displaysChanged {
    gRect = _rect = CGDisplayBounds(_vd.displayID);
    if (![_parkedBy isEqual:[self others]]) [self parkDisplay];
    [self layout:NO];
}

// Put the space where it meets the other displays at a corner and never along an edge, so the pointer can't slide in.
- (void)parkDisplay {
    CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n); CGDisplayConfigRef c;
    CGPoint want = CGPointMake(CGRectGetMaxX(CGDisplayBounds(CGMainDisplayID())), CGRectGetMaxY(CGDisplayBounds(CGMainDisplayID()))); BOOL found = NO;
    for (int i = 0; i < (int)n && !found; i++) { // the main display comes first
        if (ids[i] == _vd.displayID) continue; CGRect d = CGDisplayBounds(ids[i]);
        CGPoint corners[] = {{CGRectGetMaxX(d), CGRectGetMaxY(d)}, {CGRectGetMinX(d) - W, CGRectGetMaxY(d)}, {CGRectGetMaxX(d), CGRectGetMinY(d) - H}, {CGRectGetMinX(d) - W, CGRectGetMinY(d) - H}};
        for (int k = 0; k < 4 && !found; k++) {
            BOOL clear = YES; CGRect me = {corners[k], {W, H}};
            for (int j = 0; j < (int)n; j++) if (ids[j] != _vd.displayID) {
                CGRect o = CGDisplayBounds(ids[j]); // how far they overlap on each axis; 0 is touching
                CGFloat ox = MIN(CGRectGetMaxX(me), CGRectGetMaxX(o)) - MAX(me.origin.x, o.origin.x), oy = MIN(CGRectGetMaxY(me), CGRectGetMaxY(o)) - MAX(me.origin.y, o.origin.y);
                if ((ox > 0 && oy >= 0) || (oy > 0 && ox >= 0)) clear = NO;
            }
            if (clear) { want = corners[k]; found = YES; }
        }
    }
    if (!CGPointEqualToPoint(CGDisplayBounds(_vd.displayID).origin, want) && CGBeginDisplayConfiguration(&c) == 0) {
        CGConfigureDisplayOrigin(c, _vd.displayID, want.x, want.y);
        CGCompleteDisplayConfiguration(c, kCGConfigureForAppOnly);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
    }
    _parkedBy = [self others]; gSpaceID = _vd.displayID; gRect = _rect = CGDisplayBounds(_vd.displayID);
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    _apps = [NSMutableDictionary new]; _right = YES;
    _userApp = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (![self makeDisplay]) { fprintf(stderr, "macOS refused the display\n"); exit(1); }
    [self makePanel];
    [self makeStatusItem];
    [self startCapture];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(activated:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(quit:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *x) { [self displaysChanged]; }];
    EventTypeSpec t = {kEventClassKeyboard, kEventHotKeyPressed}; EventHotKeyRef k;
    InstallApplicationEventHandler(onHotKey, 1, &t, NULL, NULL);
    if (RegisterEventHotKey(kVK_Space, controlKey | optionKey, (EventHotKeyID){'mspc', 1}, GetApplicationEventTarget(), 0, &k)) fprintf(stderr, "another app uses control-option-space\n");
    if (RegisterEventHotKey(kVK_Escape, controlKey | optionKey, (EventHotKeyID){'mspc', 2}, GetApplicationEventTarget(), 0, &k)) fprintf(stderr, "another app uses control-option-escape\n");
    AXUIElementRef all = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(all, 1); CFRelease(all); // a frozen app must not freeze this one
    [self startGuard];
    serve();
}

#pragma mark Preview

- (void)makePanel {
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kSmall, kSmall * H / W) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    _panel.level = NSFloatingWindowLevel; _panel.opaque = NO; _panel.backgroundColor = NSColor.clearColor; _panel.hasShadow = YES;
    _panel.hidesOnDeactivate = NO; _panel.becomesKeyOnlyIfNeeded = YES; _panel.title = @"Mecua space"; _panel.allowsToolTipsWhenApplicationIsInactive = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
    _panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    _root = [[Root alloc] initWithFrame:_panel.contentView.bounds];
    _root.wantsLayer = YES; _root.layer.cornerRadius = kRadius; _root.layer.cornerCurve = kCACornerCurveContinuous; _root.layer.masksToBounds = YES;
    _root.layer.backgroundColor = [NSColor colorWithWhite:.11 alpha:1].CGColor;
    __weak Space *me = self;
    _root.onHover = ^{ [me hover]; };
    _root.onDrag = ^(NSPoint p, BOOL began) { if (began) [me grabbed:p]; else [me dragged:p]; };
    _root.onDragEnd = ^{ [me dropped]; };
    _menu = [NSMenu new]; _menu.delegate = self; _root.menu = _menu;
    _panel.contentView = _root;

    _picture = [[NSView alloc] initWithFrame:_root.bounds];
    _picture.wantsLayer = YES; _picture.layer.contentsGravity = kCAGravityResize; _picture.layer.minificationFilter = kCAFilterTrilinear;
    _root.picture = _picture; [_root addSubview:_picture];

    // Controls: only there while the pointer is.
    _controls = [[NSView alloc] initWithFrame:_picture.bounds]; _controls.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _controls.wantsLayer = YES; _controls.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.35].CGColor; _controls.alphaValue = 0; _controls.hidden = YES;
    NSSize s = _controls.bounds.size;
    _hideView = glass([Glyph symbol:@"xmark" label:@"Hide. Bring it back from the menu bar" title:nil size:NSMakeSize(28, 28) target:self action:@selector(hide)], 14);
    _hideView.frame = NSMakeRect(10, s.height - 38, 28, 28); _hideView.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    _tuck = [Glyph symbol:@"arrow.right.to.line" label:@"Tuck into the screen edge" title:nil size:NSMakeSize(28, 28) target:self action:@selector(tuck)];
    _tuckView = glass(_tuck, 14); _tuckView.frame = NSMakeRect(s.width - 38, s.height - 38, 28, 28); _tuckView.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    _enter = glass([Glyph symbol:@"cursorarrow.rays" label:@"Use the agent's screen (⌃⌥Space)" title:@"Step in" size:NSMakeSize(104, 36) target:self action:@selector(enter)], 18);
    _enter.frame = NSMakeRect((s.width - 104) / 2, (s.height - 36) / 2, 104, 36); _enter.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    for (NSView *v in @[_hideView, _tuckView, _enter]) [_controls addSubview:v];
    [_picture addSubview:_controls];

    // The grip on the sliver that stays when tucked.
    _grip = [NSView new]; _grip.wantsLayer = YES; _grip.layer.cornerRadius = 1.5; _grip.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.85].CGColor; _grip.hidden = YES;
    [_root addSubview:_grip];

    NSTextField *hint = [NSTextField labelWithString:@"Push past an edge to leave, or press ⌃⌥Esc"];
    hint.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium]; hint.textColor = NSColor.whiteColor; [hint sizeToFit];
    NSView *pad = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, hint.frame.size.width + 28, 32)]; hint.frameOrigin = NSMakePoint(14, 8); [pad addSubview:hint];
    _hint = glass(pad, 16); _hint.frame = NSMakeRect((s.width - pad.frame.size.width) / 2, 28, pad.frame.size.width, 32); _hint.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin; _hint.hidden = YES;
    [_picture addSubview:_hint];

    _bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSmall, kBar)];
    _bar.hidden = YES; _root.strip = _bar;
    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium]; _label.lineBreakMode = NSLineBreakByTruncatingTail;
    _label.frame = NSMakeRect(14, 12, kSmall - 14 - 104, 16); _label.autoresizingMask = NSViewWidthSizable;
    TapButton *done = [TapButton buttonWithTitle:@"Done" target:self action:@selector(done)];
    done.controlSize = NSControlSizeSmall; done.frame = NSMakeRect(kSmall - 64, 8, 54, 24); done.autoresizingMask = NSViewMinXMargin;
    TapButton *skip = [TapButton buttonWithImage:symbol(@"xmark", @"Not now", 11) target:self action:@selector(skip)];
    skip.bordered = NO; skip.contentTintColor = NSColor.secondaryLabelColor; skip.frame = NSMakeRect(kSmall - 92, 8, 24, 24); skip.autoresizingMask = NSViewMinXMargin; skip.toolTip = @"Not now";
    for (NSView *v in @[_label, skip, done]) [_bar addSubview:v];
    [_root addSubview:_bar];
    NSRect v = NSScreen.screens.firstObject.visibleFrame;
    _spot = NSMakePoint(NSMaxX(v) - kMargin - kSmall / 2, NSMinY(v) + kMargin + kSmall * H / W / 2);
    [self layout:NO];
}

- (void)makeStatusItem {
    _status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    _status.button.toolTip = @"Mecua space"; _status.menu = _menu; [self layout:NO];
}

- (void)menuNeedsUpdate:(NSMenu *)m {
    [m removeAllItems];
    if (_askText) { [m addItemWithTitle:_askText action:nil keyEquivalent:@""]; [m addItem:NSMenuItem.separatorItem]; }
    void (^add)(NSString *, NSString *, SEL) = ^(NSString *t, NSString *icon, SEL a) { NSMenuItem *i = [m addItemWithTitle:t action:a keyEquivalent:@""]; i.target = self; i.image = [NSImage imageWithSystemSymbolName:icon accessibilityDescription:nil]; };
    add(@"Step In", @"cursorarrow.rays", @selector(enter));
    m.itemArray.lastObject.keyEquivalent = @" "; m.itemArray.lastObject.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
    add(@"Bring Pointer Back", @"cursorarrow", @selector(letGo)); m.itemArray.lastObject.keyEquivalent = @"\e"; m.itemArray.lastObject.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
    if (_preview != Shown) add(@"Show Preview", @"pip", @selector(show));
    if (_preview != Tucked) add(@"Tuck into Edge", @"arrow.right.to.line", @selector(tuck));
    if (_preview != Hidden) add(@"Hide Preview", @"eye.slash", @selector(hide));
    [m addItem:NSMenuItem.separatorItem];
    add(@"Close Space", @"xmark", @selector(stop));
}

// Tucked, and nothing needs the whole preview right now.
- (BOOL)atEdge { return _preview == Tucked && !_ask && !_grown; }

// The usable part of the screen the preview is on. Never the space itself.
- (NSRect)area {
    NSScreen *best = NSScreen.screens.firstObject; CGFloat least = CGFLOAT_MAX;
    for (NSScreen *s in NSScreen.screens) {
        if ([s.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == _vd.displayID) continue;
        NSRect f = s.frame; CGFloat d = hypot(MAX(MAX(NSMinX(f) - _spot.x, _spot.x - NSMaxX(f)), 0), MAX(MAX(NSMinY(f) - _spot.y, _spot.y - NSMaxY(f)), 0));
        if (d < least) { least = d; best = s; }
    }
    return best.visibleFrame;
}

- (NSRect)frame {
    NSRect v = [self area]; CGFloat bar = _ask ? kBar : 0, w = kSmall, x = _spot.x;
    if (_grown) w = MIN(W, MIN(v.size.width * .7, (v.size.height * .85 - bar) * W / H));
    CGFloat h = round(w * H / W);
    if ([self atEdge]) {
        if (!_peek) w = kSliver;
        return NSMakeRect(_right ? NSMaxX(v) - w : NSMinX(v), round(MIN(MAX(_spot.y - h / 2, NSMinY(v)), NSMaxY(v) - h)), w, h);
    }
    if (_preview == Tucked) x = _right ? NSMaxX(v) - kMargin - kSmall / 2 : NSMinX(v) + kMargin + kSmall / 2;
    // Around the same centre, pushed back on screen where it would stick out.
    CGFloat gap = _grown ? kMargin : 0;
    return NSMakeRect(round(MIN(MAX(x - w / 2, NSMinX(v) + gap), NSMaxX(v) - w - gap)), round(MIN(MAX(_spot.y - h / 2 - bar, NSMinY(v) + gap), NSMaxY(v) - h - bar - gap)), w, h + bar);
}

- (void)style {
    BOOL asking = _ask != nil, edge = [self atEdge]; CGFloat h = [self frame].size.height;
    _bar.hidden = !asking; _label.stringValue = _askText ?: @""; _label.toolTip = _askText;
    _root.bar = asking ? kBar : 0; _root.right = _right; _root.needsLayout = YES;
    _root.layer.borderWidth = asking || _inside ? 2 : 0;
    _root.layer.borderColor = (asking ? NSColor.systemOrangeColor : NSColor.controlAccentColor).CGColor;
    CACornerMask left = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner, right = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    _root.layer.maskedCorners = !edge ? left | right : _right ? left : right;
    _grip.hidden = !edge || _peek; _grip.frame = NSMakeRect((kSliver - 3) / 2, (h - 32) / 2, 3, 32);
    _tuck.image = symbol(edge ? @"pin.fill" : _right ? @"arrow.right.to.line" : @"arrow.left.to.line", edge ? @"Keep on screen" : @"Tuck into the screen edge", 12);
    _tuck.toolTip = _tuck.accessibilityLabel = edge ? @"Keep on screen" : @"Tuck into the screen edge"; _tuck.action = edge ? @selector(show) : @selector(tuck);
    _status.button.image = [NSImage imageWithSystemSymbolName:asking ? @"exclamationmark.bubble.fill" : @"pip" accessibilityDescription:asking ? @"Mecua space needs you" : @"Mecua space"];
    _status.button.contentTintColor = asking ? NSColor.systemOrangeColor : nil;
}

- (void)layout:(BOOL)animate {
    [self style];
    BOOL visible = _preview != Hidden || _ask || _grown; NSRect f = [self frame];
    BOOL was = _panel.visible; if (visible && !was) { [_panel setFrame:f display:YES]; _panel.alphaValue = 0; [_panel orderFrontRegardless]; }
    BOOL still = !animate || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = still ? 0 : .24; c.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :.9 :.25 :1];
        [self->_panel.animator setFrame:f display:YES]; self->_panel.animator.alphaValue = visible ? 1 : 0;
    } completionHandler:^{
        if (self->_preview == Hidden && !self->_ask && !self->_grown) [self->_panel orderOut:nil];
        [self->_panel invalidateShadow]; [self hover];
    }];
}

- (void)controls:(BOOL)on {
    if (on) _controls.hidden = NO;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) { c.duration = .15; self->_controls.animator.alphaValue = on; } completionHandler:^{ if (self->_controls.alphaValue == 0) self->_controls.hidden = YES; }];
}

- (void)after:(double)s do:(dispatch_block_t)b { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, s * NSEC_PER_SEC), dispatch_get_main_queue(), b); }
- (BOOL)pointed { return _panel.visible && !_inside && (_root.dragging || NSPointInRect(NSEvent.mouseLocation, NSInsetRect(_panel.frame, -1, -1))); }

// Icons while the pointer is here. When tucked, slide out for as long as it stays.
- (void)hover {
    BOOL on = [self pointed]; if (on == _hover) return; _hover = on;
    [self controls:on && (![self atEdge] || _peek)];
    if ([self atEdge] && on != _peek) [self after:on ? .1 : .3 do:^{
        if (self->_hover != on || [self pointed] != on || ![self atEdge] || self->_peek == on) return;
        self->_peek = on; [self layout:YES]; [self controls:on];
    }];
    if (_grown && !_inside && !on) [self after:.15 do:^{ if (!self->_inside && ![self pointed]) { self->_grown = NO; [self layout:YES]; } }];
}

- (void)grabbed:(NSPoint)p {
    if ([self atEdge] && !_peek) { _peek = YES; [self layout:NO]; [self controls:YES]; }
    _grab = NSMakePoint(p.x - _panel.frame.origin.x, p.y - _panel.frame.origin.y); _lag = 0;
}
// A tucked preview slides along its edge. Pull it well away and it lets go.
- (void)dragged:(NSPoint)p {
    NSPoint o = NSMakePoint(p.x - _grab.x, p.y - _grab.y); NSRect f = _panel.frame;
    if ([self atEdge]) {
        NSRect v = [self area]; CGFloat pull = _right ? NSMaxX(v) - f.size.width - o.x : o.x - NSMinX(v);
        _spot.y = o.y + f.size.height / 2;
        if (pull < kPull) { [_panel setFrameOrigin:[self frame].origin]; return; }
        _preview = Shown; _peek = NO; _lag = o.x - f.origin.x; _loose = CACurrentMediaTime(); [self style];
    }
    // Catch up with the pointer instead of jumping to it.
    if (_lag) { double t = (CACurrentMediaTime() - _loose) / .16; if (t >= 1) _lag = 0; else o.x -= _lag * pow(1 - t, 3); }
    [_panel setFrameOrigin:o];
}
- (void)dropped {
    _lag = 0;
    if (![self atEdge]) {
        NSRect f = _panel.frame; CGFloat bar = _ask ? kBar : 0;
        _spot = NSMakePoint(NSMidX(f), NSMinY(f) + bar + (f.size.height - bar) / 2);
        NSRect v = [self area]; _right = _spot.x > NSMidX(v); _peek = _grown = NO;
        _preview = MAX(NSMaxX(f) - NSMaxX(v), NSMinX(v) - NSMinX(f)) > f.size.width / 4 ? Tucked : Shown; // left hanging over the side
    }
    [self layout:YES];
}
- (void)show {
    [self stepOut:NULL restore:YES];
    if (_preview == Tucked) { NSRect v = [self area]; _spot.x = _right ? NSMaxX(v) - kMargin - kSmall / 2 : NSMinX(v) + kMargin + kSmall / 2; }
    _preview = Shown; _peek = NO; [self layout:YES];
}
- (void)hide { [self stepOut:NULL restore:YES]; _preview = Hidden; _peek = _grown = NO; [self layout:YES]; }
- (void)tuck { [self stepOut:NULL restore:YES]; _right = _spot.x > NSMidX([self area]); _preview = Tucked; _peek = _grown = NO; [self controls:NO]; [self layout:YES]; }
- (void)enter { [self stepIn:CGPointMake(.5, .5)]; }

- (SCStreamConfiguration *)config:(int)fps {
    SCStreamConfiguration *c = [SCStreamConfiguration new];
    c.width = W; c.height = H; c.showsCursor = YES; c.pixelFormat = kCVPixelFormatType_32BGRA; c.queueDepth = 4;
    c.minimumFrameInterval = CMTimeMake(1, fps); return c;
}
- (void)startCapture {
    _frames = dispatch_queue_create("mecua.space.frames", DISPATCH_QUEUE_SERIAL);
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *err) {
        SCDisplay *mine; for (SCDisplay *d in content.displays) if (d.displayID == self->_vd.displayID) mine = d;
        if (!mine) { fprintf(stderr, "no preview: %s\n", err.localizedDescription.UTF8String ?: "display not found"); return; }
        self->_stream = [[SCStream alloc] initWithFilter:[[SCContentFilter alloc] initWithDisplay:mine excludingWindows:@[]] configuration:[self config:15] delegate:self];
        [self->_stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:self->_frames error:nil];
        [self->_stream startCaptureWithCompletionHandler:^(NSError *e) { if (e) fprintf(stderr, "no preview: %s\n", e.localizedDescription.UTF8String); }];
    }];
}
- (void)stream:(SCStream *)s didOutputSampleBuffer:(CMSampleBufferRef)b ofType:(SCStreamOutputType)t {
    CVImageBufferRef img = CMSampleBufferGetImageBuffer(b); if (!img) return;
    id surface = (__bridge id)CVPixelBufferGetIOSurface(img); if (!surface) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [CATransaction begin]; [CATransaction setDisableActions:YES]; self->_picture.layer.contents = surface; [CATransaction commit]; });
}
- (void)stream:(SCStream *)s didStopWithError:(NSError *)e { fprintf(stderr, "preview stopped: %s\n", e.localizedDescription.UTF8String); }

#pragma mark Stepping in and out

// The rule: the pointer may be in the space only while the user is inside and the preview is large. Whatever breaks
// it (another app coming forward, a small or hidden preview, the pointer slipping in) ends here.
- (void)startGuard {
    gBeat = CACurrentMediaTime();
    _guard = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_guard, DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC, 30 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(_guard, ^{ gBeat = CACurrentMediaTime(); [self check]; });
    dispatch_resume(_guard);
    // If this app itself freezes, a second thread still brings the pointer back.
    [NSThread detachNewThreadWithBlock:^{ for (;;) { usleep(300000); if (CACurrentMediaTime() - gBeat > 1.5 && pointerInSpace()) bringBack(); } }];
}
- (void)check {
    BOOL there = pointerInSpace();
    if (_inside && -_entered.timeIntervalSinceNow < .2) return;
    if (_inside && (!there || !_grown || !_panel.visible)) [self stepOut:NULL restore:YES];
    else if (!_inside && there) bringBack();
}
- (void)letGo { if (_inside) [self stepOut:NULL restore:YES]; bringBack(); }

- (void)stepIn:(CGPoint)u {
    if (_inside) return;
    _inside = _grown = YES; _push = 0; _entered = [NSDate date];
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (front && !_apps[@(front.processIdentifier)]) _userApp = front;
    _hover = _peek = NO; [self controls:NO]; [self layout:YES];
    if (_hints++ < 3) { _hint.hidden = NO; _hint.alphaValue = 1; [self after:2.5 do:^{ [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) { c.duration = .4; self->_hint.animator.alphaValue = 0; } completionHandler:^{ self->_hint.hidden = YES; }]; }]; }
    [_stream updateConfiguration:[self config:60] completionHandler:nil];
    warp(CGPointMake(_rect.origin.x + MIN(MAX(u.x, .01), .99) * W, _rect.origin.y + MIN(MAX(u.y, .01), .99) * H));
    _moves = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskMouseMoved handler:^(NSEvent *e) { [self moved:e]; }];
}

- (void)moved:(NSEvent *)e {
    if (!_inside) return;
    CGPoint p = cursor();
    if (!CGRectContainsPoint(CGRectInset(_rect, -1, -1), p)) { [self check]; return; }
    CGFloat x = p.x - _rect.origin.x, y = p.y - _rect.origin.y, out = 0, need = kPush;
    if (x <= 1 && e.deltaX < 0) out = -e.deltaX; else if (x >= W - 2 && e.deltaX > 0) out = e.deltaX;
    else if (y >= H - 2 && e.deltaY > 0) out = e.deltaY; else if (y <= 1 && e.deltaY < 0) { out = -e.deltaY; need = kPushTop; }
    if (out == 0) { if (x > 2 && x < W - 3 && y > 2 && y < H - 3) _push = 0; return; }
    if ((_push += out) < need) return;
    // Come out on the same side of the preview.
    NSRect f = _panel.frame; CGFloat bar = _ask ? kBar : 0, ih = f.size.height - bar, top = NSScreen.screens.firstObject.frame.size.height - NSMaxY(f);
    CGPoint to = CGPointMake(f.origin.x + x / W * f.size.width, top + y / H * ih);
    if (x <= 1) to.x = f.origin.x - 8; else if (x >= W - 2) to.x = NSMaxX(f) + 8; else if (y <= 1) to.y = top - 8; else to.y = top + ih + (bar ? bar / 2 : 8);
    [self stepOut:&to restore:YES];
}

- (void)stepOut:(CGPoint *)to restore:(BOOL)restore {
    if (!_inside) return;
    _inside = NO; _hint.hidden = YES; if (_moves) { [NSEvent removeMonitor:_moves]; _moves = nil; }
    if (to) warp(*to); else if (pointerInSpace()) bringBack();
    [_stream updateConfiguration:[self config:15] completionHandler:nil];
    if (restore) [self giveBack];
    // Stay large while the pointer is on the preview, so Done is where it was.
    _grown = NSPointInRect(NSEvent.mouseLocation, _panel.frame) && to; [self layout:YES];
}

- (void)toggle { if (_inside) [self letGo]; else [self enter]; }

// Hand the keyboard back to the user's app. macOS may accept a request and ignore it, so check, and ask again.
- (void)giveBack { [self giveBack:4]; }
- (void)giveBack:(int)tries {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication, *u = _userApp;
    if (_inside || !u || u.terminated || [front isEqual:u]) return;
    [u activateWithOptions:0];
    AXUIElementRef a = AXUIElementCreateApplication(u.processIdentifier); AXUIElementSetAttributeValue(a, kAXFrontmostAttribute, kCFBooleanTrue); CFRelease(a);
    if (tries > 1) [self after:.1 do:^{ if ([self->_userApp isEqual:u]) [self giveBack:tries - 1]; }];
}

// An app in the space that pushes itself to the front gets sent back, unless the user did it.
- (void)activated:(NSNotification *)n {
    NSRunningApplication *a = n.userInfo[NSWorkspaceApplicationKey]; BOOL ours = _apps[@(a.processIdentifier)] != nil;
    BOOL clicked = since(kCGEventLeftMouseDown) < .5, switched = (CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) & kCGEventFlagMaskCommand) || since(kCGEventFlagsChanged) < .4;
    if (_inside) { if (!ours && !clicked) { _userApp = a; [self stepOut:NULL restore:NO]; } return; }
    if (!ours) { _userApp = a; return; }
    if (clicked || switched) return;
    if (!_bounceStart || -_bounceStart.timeIntervalSinceNow > 3) { _bounceStart = [NSDate date]; _bounces = 0; }
    if (++_bounces <= 5) [self giveBack];
}

#pragma mark Apps

- (void)quit:(NSNotification *)n { [_apps removeObjectForKey:@([n.userInfo[NSWorkspaceApplicationKey] processIdentifier])]; }

- (void)windowAppeared:(AXUIElementRef)w {
    CFTypeRef pv = NULL, sv = NULL; CGPoint p; CGSize s;
    if (AXUIElementCopyAttributeValue(w, kAXPositionAttribute, &pv) || AXUIElementCopyAttributeValue(w, kAXSizeAttribute, &sv)) { if (pv) CFRelease(pv); return; }
    AXValueGetValue(pv, kAXValueCGPointType, &p); AXValueGetValue(sv, kAXValueCGSizeType, &s); CFRelease(pv); CFRelease(sv);
    if (CGRectContainsPoint(_rect, CGPointMake(p.x + s.width / 2, p.y + s.height / 2))) return;
    CGSize fit = CGSizeMake(MIN(s.width, W - 40), MIN(s.height, H - 70)); int step = (_placed++ % 6) * 24;
    CGPoint to = CGPointMake(_rect.origin.x + round((W - fit.width) / 2) + step, _rect.origin.y + 30 + round((H - 30 - fit.height) / 2) + step / 2);
    AXValueRef pos = AXValueCreate(kAXValueCGPointType, &to), size = AXValueCreate(kAXValueCGSizeType, &fit);
    AXUIElementSetAttributeValue(w, kAXPositionAttribute, pos);
    if (!CGSizeEqualToSize(fit, s)) { AXUIElementSetAttributeValue(w, kAXSizeAttribute, size); AXUIElementSetAttributeValue(w, kAXPositionAttribute, pos); }
    CFRelease(pos); CFRelease(size);
}

- (int)place:(pid_t)pid {
    AXUIElementRef a = AXUIElementCreateApplication(pid); CFArrayRef ws = NULL; int n = 0;
    AXUIElementSetMessagingTimeout(a, 1);
    if (!AXUIElementCopyAttributeValue(a, kAXWindowsAttribute, (CFTypeRef *)&ws) && ws) { n = (int)CFArrayGetCount(ws); for (int i = 0; i < n; i++) [self windowAppeared:CFArrayGetValueAtIndex(ws, i)]; CFRelease(ws); }
    CFRelease(a); return n;
}

- (void)show:(pid_t)pid { AXUIElementRef a = AXUIElementCreateApplication(pid); AXUIElementSetAttributeValue(a, kAXHiddenAttribute, kCFBooleanFalse); CFRelease(a); }

- (void)adopt:(NSRunningApplication *)app tries:(int)tries then:(Reply)reply {
    NSNumber *pid = @(app.processIdentifier);
    if (!_apps[pid]) {
        AXObserverRef o; AXUIElementRef a = AXUIElementCreateApplication(pid.intValue);
        if (AXObserverCreate(pid.intValue, onWindow, &o) == 0) {
            if (AXObserverAddNotification(o, a, kAXWindowCreatedNotification, NULL) == 0) { CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), kCFRunLoopCommonModes); _apps[pid] = (__bridge_transfer id)o; } else CFRelease(o);
        }
        CFRelease(a);
    }
    if (_apps[pid] && [self place:pid.intValue] > 0) {
        [self show:pid.intValue];
        reply([NSString stringWithFormat:@"%@ is in the space (pid %@)", app.localizedName, pid], 0); return;
    }
    if (tries <= 0) { [self show:pid.intValue]; reply([NSString stringWithFormat:@"%@ is open with no window yet. Its windows will go to the space.", app.localizedName], _apps[pid] ? 0 : 1); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self adopt:app tries:tries - 1 then:reply]; });
}

- (void)open:(NSString *)name items:(NSArray<NSString *> *)items take:(BOOL)take reply:(Reply)reply {
    if (!AXIsProcessTrusted()) { reply(@"Turn on Accessibility for the app that started this, so it can move windows.", 1); return; }
    NSWorkspace *ws = NSWorkspace.sharedWorkspace; NSURL *url = [ws URLForApplicationWithBundleIdentifier:name];
    if (!url && [name hasPrefix:@"/"]) url = [NSURL fileURLWithPath:name];
    for (NSString *dir in @[@"/Applications", @"/System/Applications", @"/System/Applications/Utilities", [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"]]) {
        if (url) break; NSString *p = [dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"app"]];
        if ([NSFileManager.defaultManager fileExistsAtPath:p]) url = [NSURL fileURLWithPath:p];
    }
    if (!url) { reply([NSString stringWithFormat:@"No app called %@", name], 1); return; }
    for (NSRunningApplication *r in ws.runningApplications)
        if ([r.bundleURL.URLByResolvingSymlinksInPath isEqual:url.URLByResolvingSymlinksInPath] && !_apps[@(r.processIdentifier)] && !take) {
            reply([NSString stringWithFormat:@"%@ is already open on the user's screen. Ask them first, then use --take to move it.", r.localizedName], 2); return;
        }
    NSWorkspaceOpenConfiguration *c = [NSWorkspaceOpenConfiguration configuration]; c.activates = NO; c.addsToRecentItems = NO; c.hides = YES; // hidden until its windows are in place
    void (^opened)(NSRunningApplication *, NSError *) = ^(NSRunningApplication *app, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (app) [self adopt:app tries:100 then:reply]; else reply(e.localizedDescription, 1); });
    };
    NSMutableArray *urls = [NSMutableArray new]; for (NSString *i in items) [urls addObject:[i containsString:@"://"] ? [NSURL URLWithString:i] : [NSURL fileURLWithPath:i]];
    if (urls.count) [ws openURLs:urls withApplicationAtURL:url configuration:c completionHandler:opened];
    else [ws openApplicationAtURL:url configuration:c completionHandler:opened];
}

#pragma mark Asking

- (void)ask:(NSString *)text reply:(Reply)reply {
    if (_ask) { reply(@"Already waiting for the user", 1); return; }
    _ask = reply; _askText = text; _peek = NO; [self layout:YES];
}
- (void)answer:(NSString *)t code:(int)c { Reply r = _ask; if (!r) return; _ask = nil; _askText = nil; if (!_inside) _grown = NO; [self layout:YES]; r(t, c); }
- (void)done { [self answer:@"done" code:0]; }
- (void)skip { [self answer:@"not now" code:3]; }
- (void)cancelAsk { [self answer:@"cancelled" code:1]; }

#pragma mark Commands

- (void)stop { [self stepOut:NULL restore:YES]; [self cancelAsk]; [_panel orderOut:nil]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; }); }

- (void)handle:(NSArray<NSString *> *)a reply:(Reply)reply {
    NSString *c = a.firstObject, *rest = a.count > 1 ? a[1] : nil;
    if ([c isEqual:@"open"] && rest) {
        NSMutableArray *items = [[a subarrayWithRange:NSMakeRange(2, a.count - 2)] mutableCopy]; [items removeObject:@"--take"];
        [self open:rest items:items take:[a containsObject:@"--take"] reply:reply];
    }
    else if ([c isEqual:@"ask"] && rest) [self ask:rest reply:reply];
    else if ([c isEqual:@"stop"]) { reply(@"closed", 0); [self stop]; }
    else if ([c isEqual:@"status"]) {
        NSMutableArray *names = [NSMutableArray new]; for (NSNumber *p in _apps) [names addObject:[NSRunningApplication runningApplicationWithProcessIdentifier:p.intValue].localizedName ?: p.stringValue];
        NSDictionary *d = @{@"display": @(_vd.displayID), @"frame": @[@(_rect.origin.x), @(_rect.origin.y), @(_rect.size.width), @(_rect.size.height)], @"apps": names, @"userInside": @(_inside), @"asking": _askText ?: NSNull.null, @"preview": @[@"shown", @"tucked", @"hidden"][_preview], @"previewWindow": @(_panel.windowNumber)};
        reply([[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:nil] encoding:NSUTF8StringEncoding], 0);
    } else reply(@"unknown command", 1);
}
@end

#pragma mark - Socket and command line

static struct sockaddr_un address(void) {
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    strlcpy(a.sun_path, [NSTemporaryDirectory() stringByAppendingPathComponent:@"mecua-space.sock"].fileSystemRepresentation, sizeof a.sun_path); return a;
}
static int dial(void) { struct sockaddr_un a = address(); int s = socket(AF_UNIX, SOCK_STREAM, 0); if (connect(s, (struct sockaddr *)&a, sizeof a) == 0) return s; close(s); return -1; }

static void serve(void) {
    struct sockaddr_un a = address(); unlink(a.sun_path);
    int s = socket(AF_UNIX, SOCK_STREAM, 0); umask(077);
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 8)) { perror("socket"); exit(1); }
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ for (;;) {
        int c = accept(s, NULL, NULL); if (c < 0) continue; int one = 1; setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            char buf[8192]; ssize_t n = read(c, buf, sizeof buf); if (n <= 0) { close(c); return; }
            NSArray *args = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:buf length:n] options:0 error:nil];
            if (![args isKindOfClass:NSArray.class]) { close(c); return; }
            __block BOOL answered = NO;
            dispatch_async(dispatch_get_main_queue(), ^{ [gSpace handle:args reply:^(NSString *t, int code) { answered = YES; dprintf(c, "%d%s\n", code, t.UTF8String); shutdown(c, SHUT_RDWR); }]; });
            // If the agent goes away while it waits, take its question down.
            while (read(c, buf, sizeof buf) > 0) {}
            dispatch_async(dispatch_get_main_queue(), ^{ if (!answered && [args.firstObject isEqual:@"ask"]) [gSpace cancelAsk]; close(c); });
        });
    } });
}

static int run(void) {
    int s = dial(); if (s >= 0) { close(s); return 0; }
    [NSApplication sharedApplication]; NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
    gSpace = [Space new]; NSApp.delegate = gSpace;
    static dispatch_source_t t[3]; int sig[] = {SIGTERM, SIGINT, SIGHUP};
    for (int i = 0; i < 3; i++) { signal(sig[i], SIG_IGN); t[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, sig[i], 0, dispatch_get_main_queue()); dispatch_source_set_event_handler(t[i], ^{ [gSpace stop]; }); dispatch_resume(t[i]); }
    [NSApp run]; return 0;
}

static int start(const char *self) {
    int s = dial(); if (s >= 0) { close(s); puts("already open"); return 0; }
    extern char **environ; pid_t pid; posix_spawnattr_t at; posix_spawnattr_init(&at); posix_spawnattr_setflags(&at, POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT);
    posix_spawn_file_actions_t fa; posix_spawn_file_actions_init(&fa); NSString *log = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mecua-space.log"];
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0); posix_spawn_file_actions_addopen(&fa, 1, log.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0600); posix_spawn_file_actions_adddup2(&fa, 1, 2);
    if (posix_spawn(&pid, self, &fa, &at, (char *[]){(char *)self, "run", NULL}, environ)) { perror("space"); return 1; }
    for (int i = 0; i < 100; i++) { usleep(100000); if ((s = dial()) >= 0) { close(s); puts("open"); return 0; } if (waitpid(pid, NULL, WNOHANG) == pid) break; }
    fprintf(stderr, "The space didn't open. See %s\n", log.UTF8String); return 1;
}

int main(int c, const char **v) { @autoreleasepool {
    NSMutableArray *a = [NSMutableArray new]; for (int i = 1; i < c; i++) [a addObject:@(v[i])];
    NSString *cmd = a.firstObject;
    if ([cmd isEqual:@"run"]) return run();
    if ([cmd isEqual:@"start"]) return start(NSBundle.mainBundle.executablePath.fileSystemRepresentation);
    if (![@[@"open", @"ask", @"status", @"stop"] containsObject:cmd ?: @""]) {
        puts("space start            open the agent's display and its preview\nspace open APP [FILE]  open an app there, without taking focus\nspace ask \"MESSAGE\"    ask the user to step in; waits for Done\nspace status           what is going on, as JSON\nspace stop             close it");
        return cmd ? 1 : 0;
    }
    if ([cmd isEqual:@"open"]) for (NSUInteger i = 2; i < a.count; i++) if (![a[i] hasPrefix:@"--"] && ![a[i] containsString:@"://"]) a[i] = [NSURL fileURLWithPath:a[i]].path;
    int s = dial(); if (s < 0) { fprintf(stderr, "No space is open. Run: space start\n"); return 1; }
    NSData *d = [NSJSONSerialization dataWithJSONObject:a options:0 error:nil]; write(s, d.bytes, d.length);
    NSMutableData *r = [NSMutableData new]; char buf[4096]; ssize_t n; while ((n = read(s, buf, sizeof buf)) > 0) [r appendBytes:buf length:n];
    if (r.length < 2) return 1;
    if ([cmd isEqual:@"stop"]) for (int i = 0; i < 50 && (s = dial()) >= 0; i++) { close(s); usleep(100000); } // closed means closed
    int code = ((char *)r.bytes)[0] - '0'; fwrite((char *)r.bytes + 1, 1, r.length - 1, code ? stderr : stdout); return code;
} }
