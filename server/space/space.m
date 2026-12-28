// mecua space: displays for agents, and a small window into each.
//
// A Space is one display and its preview. A Deck is a stack of previews, often of one, and is what the user moves,
// tucks and hides. The Hub has them all, and is alone in charge of where the pointer may be.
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
#import <sys/file.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <sys/un.h>

// CGVirtualDisplay is a private Apple API. Everything that depends on it is in openDisplay.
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

static const CGFloat W = 1440, H = 900;       // a space
static const int kMost = 6;                   // spaces at once
static const CGFloat kSmall = 320, kBar = 40, kMargin = 20, kRadius = 14, kSliver = 12;
static const CGFloat kGap = 12, kRise = 9, kInset = 12; // between previews side by side; how cards behind peek out
static const CGFloat kPull = 110;             // how far to pull a tucked preview before it lets go of the edge
static const CGFloat kPush = 24, kPushTop = 120; // how far to push past an edge to leave; more at the menu bar

typedef void (^Reply)(NSString *text, int code);
static void after(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, s * NSEC_PER_SEC), dispatch_get_main_queue(), b); }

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
@property(nonatomic) NSString *text;
@end
@implementation Glyph
+ (instancetype)symbol:(NSString *)name label:(NSString *)label title:(NSString *)title size:(NSSize)size target:(id)t action:(SEL)a {
    Glyph *b = [[Glyph alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    b.bordered = NO; b.target = t; b.action = a; b.toolTip = label; b.contentTintColor = NSColor.whiteColor; b.image = symbol(name, label, title ? 13 : 12); b.accessibilityLabel = label;
    b.imagePosition = title ? NSImageLeading : NSImageOnly; b.imageHugsTitle = YES;
    b.text = title;
    b.wantsLayer = YES; b.layer.cornerRadius = size.height / 2; [(NSButtonCell *)b.cell setHighlightsBy:NSNoCellMask];
    [b addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:b userInfo:nil]];
    return b;
}
- (void)setText:(NSString *)t {
    _text = t; self.attributedTitle = [[NSAttributedString alloc] initWithString:t ? [@" " stringByAppendingString:t] : @"" attributes:@{NSForegroundColorAttributeName: NSColor.whiteColor, NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]}];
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
@property(nonatomic) CGFloat bar, least; // the message bar's height; the picture's smallest width
@property(nonatomic) BOOL right;
@property(copy) void (^onHover)(void), (^onClick)(void), (^onFlip)(int by);
@property(copy) void (^onDrag)(NSPoint p, BOOL began);
@property(copy) void (^onDragEnd)(void);
@property(readonly) BOOL dragging;
@end
@implementation Root { NSPoint _down; NSTimer *_follow; CGFloat _rolled; CFTimeInterval _flipped; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)layout {
    [super layout];
    NSSize s = self.bounds.size; CGFloat w = MAX(self.least, s.width), h = w * H / W;
    CGFloat x = self.right ? 0 : s.width - w;
    self.picture.frame = NSMakeRect(x, self.bar, w, h); self.strip.frame = NSMakeRect(x, self.bar - kBar, w, kBar);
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
    _follow = [NSTimer timerWithTimeInterval:1 / 120. repeats:YES block:^(NSTimer *t) { Root *r = me; if (!r) [t invalidate]; else if (NSEvent.pressedMouseButtons & 1) r.onDrag(NSEvent.mouseLocation, NO); else [r finish]; }];
    [NSRunLoop.mainRunLoop addTimer:_follow forMode:NSRunLoopCommonModes];
}
- (void)mouseUp:(NSEvent *)e { if (_dragging) [self finish]; else self.onClick(); }
// One card for each push of the wheel or swipe, however far it rolls on.
- (void)scrollWheel:(NSEvent *)e {
    if (e.momentumPhase || CACurrentMediaTime() - _flipped < .3) { _rolled = 0; return; }
    CGFloat d = fabs(e.scrollingDeltaY) > fabs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX;
    if (e.phase == NSEventPhaseBegan || d * _rolled < 0) _rolled = 0;
    _rolled += d; if (fabs(_rolled) < (e.hasPreciseScrollingDeltas ? 24 : 1)) return;
    self.onFlip(_rolled < 0 ? 1 : -1); _rolled = 0; _flipped = CACurrentMediaTime();
}
- (void)finish { if (!_dragging) return; self.onDrag(NSEvent.mouseLocation, NO); [_follow invalidate]; _dragging = NO; self.onDragEnd(); }
@end

#pragma mark - Displays and the pointer

typedef NS_ENUM(int, Preview) { Shown, Tucked, Hidden };

static double since(CGEventType t) { return CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, t); }
static CGPoint cursor(void) { CGEventRef e = CGEventCreate(NULL); CGPoint p = CGEventGetLocation(e); CFRelease(e); return p; }
static void warp(CGPoint p) { CGWarpMouseCursorPosition(p); CGAssociateMouseAndMouseCursorPosition(true); }

// A space is known by the numbers openDisplay gives it. This and what follows is safe from any thread.
static const unsigned kVendor = 0x3456, kProduct = 0x5ACE;
static BOOL isSpace(CGDirectDisplayID d) { return CGDisplayVendorNumber(d) == kVendor && CGDisplayModelNumber(d) == kProduct; }
static _Atomic double gBeat;
static struct stat gSelf; // the program file, as it was when this one started
static const double kRest = 600;
static BOOL pointerInSpace(void) {
    CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetDisplaysWithPoint(cursor(), 16, ids, &n);
    for (int i = 0; i < (int)n; i++) if (isSpace(ids[i])) return YES; return NO;
}
static void bringBack(void) {
    CGPoint p = cursor(), to = CGPointZero; CGFloat least = CGFLOAT_MAX; CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n);
    for (int i = 0; i < (int)n; i++) if (!isSpace(ids[i])) {
        CGRect r = CGRectInset(CGDisplayBounds(ids[i]), 3, 3); CGPoint q = CGPointMake(MIN(MAX(p.x, CGRectGetMinX(r)), CGRectGetMaxX(r)), MIN(MAX(p.y, CGRectGetMinY(r)), CGRectGetMaxY(r)));
        CGFloat d = hypot(p.x - q.x, p.y - q.y); if (d < least) { least = d; to = q; }
    }
    if (least == CGFLOAT_MAX) return; // no real display on, so there is nowhere better
    // Slipped in through the corner: put it back there. Otherwise the middle of the main display, where it is easy to find.
    CGRect m = CGDisplayBounds(CGMainDisplayID());
    warp(pointerInSpace() && least < 40 ? to : CGPointMake(CGRectGetMidX(m), CGRectGetMidY(m)));
}

static BOOL windowFrame(AXUIElementRef w, CGRect *f) {
    CFTypeRef p = NULL, s = NULL; BOOL ok = !AXUIElementCopyAttributeValue(w, kAXPositionAttribute, &p) && !AXUIElementCopyAttributeValue(w, kAXSizeAttribute, &s);
    if (ok) { AXValueGetValue(p, kAXValueCGPointType, &f->origin); AXValueGetValue(s, kAXValueCGSizeType, &f->size); }
    if (p) CFRelease(p); if (s) CFRelease(s); return ok;
}
static CGPoint middle(CGRect r) { return CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }
// To the middle of a display, smaller if it has to be. The next one lands a little further along.
static void putWindow(AXUIElementRef w, CGRect f, CGRect on, int n) {
    CGSize fit = CGSizeMake(MIN(f.size.width, on.size.width - 40), MIN(f.size.height, on.size.height - 70)); int step = (n % 6) * 24;
    CGPoint to = CGPointMake(on.origin.x + round((on.size.width - fit.width) / 2) + step, on.origin.y + 30 + round((on.size.height - 30 - fit.height) / 2) + step / 2);
    AXValueRef pos = AXValueCreate(kAXValueCGPointType, &to), size = AXValueCreate(kAXValueCGSizeType, &fit);
    AXUIElementSetAttributeValue(w, kAXPositionAttribute, pos);
    if (!CGSizeEqualToSize(fit, f.size)) { AXUIElementSetAttributeValue(w, kAXSizeAttribute, size); AXUIElementSetAttributeValue(w, kAXPositionAttribute, pos); }
    CFRelease(pos); CFRelease(size);
}
static NSArray *windowsOf(pid_t pid) {
    AXUIElementRef a = AXUIElementCreateApplication(pid); CFArrayRef ws = NULL; AXUIElementSetMessagingTimeout(a, 1);
    AXUIElementCopyAttributeValue(a, kAXWindowsAttribute, (CFTypeRef *)&ws); CFRelease(a); return CFBridgingRelease(ws) ?: @[];
}

#pragma mark - Interfaces

@class Deck;

@interface Space : NSObject <SCStreamOutput, SCStreamDelegate>
@property(readonly) NSString *name, *label;             // label is nil when there is nothing worth saying
@property(readonly) CGDirectDisplayID display;
@property CGRect rect;                                  // in global top-left coordinates
@property(readonly) NSMutableDictionary<NSNumber *, id> *apps; // pid -> AXObserver, for apps that live here
@property(weak) Deck *deck;
@property(readonly) NSPanel *panel;
@property(readonly) Root *root;
@property BOOL grown, target;                           // large; about to have another preview dropped on it
@property(readonly) Reply ask;
@property(readonly) NSString *askText;
- (instancetype)initWithName:(NSString *)name by:(NSString *)by;
- (void)openDisplay:(int)serial then:(void (^)(BOOL ok))then;
- (void)startCapture:(int)tries;
@property(readonly) BOOL live;                          // the preview shows what is there now
- (void)takeOver:(Space *)old;                          // its display, once it is shut
- (void)shut;
- (void)style;
- (void)controls:(BOOL)on;
- (void)say:(NSString *)text for:(double)seconds;       // over the picture; nil takes it away
@property(readonly) BOOL settling;                      // an app is just being opened here
- (void)open:(NSString *)name items:(NSArray<NSString *> *)items take:(BOOL)take reply:(Reply)reply;
- (void)windowAppeared:(AXUIElementRef)w;
- (void)forget:(NSNumber *)pid;
- (void)ask:(NSString *)text reply:(Reply)reply;
- (void)cancelAsk;
@end

@interface Deck : NSObject
@property(readonly) NSMutableArray<Space *> *cards;     // the front one first
@property(nonatomic) NSPoint spot;                      // the centre of the front picture
@property Preview preview;
@property(readonly) BOOL right, peek, fan;
@property(readonly) Space *front;
- (NSRect)area;
- (BOOL)atEdge;
- (int)depth:(Space *)s;
- (void)layout:(BOOL)animate;
- (void)add:(NSArray<Space *> *)cards inFront:(BOOL)front;
- (Deck *)pull:(Space *)s;
- (void)bring:(Space *)s;
- (void)askFirst;
- (void)flip:(int)by;
- (void)fanOut;
- (void)fold;
- (void)show; - (void)tuck; - (void)hide;
- (void)look:(Space *)s say:(NSString *)text;
- (void)hover;
- (void)tick;
- (void)grabbed:(NSPoint)p; - (void)dragged:(NSPoint)p; - (void)dropped;
@end

@interface Hub : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(readonly) NSMutableArray<Space *> *spaces;
@property(readonly) NSMutableArray<Deck *> *decks;
@property(readonly) Space *inside;                      // the space the user is in
- (dispatch_block_t)handle:(NSDictionary *)request reply:(Reply)reply;
- (Space *)home:(pid_t)pid;
- (Deck *)newDeck:(Space *)s at:(NSPoint)spot;
- (void)stepInto:(Space *)s;
- (void)stepOut:(CGPoint *)to restore:(BOOL)restore;
- (void)toggle;
- (void)letGo;
- (void)giveBack;
- (void)styleStatus;
- (void)fill:(NSMenu *)m for:(Space *)s;
- (void)stopAll;
@end

static Hub *gHub;
static void serve(void), stopServing(void);
static void onWindow(AXObserverRef o, AXUIElementRef el, CFStringRef n, void *ctx) { pid_t pid = 0; AXUIElementGetPid(el, &pid); [[gHub home:pid] windowAppeared:el]; }
static OSStatus onHotKey(EventHandlerCallRef c, EventRef e, void *ctx) {
    EventHotKeyID k; GetEventParameter(e, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof k, NULL, &k);
    if (k.id == 2) [gHub letGo]; else [gHub toggle]; return noErr;
}

#pragma mark - Space

@interface Space () <NSMenuDelegate>
@end

@implementation Space {
    CGVirtualDisplay *_vd; NSString *_by; SCStream *_stream; dispatch_queue_t _frames; int _fps, _placed;
    NSView *_picture, *_bar, *_controls, *_tag, *_fanView, *_grip, *_hint; Glyph *_tuck, *_fan; NSTextField *_message, *_hintText; BOOL _controlled; int _said; double _came; BOOL _seeking;
}

- (instancetype)initWithName:(NSString *)name by:(NSString *)by {
    self = [super init]; _name = name; _by = by; _apps = [NSMutableDictionary new];
    NSString *task = [name isEqual:@"Space"] ? nil : name; _label = by && task ? [NSString stringWithFormat:@"%@ · %@", by, task] : task ?: by;
    return self;
}

- (void)openDisplay:(int)serial then:(void (^)(BOOL))then {
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), S = NSClassFromString(@"CGVirtualDisplaySettings"), M = NSClassFromString(@"CGVirtualDisplayMode"), V = NSClassFromString(@"CGVirtualDisplay");
    if (!D || !S || !M || !V) { then(NO); return; }
    CGVirtualDisplayDescriptor *d = [D new];
    d.queue = dispatch_get_main_queue(); d.name = @"Mecua space"; d.maxPixelsWide = W; d.maxPixelsHigh = H;
    d.sizeInMillimeters = CGSizeMake(W * 0.2, H * 0.2); d.productID = kProduct; d.vendorID = kVendor; d.serialNum = serial;
    _vd = [[V alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [S new]; s.hiDPI = 0; s.modes = @[[[M alloc] initWithWidth:W height:H refreshRate:60]];
    if (!_vd || ![_vd applySettings:s]) { _vd = nil; then(NO); return; }
    _display = _vd.displayID; [self wait:60 then:then];
}
- (void)wait:(int)tries then:(void (^)(BOOL))then {
    if (CGDisplayIsActive(_display)) { _rect = CGDisplayBounds(_display); [self makePanel]; then(YES); }
    else if (!tries) { _vd = nil; then(NO); }
    else after(.05, ^{ [self wait:tries - 1 then:then]; });
}
- (void)takeOver:(Space *)old { _vd = old->_vd; old->_vd = nil; _display = old.display; _rect = old.rect; [self makePanel]; }
- (void)shut { [_panel orderOut:nil]; for (NSNumber *p in _apps.allKeys) [self forget:p]; [_stream stopCaptureWithCompletionHandler:nil]; _stream = nil; }

#pragma mark Preview

- (void)makePanel {
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kSmall, kSmall * H / W) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    _panel.level = NSFloatingWindowLevel; _panel.opaque = NO; _panel.backgroundColor = NSColor.clearColor; _panel.hasShadow = YES; _panel.releasedWhenClosed = NO;
    _panel.hidesOnDeactivate = NO; _panel.becomesKeyOnlyIfNeeded = YES; _panel.title = _label ?: @"Mecua space"; _panel.allowsToolTipsWhenApplicationIsInactive = YES;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
    _panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    _root = [[Root alloc] initWithFrame:_panel.contentView.bounds]; _root.least = kSmall;
    _root.wantsLayer = YES; _root.layer.cornerRadius = kRadius; _root.layer.cornerCurve = kCACornerCurveContinuous; _root.layer.masksToBounds = YES;
    _root.layer.backgroundColor = [NSColor colorWithWhite:.11 alpha:1].CGColor;
    __weak Space *me = self;
    _root.onHover = ^{ [me.deck hover]; };
    _root.onClick = ^{ Deck *d = me.deck; if (d.fan) { [d bring:me]; [d fold]; } else if (d.front != me) [d fanOut]; };
    _root.onFlip = ^(int by) { [me.deck flip:by]; };
    _root.onDrag = ^(NSPoint p, BOOL began) { if (began && me.deck.fan) [me.deck pull:me]; if (began) [me.deck grabbed:p]; else [me.deck dragged:p]; };
    _root.onDragEnd = ^{ [me.deck dropped]; };
    _root.menu = [NSMenu new]; _root.menu.delegate = self;
    _panel.contentView = _root;

    _picture = [[NSView alloc] initWithFrame:_root.bounds];
    _picture.wantsLayer = YES; _picture.layer.contentsGravity = kCAGravityResize; _picture.layer.minificationFilter = kCAFilterTrilinear;
    _root.picture = _picture; [_root addSubview:_picture];

    // Controls: only there while the pointer is.
    _controls = [[NSView alloc] initWithFrame:_picture.bounds]; _controls.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _controls.wantsLayer = YES; _controls.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.35].CGColor; _controls.alphaValue = 0; _controls.hidden = YES;
    NSSize s = _controls.bounds.size;
    NSView *hide = glass([Glyph symbol:@"xmark" label:@"Hide. Bring it back from the menu bar" title:nil size:NSMakeSize(28, 28) target:self action:@selector(hide)], 14);
    hide.frame = NSMakeRect(10, s.height - 38, 28, 28); hide.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    _tuck = [Glyph symbol:@"arrow.right.to.line" label:@"Tuck into the screen edge" title:nil size:NSMakeSize(28, 28) target:self action:@selector(tuck)];
    NSView *tuck = glass(_tuck, 14); tuck.frame = NSMakeRect(s.width - 38, s.height - 38, 28, 28); tuck.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    NSView *enter = glass([Glyph symbol:@"cursorarrow.rays" label:@"Use the agent's screen (⌃⌥Space)" title:@"Step in" size:NSMakeSize(104, 36) target:self action:@selector(enter)], 18);
    enter.frame = NSMakeRect((s.width - 104) / 2, (s.height - 36) / 2, 104, 36); enter.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    _fan = [Glyph symbol:@"square.stack" label:@"Show the whole stack. Or scroll to flip through it" title:@"2" size:NSMakeSize(50, 28) target:self action:@selector(fanOut)];
    _fanView = glass(_fan, 14); _fanView.frame = NSMakeRect(s.width - 60, 10, 50, 28); _fanView.autoresizingMask = NSViewMinXMargin | NSViewMaxYMargin;
    for (NSView *v in @[hide, tuck, enter, _fanView]) [_controls addSubview:v];
    [_picture addSubview:_controls];

    // Whose it is and what for, in one quiet line.
    if (_label) {
        NSTextField *t = [NSTextField labelWithString:_label]; t.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium]; t.textColor = [NSColor colorWithWhite:1 alpha:.92]; t.lineBreakMode = NSLineBreakByTruncatingTail; [t sizeToFit];
        CGFloat w = MIN(ceil(t.frame.size.width), kSmall - 96); t.frame = NSMakeRect(8, 2.5, w, t.frame.size.height);
        _tag = [[NSView alloc] initWithFrame:NSMakeRect(8, 8, w + 16, 19)]; _tag.wantsLayer = YES; _tag.layer.cornerRadius = 9.5; _tag.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.55].CGColor;
        _tag.autoresizingMask = NSViewMaxXMargin | NSViewMaxYMargin; [_tag addSubview:t]; [_picture addSubview:_tag];
    }

    // The grip on the sliver that stays when tucked.
    _grip = [NSView new]; _grip.wantsLayer = YES; _grip.layer.cornerRadius = 1.5; _grip.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:.85].CGColor; _grip.hidden = YES;
    [_root addSubview:_grip];

    _hintText = [NSTextField labelWithString:@""]; _hintText.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium]; _hintText.textColor = NSColor.whiteColor;
    _hint = [NSView new]; _hint.wantsLayer = YES; _hint.layer.cornerRadius = 16; _hint.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:.65].CGColor; [_hint addSubview:_hintText]; _hint.hidden = YES;
    _hint.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin;
    [_picture addSubview:_hint];

    _bar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSmall, kBar)];
    _bar.hidden = YES; _root.strip = _bar;
    _message = [NSTextField labelWithString:@""];
    _message.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium]; _message.lineBreakMode = NSLineBreakByTruncatingTail;
    _message.frame = NSMakeRect(14, 12, kSmall - 14 - 104, 16); _message.autoresizingMask = NSViewWidthSizable;
    TapButton *done = [TapButton buttonWithTitle:@"Done" target:self action:@selector(done)];
    done.controlSize = NSControlSizeSmall; done.frame = NSMakeRect(kSmall - 64, 8, 54, 24); done.autoresizingMask = NSViewMinXMargin;
    TapButton *skip = [TapButton buttonWithImage:symbol(@"xmark", @"Not now", 11) target:self action:@selector(skip)];
    skip.bordered = NO; skip.contentTintColor = NSColor.secondaryLabelColor; skip.frame = NSMakeRect(kSmall - 92, 8, 24, 24); skip.autoresizingMask = NSViewMinXMargin; skip.toolTip = @"Not now";
    for (NSView *v in @[_message, skip, done]) [_bar addSubview:v];
    [_root addSubview:_bar];
}

- (void)menuNeedsUpdate:(NSMenu *)m { [gHub fill:m for:self]; }
- (void)hide { [_deck hide]; }
- (void)tuck { if ([_deck atEdge]) [_deck show]; else [_deck tuck]; }
- (void)enter { [gHub stepInto:self]; }
- (void)fanOut { [_deck fanOut]; }

// Everything about how it looks where it is now. Deck decides where that is.
- (void)style {
    Deck *d = _deck; BOOL asking = _ask != nil, edge = [d atEdge], thin = edge && !d.peek, right = d.right; int depth = [d depth:self];
    _bar.hidden = !asking; _message.stringValue = _askText ?: @""; _message.toolTip = _askText;
    _root.bar = asking ? kBar : 0; _root.right = right; _root.least = kSmall - 2 * kInset * depth; _root.needsLayout = YES;
    _root.layer.borderWidth = asking || _target || gHub.inside == self ? 2 : 0;
    _root.layer.borderColor = (asking && !_target ? NSColor.systemOrangeColor : NSColor.controlAccentColor).CGColor;
    CACornerMask left = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner, rest = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    _root.layer.maskedCorners = !edge ? left | rest : right ? left : rest;
    _picture.layer.opacity = 1 - .28 * depth;
    _grip.hidden = !thin; _grip.frame = NSMakeRect((kSliver - 3) / 2, (kSmall * H / W - 32) / 2, 3, 32);
    _tag.hidden = thin || _grown; _fanView.hidden = d.fan || d.cards.count < 2 || _grown; _fan.text = @(d.cards.count).stringValue;
    _tuck.image = symbol(edge ? @"pin.fill" : right ? @"arrow.right.to.line" : @"arrow.left.to.line", edge ? @"Keep on screen" : @"Tuck into the screen edge", 12);
    _tuck.toolTip = _tuck.accessibilityLabel = edge ? @"Keep on screen" : @"Tuck into the screen edge";
    // Watch closely only what can be seen.
    [self pace:gHub.inside == self ? 60 : depth || thin || (d.preview == Hidden && !asking) ? 2 : 15];
}
- (void)controls:(BOOL)on {
    if (on == _controlled) return; _controlled = on; if (on) _controls.hidden = NO;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) { c.duration = .15; self->_controls.animator.alphaValue = on; } completionHandler:^{ if (!self->_controlled) self->_controls.hidden = YES; }];
}
- (void)say:(NSString *)text for:(double)seconds {
    int me = ++_said; _hint.hidden = !text; if (!text) return;
    _hintText.stringValue = text; [_hintText sizeToFit]; _hintText.frameOrigin = NSMakePoint(14, 8); CGFloat w = _hintText.frame.size.width + 28;
    _hint.frame = NSMakeRect(round((_picture.bounds.size.width - w) / 2), 38, w, 32); _hint.alphaValue = 1;
    after(seconds, ^{ if (me != self->_said) return; [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) { c.duration = .4; self->_hint.animator.alphaValue = 0; } completionHandler:^{ if (me == self->_said) self->_hint.hidden = YES; }]; });
}
- (BOOL)settling { return CACurrentMediaTime() - _came < 2; }

- (SCStreamConfiguration *)config {
    SCStreamConfiguration *c = [SCStreamConfiguration new];
    c.width = W; c.height = H; c.showsCursor = YES; c.pixelFormat = kCVPixelFormatType_32BGRA; c.queueDepth = 4;
    c.minimumFrameInterval = CMTimeMake(1, _fps); return c;
}
- (void)pace:(int)fps { if (fps == _fps) return; _fps = fps; [_stream updateConfiguration:[self config] completionHandler:nil]; }
- (void)startCapture:(int)tries { if (_seeking || _stream) return; _seeking = YES; [self seek:tries]; }
// Sleep, a lock or macOS itself can end a capture. Keep trying for as long as the space is open.
- (void)lost:(NSString *)why { fprintf(stderr, "no preview: %s\n", why.UTF8String ?: "display not found"); _stream = nil; if (CGPreflightScreenCaptureAccess()) after(3, ^{ [self startCapture:2]; }); }
- (BOOL)live { return _stream != nil; }
- (void)seek:(int)tries {
    if (!_frames) _frames = dispatch_queue_create("mecua.space.frames", DISPATCH_QUEUE_SERIAL);
    [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *err) { dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_panel || ![gHub.spaces containsObject:self]) { self->_seeking = NO; return; }
        SCDisplay *mine; for (SCDisplay *d in content.displays) if (d.displayID == self->_display) mine = d;
        if (!mine && tries) { after(.3, ^{ [self seek:tries - 1]; }); return; }
        self->_seeking = NO; if (!mine) { [self lost:err.localizedDescription]; return; }
        self->_stream = [[SCStream alloc] initWithFilter:[[SCContentFilter alloc] initWithDisplay:mine excludingWindows:@[]] configuration:[self config] delegate:self];
        [self->_stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:self->_frames error:nil];
        SCStream *mineNow = self->_stream; [mineNow startCaptureWithCompletionHandler:^(NSError *e) { if (e) dispatch_async(dispatch_get_main_queue(), ^{ if (self->_stream == mineNow) [self lost:e.localizedDescription]; }); }];
    }); }];
}
- (void)stream:(SCStream *)s didOutputSampleBuffer:(CMSampleBufferRef)b ofType:(SCStreamOutputType)t {
    CVImageBufferRef img = CMSampleBufferGetImageBuffer(b); if (!img) return;
    id surface = (__bridge id)CVPixelBufferGetIOSurface(img); if (!surface) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [CATransaction begin]; [CATransaction setDisableActions:YES]; self->_picture.layer.contents = surface; [CATransaction commit]; });
}
- (void)stream:(SCStream *)s didStopWithError:(NSError *)e { dispatch_async(dispatch_get_main_queue(), ^{
    if (self->_stream != s) return;
    if (e.code != SCStreamErrorUserStopped) { [self lost:e.localizedDescription]; return; }
    self->_stream = nil; self->_picture.layer.contents = nil; [self say:@"Preview stopped. Step in to restart it" for:8]; // the user did that, so it stays off
}); }

#pragma mark Apps

- (void)forget:(NSNumber *)pid {
    id o = _apps[pid]; if (!o) return;
    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource((__bridge AXObserverRef)o), kCFRunLoopCommonModes); [_apps removeObjectForKey:pid];
}

- (void)windowAppeared:(AXUIElementRef)w { CGRect f; if (windowFrame(w, &f) && !CGRectContainsPoint(_rect, middle(f))) putWindow(w, f, _rect, _placed++); }
- (NSUInteger)place:(pid_t)pid { NSArray *ws = windowsOf(pid); for (id w in ws) [self windowAppeared:(__bridge AXUIElementRef)w]; return ws.count; }

- (void)unhide:(pid_t)pid { AXUIElementRef a = AXUIElementCreateApplication(pid); AXUIElementSetAttributeValue(a, kAXHiddenAttribute, kCFBooleanFalse); CFRelease(a); }

- (void)adopt:(NSRunningApplication *)app tries:(int)tries since:(double)since then:(Reply)reply {
    NSNumber *pid = @(app.processIdentifier); Space *old = [gHub home:pid.intValue]; _came = CACurrentMediaTime();
    if (old && old != self) [old forget:pid];
    if (!_apps[pid]) {
        AXObserverRef o; AXUIElementRef a = AXUIElementCreateApplication(pid.intValue);
        if (AXObserverCreate(pid.intValue, onWindow, &o) == 0) {
            if (AXObserverAddNotification(o, a, kAXWindowCreatedNotification, NULL) == 0) { CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), kCFRunLoopCommonModes); _apps[pid] = (__bridge_transfer id)o; } else CFRelease(o);
        }
        CFRelease(a);
    }
    if (_apps[pid] && [self place:pid.intValue] > 0) {
        [self unhide:pid.intValue]; if (app.active) [gHub giveBack]; // it was the user's until now
        BOOL browser = [[NSWorkspace.sharedWorkspace URLsForApplicationsToOpenURL:[NSURL URLWithString:@"https://localhost"]] containsObject:app.bundleURL];
        reply([NSString stringWithFormat:@"%@ is in the space (pid %@)%@", app.localizedName, pid, browser ? @". Links the user opens can land here too. A page you didn't open is theirs: leave it alone, and tell them" : @""], 0); return;
    }
    if (tries <= 0 || CACurrentMediaTime() - since > 8) { [self unhide:pid.intValue]; reply([NSString stringWithFormat:@"%@ is open with no window yet. Its windows will go to the space.", app.localizedName], _apps[pid] ? 0 : 1); return; }
    after(.02, ^{ [self adopt:app tries:tries - 1 since:since then:reply]; });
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
            Space *there = [gHub home:r.processIdentifier]; NSString *where = there ? [NSString stringWithFormat:@"in another space, %@", there.name] : @"on the user's screen";
            reply([NSString stringWithFormat:@"%@ is already open %@. Ask %@ first, then use --take to move it.", r.localizedName, where, there ? @"whoever uses it" : @"them"], 2); return;
        }
    NSWorkspaceOpenConfiguration *c = [NSWorkspaceOpenConfiguration configuration]; c.activates = NO; c.addsToRecentItems = NO; c.hides = YES; // hidden until its windows are in place
    void (^opened)(NSRunningApplication *, NSError *) = ^(NSRunningApplication *app, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (app) [self adopt:app tries:100 since:CACurrentMediaTime() then:reply]; else reply(e.localizedDescription, 1); });
    };
    NSMutableArray *urls = [NSMutableArray new];
    for (NSString *i in items) {
        NSURL *u = [i containsString:@"://"] ? [NSURL URLWithString:i] : i.length ? [NSURL fileURLWithPath:i] : nil;
        if (!u) { reply([NSString stringWithFormat:@"Not a file or a valid address: %@", i], 1); return; }
        [urls addObject:u];
    }
    if (urls.count) [ws openURLs:urls withApplicationAtURL:url configuration:c completionHandler:opened];
    else [ws openApplicationAtURL:url configuration:c completionHandler:opened];
}

#pragma mark Asking

- (void)ask:(NSString *)text reply:(Reply)reply {
    if (_ask) { reply(@"Already waiting for the user", 1); return; }
    _ask = reply; _askText = text; [_deck askFirst]; [_deck layout:YES]; [gHub styleStatus];
}
- (void)answer:(NSString *)t code:(int)c {
    Reply r = _ask; if (!r) return; _ask = nil; _askText = nil;
    if (gHub.inside != self) _grown = NO; [_deck askFirst]; [_deck layout:YES]; [gHub styleStatus]; r(t, c);
}
- (void)done { [self answer:@"done" code:0]; }
- (void)skip { [self answer:@"not now" code:3]; }
- (void)cancelAsk { [self answer:@"cancelled" code:1]; }
@end

#pragma mark - Deck

@implementation Deck { NSPoint _grab; CGFloat _lag; CFTimeInterval _loose; BOOL _hover, _visited, _wasHidden; int _away, _looks; Deck *_onto; }

- (instancetype)init { self = [super init]; _cards = [NSMutableArray new]; _right = YES; return self; }
- (Space *)front { return _cards.firstObject; }
- (BOOL)asking { for (Space *s in _cards) if (s.ask) return YES; return NO; }
- (int)depth:(Space *)s { return _fan ? 0 : (int)MIN([_cards indexOfObject:s], 2); }
- (int)behind { return self.front.grown || _fan ? 0 : (int)MIN(_cards.count - 1, 2); } // how many peek out
// Tucked, and nothing needs the whole preview right now.
- (BOOL)atEdge { return _preview == Tucked && !self.asking && !self.front.grown && !_fan; }
- (BOOL)shows:(Space *)s {
    if (_preview == Hidden && !_fan) return s == self.front && (self.asking || s.grown);
    return s == self.front || _fan || (!self.front.grown && (![self atEdge] || _peek) && [_cards indexOfObject:s] <= 2);
}

// The usable part of the screen the preview is on. Never a space.
- (NSRect)area {
    NSScreen *best = NSScreen.screens.firstObject; CGFloat least = CGFLOAT_MAX;
    for (NSScreen *s in NSScreen.screens) {
        if (isSpace([s.deviceDescription[@"NSScreenNumber"] unsignedIntValue])) continue;
        NSRect f = s.frame; CGFloat d = hypot(MAX(MAX(NSMinX(f) - _spot.x, _spot.x - NSMaxX(f)), 0), MAX(MAX(NSMinY(f) - _spot.y, _spot.y - NSMaxY(f)), 0));
        if (d < least) { least = d; best = s; }
    }
    return best.visibleFrame;
}
- (CGFloat)besideEdge { NSRect v = [self area]; return _right ? NSMaxX(v) - kMargin - kSmall / 2 : NSMinX(v) + kMargin + kSmall / 2; }

// Fanned out, the front card stays put and the others line up towards the open side of the screen.
- (NSRect)cell:(Space *)s {
    NSRect v = [self area]; CGFloat w = kSmall, h = kSmall * H / W, bar = self.asking ? kBar : 0, x = _preview == Tucked ? [self besideEdge] : _spot.x, y = _spot.y;
    int n = (int)_cards.count, i = (int)[_cards indexOfObject:s], cols = MAX(1, MIN(n, (int)((v.size.width + kGap) / (w + kGap)))), rows = (n + cols - 1) / cols;
    CGFloat dx = (w + kGap) * (x > NSMidX(v) ? -1 : 1), dy = (h + bar + kGap) * (y < NSMidY(v) ? 1 : -1), fx = x + dx * (cols - 1), fy = y + dy * (rows - 1);
    x += MAX(NSMinX(v) - (MIN(x, fx) - w / 2), 0) + MIN(NSMaxX(v) - (MAX(x, fx) + w / 2), 0);
    y += MAX(NSMinY(v) - (MIN(y, fy) - h / 2 - bar), 0) + MIN(NSMaxY(v) - (MAX(y, fy) + h / 2), 0);
    CGFloat b = s.ask ? kBar : 0; return NSMakeRect(round(x + dx * (i % cols) - w / 2), round(y + dy * (i / cols) - h / 2 - b), w, h + b);
}

- (NSRect)frameFor:(Space *)s {
    if (_fan) return [self cell:s];
    NSRect v = [self area]; BOOL edge = [self atEdge]; int d = [self depth:s];
    if (d) { // behind: a little narrower and higher than the one in front
        NSRect f = [self frameFor:self.front]; CGFloat w = kSmall - 2 * kInset * d, h = round(w * H / W), wide = edge && !_peek ? kSliver : w;
        return NSMakeRect(!edge ? NSMidX(f) - w / 2 : _right ? NSMaxX(v) - wide : NSMinX(v), NSMaxY(f) + kRise * d - h, wide, h);
    }
    CGFloat bar = s.ask ? kBar : 0, w = kSmall, x = _preview == Tucked ? [self besideEdge] : _spot.x, rise = kRise * [self behind];
    if (s.grown) w = MIN(W, MIN(v.size.width * .7, (v.size.height * .85 - bar) * W / H));
    CGFloat h = round(w * H / W);
    if (edge) {
        if (!_peek) w = kSliver;
        return NSMakeRect(_right ? NSMaxX(v) - w : NSMinX(v), round(MIN(MAX(_spot.y - h / 2, NSMinY(v)), NSMaxY(v) - h - rise)), w, h);
    }
    // Around the same centre, pushed back on screen where it would stick out.
    CGFloat gap = s.grown ? kMargin : 0;
    return NSMakeRect(round(MIN(MAX(x - w / 2, NSMinX(v) + gap), NSMaxX(v) - w - gap)), round(MIN(MAX(_spot.y - h / 2 - bar, NSMinY(v) + gap), NSMaxY(v) - h - bar - gap - rise)), w, h + bar);
}

- (void)layout:(BOOL)animate {
    Space *above = nil;
    for (Space *s in _cards) {
        [s style]; BOOL on = [self shows:s];
        if (on && !s.panel.visible) { [s.panel setFrame:[self frameFor:s] display:YES]; s.panel.alphaValue = 0; [s.panel orderFrontRegardless]; }
        if (above.panel.visible && s.panel.visible) [s.panel orderWindow:NSWindowBelow relativeTo:above.panel.windowNumber];
        if (s.panel.visible) above = s;
    }
    BOOL still = !animate || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = still ? 0 : .24; c.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :.9 :.25 :1];
        for (Space *s in self->_cards) { [s.panel.animator setFrame:[self frameFor:s] display:YES]; s.panel.animator.alphaValue = [self shows:s] ? 1 : 0; }
    } completionHandler:^{
        for (Space *s in self->_cards) { if (![self shows:s]) [s.panel orderOut:nil]; [s.panel invalidateShadow]; }
        [self hover];
    }];
}

#pragma mark The stack

- (void)add:(NSArray<Space *> *)cards inFront:(BOOL)front {
    for (Space *s in cards) s.deck = self;
    [_cards insertObjects:cards atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(front ? 0 : _cards.count, cards.count)]]; [self askFirst];
}
- (void)bring:(Space *)s { if (s == self.front || ![_cards containsObject:s]) return; [_cards removeObject:s]; [_cards insertObject:s atIndex:0]; [s.panel orderFrontRegardless]; }
// Whoever waits for the user comes first, unless the user is busy with the one in front.
- (void)askFirst {
    if (self.front.ask || self.front.grown) return;
    for (Space *s in _cards.copy) if (s.ask) { _peek = NO; [self bring:s]; return; }
}
- (void)flip:(int)by {
    if (_cards.count < 2 || _fan || self.front.grown || ([self atEdge] && !_peek)) return;
    Space *s = by > 0 ? _cards.firstObject : _cards.lastObject; [_cards removeObject:s]; [_cards insertObject:s atIndex:by > 0 ? _cards.count : 0];
    [s controls:NO]; [self.front.panel orderFrontRegardless]; [self layout:YES];
}
- (void)fanOut { if (_cards.count < 2) return; [gHub stepOut:NULL restore:YES]; self.front.grown = NO; _fan = YES; _visited = NO; _away = 0; [self.front.panel orderFrontRegardless]; [self layout:YES]; }
- (void)fold { if (!_fan) return; _fan = _peek = NO; [self askFirst]; [self layout:YES]; }
// Take one out, to a deck of its own, where it is now.
- (Deck *)pull:(Space *)s {
    if (_cards.count < 2) return self;
    NSRect f = s.panel.frame; CGFloat bar = s.ask ? kBar : 0; [_cards removeObject:s]; s.grown = NO;
    Deck *d = [gHub newDeck:s at:NSMakePoint(NSMidX(f), NSMinY(f) + bar + (f.size.height - bar) / 2)]; [s.panel orderFrontRegardless];
    _fan = NO; [self layout:YES]; [d layout:NO]; return d;
}
// Fold up again once the pointer has been over the fan and left.
- (void)tick {
    if (!_fan) return; NSRect u = NSZeroRect; for (Space *s in _cards) u = NSUnionRect(u, s.panel.frame);
    if (NSPointInRect(NSEvent.mouseLocation, NSInsetRect(u, -24, -24))) { _visited = YES; _away = 0; } else if (_visited && ++_away >= 3) [self fold];
}

#pragma mark Hovering and moving

- (BOOL)dragging { for (Space *s in _cards) if (s.root.dragging) return YES; return NO; }
- (Space *)pointed {
    if (gHub.inside) return nil; if ([self dragging]) return self.front;
    for (Space *s in _cards) if (s.panel.visible && [self shows:s] && NSPointInRect(NSEvent.mouseLocation, NSInsetRect(s.panel.frame, -1, -1))) return s; return nil;
}

// Icons while the pointer is here. When tucked, slide out for as long as it stays.
- (void)hover {
    Space *at = [self pointed]; BOOL on = at != nil;
    for (Space *s in _cards) [s controls:on && (_fan ? s == at : s == self.front) && (![self atEdge] || _peek)];
    if (on == _hover) return; _hover = on;
    if ([self atEdge] && on != _peek) after(on ? .1 : .3, ^{
        if (self->_hover != on || ([self pointed] != nil) != on || ![self atEdge] || self->_peek == on) return;
        self->_peek = on; [self layout:YES];
    });
    if (self.front.grown && !gHub.inside && !on) after(.15, ^{ if (!gHub.inside && ![self pointed]) { self.front.grown = NO; [self askFirst]; [self layout:YES]; } });
}

- (void)moveTo:(NSPoint)o {
    NSPoint was = self.front.panel.frame.origin;
    for (Space *s in _cards) { NSPoint p = s.panel.frame.origin; [s.panel setFrameOrigin:NSMakePoint(p.x + o.x - was.x, p.y + o.y - was.y)]; }
}
- (void)grabbed:(NSPoint)p {
    if ([self atEdge] && !_peek) { _peek = YES; [self layout:NO]; }
    [self.front.panel orderFrontRegardless]; for (NSUInteger i = 1; i < _cards.count; i++) if (_cards[i].panel.visible) [_cards[i].panel orderWindow:NSWindowBelow relativeTo:_cards[i - 1].panel.windowNumber];
    [self hover]; NSRect f = self.front.panel.frame; _grab = NSMakePoint(p.x - f.origin.x, p.y - f.origin.y); _lag = 0;
}
// A tucked preview slides along its edge. Pull it well away and it lets go.
- (void)dragged:(NSPoint)p {
    NSPoint o = NSMakePoint(p.x - _grab.x, p.y - _grab.y); NSRect f = self.front.panel.frame;
    if ([self atEdge]) {
        NSRect v = [self area]; CGFloat pull = _right ? NSMaxX(v) - f.size.width - o.x : o.x - NSMinX(v);
        _spot.y = o.y + f.size.height / 2;
        if (pull < kPull) { [self moveTo:[self frameFor:self.front].origin]; return; }
        _preview = Shown; _peek = NO; _lag = o.x - f.origin.x; _loose = CACurrentMediaTime(); for (Space *s in _cards) [s style];
    }
    // Catch up with the pointer instead of jumping to it.
    if (_lag) { double t = (CACurrentMediaTime() - _loose) / .16; if (t >= 1) _lag = 0; else o.x -= _lag * pow(1 - t, 3); }
    [self moveTo:o]; [self aim:[self under]];
}
// The deck this one is held over, close enough to mean it.
- (Deck *)under {
    NSRect f = self.front.panel.frame; Deck *best = nil; CGFloat most = .45 * kSmall * kSmall * H / W;
    if (!self.front.grown) for (Deck *d in gHub.decks) if (d != self && d.front.panel.visible && ![d atEdge] && !d.front.grown) {
        NSRect i = NSIntersectionRect(f, d.front.panel.frame); if (i.size.width * i.size.height > most) { most = i.size.width * i.size.height; best = d; }
    }
    return best;
}
- (void)aim:(Deck *)d { if (d == _onto) return; for (Deck *x in @[_onto ?: NSNull.null, d ?: NSNull.null]) if ([x isKindOfClass:Deck.class]) { x.front.target = x == d; [x.front style]; } _onto = d; }
- (void)dropped {
    Deck *onto = _onto; _lag = 0; [self aim:nil];
    if (onto) { NSArray *mine = _cards.copy; [_cards removeAllObjects]; [gHub.decks removeObject:self]; [onto add:mine inFront:YES]; [onto layout:YES]; return; }
    if (![self atEdge]) {
        NSRect f = self.front.panel.frame; CGFloat bar = self.front.ask ? kBar : 0;
        _spot = NSMakePoint(NSMidX(f), NSMinY(f) + bar + (f.size.height - bar) / 2);
        NSRect v = [self area]; _right = _spot.x > NSMidX(v); _peek = self.front.grown = NO;
        _preview = MAX(NSMaxX(f) - NSMaxX(v), NSMinX(v) - NSMinX(f)) > f.size.width / 4 ? Tucked : Shown; // left hanging over the side
    }
    [self layout:YES];
}

- (void)settle:(Preview)p { [gHub stepOut:NULL restore:YES]; _preview = p; _wasHidden = NO; _fan = _peek = self.front.grown = NO; [self layout:YES]; }
- (void)show { if (_preview == Tucked) _spot.x = [self besideEdge]; [self settle:Shown]; }
- (void)hide { [self settle:Hidden]; }
// Something turned up in this one that may be the user's. Bring it out for a moment, even if it was tucked away or hidden.
- (void)look:(Space *)s say:(NSString *)text {
    if (_preview == Hidden) { [self settle:Shown]; _wasHidden = YES; } if ([self atEdge]) _peek = YES;
    if (!_fan && !self.front.ask) [self bring:s]; [s say:text for:5]; [self layout:YES]; int me = ++_looks;
    after(5.4, ^{
        if (me != self->_looks) return; if (gHub.inside || [self pointed]) { self->_wasHidden = NO; return; }
        if (self->_wasHidden) [self hide]; else if (self->_peek) { self->_peek = NO; [self layout:YES]; }
    });
}
- (void)tuck { _right = _spot.x > NSMidX([self area]); [self settle:Tucked]; }
@end

#pragma mark - Hub

@implementation Hub {
    NSStatusItem *_status; NSUserDefaults *_saved; int _opening, _hints, _bounces; NSDate *_bounceStart;
    NSMutableArray<Space *> *_chain;                      // who has each display, or had it last, in the order they hang together
    double _restingSince; NSString *_parkedBy; NSMutableArray<dispatch_block_t> *_parked; BOOL _parking, _held; CGPoint _origin, _within;
    id _moves; CGFloat _push; NSDate *_entered; dispatch_source_t _guard; Space *_last;
    NSRunningApplication *_userApp;                      // whatever the user was last in, outside the spaces
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    _spaces = [NSMutableArray new]; _decks = [NSMutableArray new]; _parked = [NSMutableArray new]; _chain = [NSMutableArray new]; _saved = [[NSUserDefaults alloc] initWithSuiteName:@"mecua.space"];
    _userApp = NSWorkspace.sharedWorkspace.frontmostApplication;
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(activated:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(quit:) name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *x) { [self displaysChanged]; }];
    EventTypeSpec t = {kEventClassKeyboard, kEventHotKeyPressed}; EventHotKeyRef k;
    InstallApplicationEventHandler(onHotKey, 1, &t, NULL, NULL);
    if (RegisterEventHotKey(kVK_Space, controlKey | optionKey, (EventHotKeyID){'mspc', 1}, GetApplicationEventTarget(), 0, &k)) fprintf(stderr, "another app uses control-option-space\n");
    if (RegisterEventHotKey(kVK_Escape, controlKey | optionKey, (EventHotKeyID){'mspc', 2}, GetApplicationEventTarget(), 0, &k)) fprintf(stderr, "another app uses control-option-escape\n");
    AXUIElementRef all = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(all, 1); CFRelease(all); // a frozen app must not freeze this one
    [self startGuard]; serve();
    after(10, ^{ [self leaveIfEmpty]; });
}
- (void)leaveIfEmpty { if (_spaces.count || _opening || _chain.count) return; stopServing(); after(.1, ^{ [NSApp terminate:nil]; }); }

- (Space *)named:(NSString *)name { for (Space *s in _spaces) if ([s.name caseInsensitiveCompare:name] == NSOrderedSame) return s; return nil; }
- (Space *)home:(pid_t)pid { for (Space *s in _spaces) if (s.apps[@(pid)]) return s; return nil; }

#pragma mark Opening and closing

- (void)start:(NSString *)name by:(NSString *)by reply:(Reply)reply {
    if ([self named:name]) { reply(@"already open", 0); return; }
    if (_opening) { after(.1, ^{ [self start:name by:by reply:reply]; }); return; } // one at a time
    if (_spaces.count >= kMost) { reply([NSString stringWithFormat:@"%d spaces are open, which is the most. Close one first.", kMost], 1); return; }
    Space *s = [[Space alloc] initWithName:name by:by]; void (^ready)(void) = ^{
        if (![self->_spaces containsObject:s]) { reply(@"It was closed again before it was ready", 1); [self leaveIfEmpty]; return; }
        if (![self->_saved boolForKey:@"apart"] && self->_decks.count) { [self->_decks[0] add:@[s] inFront:NO]; [self->_decks[0] layout:YES]; } else [[self newDeck:s at:[self freeSlot]] layout:YES];
        [s startCapture:8]; [self styleStatus]; reply(CGPreflightScreenCaptureAccess() ? @"open" : @"open, but its preview stays empty until the user turns on Screen Recording for the app that started this", 0);
    };
    for (Space *old in _chain) if (![_spaces containsObject:old]) { [s takeOver:old]; _chain[[_chain indexOfObject:old]] = s; [_spaces addObject:s]; ready(); return; }
    _opening++; [self hold]; [self open:s tries:8 then:^(BOOL ok) {
        if (!ok) { self->_opening--; reply(@"macOS refused the display", 1); [self park:^{}]; [self leaveIfEmpty]; return; }
        [self->_chain addObject:s]; [self->_spaces addObject:s]; [self park:^{ self->_opening--; ready(); }];
    }];
}

// macOS takes a while to clear away the displays of a program that just quit, and refuses new ones meanwhile.
- (void)open:(Space *)s tries:(int)tries then:(void (^)(BOOL ok))then {
    CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n); int spaces = 0; for (int i = 0; i < (int)n; i++) spaces += isSpace(ids[i]);
    void (^again)(void) = ^{ after(.7, ^{ [self open:s tries:tries - 1 then:then]; }); };
    if (spaces > (int)_chain.count && tries) { again(); return; }
    [s openDisplay:(int)_chain.count + 1 then:^(BOOL ok) { if (ok || !tries) then(ok); else again(); }];
}

// The display itself stays until the last space closes, and the next space to open takes it over. Without it macOS
// would push the others together, and an agent about to click in one would miss.
- (void)close:(Space *)s then:(dispatch_block_t)then {
    if (![_spaces containsObject:s]) { then(); return; }
    if (_inside == s) [self stepOut:NULL restore:YES]; [s cancelAsk];
    Deck *d = s.deck; [_spaces removeObject:s]; [d.cards removeObject:s]; if (_last == s) _last = nil;
    if (!d.cards.count) [_decks removeObject:d]; else { if (d.cards.count == 1) [d fold]; [d askFirst]; [d layout:YES]; }
    NSArray *pids = s.apps.allKeys; [s shut]; [self styleStatus];
    _restingSince = CACurrentMediaTime(); [self clear:pids]; then();
}
// Every display that comes, goes or moves keeps all of the Mac's cores busy for a second or more: macOS works out its
// colours. So after the last space closes the displays stay for the next one, and go once the user is away.
- (void)rest {
    if (_spaces.count || _opening || !_chain.count) return;
    struct stat now; BOOL replaced = stat(NSBundle.mainBundle.executablePath.fileSystemRepresentation, &now) || now.st_ino != gSelf.st_ino || now.st_mtime != gSelf.st_mtime;
    BOOL away = CACurrentMediaTime() - _restingSince > kRest && CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, kCGAnyInputEventType) > 30;
    if (replaced || away) [self stopAll];
}
// Nothing stays, or opens later, on a display that nobody can see. It goes to the user's screen.
- (void)clear:(NSArray<NSNumber *> *)also {
    NSMutableArray<Space *> *empty = [_chain mutableCopy]; [empty removeObjectsInArray:_spaces]; if (!empty.count) return;
    NSMutableSet *pids = [NSMutableSet setWithArray:also]; static int n;
    for (NSDictionary *w in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID))) {
        CGRect f; if ([w[(id)kCGWindowLayer] intValue] || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)w[(id)kCGWindowBounds], &f)) continue;
        for (Space *s in empty) if (CGRectContainsPoint(s.rect, middle(f))) [pids addObject:w[(id)kCGWindowOwnerPID]];
    }
    for (NSNumber *p in pids) for (id w in windowsOf(p.intValue)) {
        CGRect f; if (!windowFrame((__bridge AXUIElementRef)w, &f)) continue;
        for (Space *s in empty) if (CGRectContainsPoint(s.rect, middle(f))) { AXUIElementSetAttributeValue((__bridge AXUIElementRef)w, CFSTR("AXFullScreen"), kCFBooleanFalse); putWindow((__bridge AXUIElementRef)w, f, CGDisplayBounds(CGMainDisplayID()), n++); break; }
    }
}
- (void)stopAll { [self stepOut:NULL restore:YES]; for (Space *s in _spaces) { [s cancelAsk]; [s.panel orderOut:nil]; } stopServing(); after(.1, ^{ [NSApp terminate:nil]; }); }

#pragma mark Where the displays go

// The real displays, to tell when one came, went or moved.
- (NSArray<NSValue *> *)real {
    CGDirectDisplayID ids[16]; uint32_t n = 0; CGGetActiveDisplayList(16, ids, &n); NSMutableArray *a = [NSMutableArray new]; // the main one comes first
    for (int i = 0; i < (int)n; i++) if (!isSpace(ids[i])) [a addObject:[NSValue valueWithRect:NSRectFromCGRect(CGDisplayBounds(ids[i]))]]; return a;
}
- (void)displaysChanged {
    if (![_parkedBy isEqual:[self real].description]) [self hold];
    for (Space *s in _chain) s.rect = CGDisplayBounds(s.display);
    if (!_parking && ![_parkedBy isEqual:[self real].description]) [self park:^{}];
    for (Deck *d in _decks) [d layout:NO];
}

// Each space meets the other displays at a corner and never along an edge, so the pointer can't slide in. The first
// hangs off a real display and the rest off each other, which leaves the user's own corners alone.
- (NSArray<NSValue *> *)spots {
    NSMutableArray<NSValue *> *real = [[self real] mutableCopy], *mine = [NSMutableArray new];
    for (NSUInteger k = 0; k < _chain.count; k++) {
        NSArray *all = [mine.reverseObjectEnumerator.allObjects arrayByAddingObjectsFromArray:real]; NSRect spot = NSZeroRect; BOOL found = NO;
        for (NSValue *near in all) { NSRect d = near.rectValue;
            NSPoint corners[] = {{NSMaxX(d), NSMaxY(d)}, {NSMinX(d) - W, NSMaxY(d)}, {NSMaxX(d), NSMinY(d) - H}, {NSMinX(d) - W, NSMinY(d) - H}};
            for (int c = 0; c < 4 && !found; c++) {
                NSRect me = {corners[c], {W, H}}; BOOL clear = YES;
                for (NSValue *v in all) { NSRect o = v.rectValue; // how far they overlap on each axis; 0 is touching
                    CGFloat ox = MIN(NSMaxX(me), NSMaxX(o)) - MAX(NSMinX(me), NSMinX(o)), oy = MIN(NSMaxY(me), NSMaxY(o)) - MAX(NSMinY(me), NSMinY(o));
                    if ((ox > 0 && oy >= 0) || (oy > 0 && ox >= 0)) clear = NO;
                }
                if (clear) { spot = me; found = YES; }
            }
            if (found) break;
        }
        if (!found) { NSRect m = real.firstObject.rectValue; spot = NSMakeRect(NSMaxX(m), NSMaxY(m), W, H); }
        [mine addObject:[NSValue valueWithRect:spot]];
    }
    return mine;
}
- (void)park:(dispatch_block_t)then {
    [_parked addObject:then]; if (_parking) return; _parking = YES;
    [self hold]; [self parkAgain:20];
}
// Displays are about to move. Remember where in its space the pointer is, to put it back there.
- (void)hold {
    if (!_inside || _held) return; CGPoint p = cursor(); _origin = _inside.rect.origin;
    _held = YES; _within = CGPointMake(p.x - _origin.x, p.y - _origin.y);
}
// macOS ignores the place given to a display that is still new, so place all of them together until it holds.
- (void)parkAgain:(int)tries {
    NSArray<NSValue *> *want = [self spots]; BOOL held = YES; CGDisplayConfigRef c;
    for (NSUInteger i = 0; i < want.count; i++) if (!CGPointEqualToPoint(CGDisplayBounds(_chain[i].display).origin, NSPointToCGPoint(want[i].rectValue.origin))) held = NO;
    if (!held && tries && CGBeginDisplayConfiguration(&c) == 0) {
        for (NSUInteger i = 0; i < want.count; i++) CGConfigureDisplayOrigin(c, _chain[i].display, want[i].rectValue.origin.x, want[i].rectValue.origin.y);
        CGCompleteDisplayConfiguration(c, kCGConfigureForSession); // remembered until logout, so next time it comes up in place
    }
    if (!held && tries) { after(.1, ^{ [self parkAgain:tries - 1]; }); return; }
    if (!held) fprintf(stderr, "macOS put a space somewhere else\n");
    for (Space *s in _chain) s.rect = CGDisplayBounds(s.display);
    if (_held && (!CGPointEqualToPoint(_origin, _inside.rect.origin) || !CGRectContainsPoint(_inside.rect, cursor()))) { _entered = [NSDate date]; warp(CGPointMake(_inside.rect.origin.x + _within.x, _inside.rect.origin.y + _within.y)); }
    _parkedBy = [self real].description; _parking = _held = NO;
    NSArray *then = _parked.copy; [_parked removeAllObjects]; for (dispatch_block_t b in then) b();
}

#pragma mark Where the previews go

- (Deck *)newDeck:(Space *)s at:(NSPoint)spot { Deck *d = [Deck new]; d.spot = spot; [d add:@[s] inFront:YES]; [_decks addObject:d]; return d; }
// A tidy column up the side of the screen, then the next one over.
- (NSPoint)slot:(int)i on:(NSRect)v right:(BOOL)right {
    CGFloat w = kSmall + kGap, h = kSmall * H / W + kGap; int rows = MAX(1, (int)((v.size.height - 2 * kMargin + kGap) / h));
    CGFloat x = kMargin + kSmall / 2 + w * (i / rows); return NSMakePoint(right ? NSMaxX(v) - x : NSMinX(v) + x, NSMinY(v) + kMargin + (h - kGap) / 2 + h * (i % rows));
}
- (NSPoint)freeSlot {
    NSRect v = _decks.count ? [_decks[0] area] : NSScreen.screens.firstObject.visibleFrame; BOOL right = _decks.count ? _decks[0].right : YES;
    for (int i = 0; i < 40; i++) {
        NSPoint p = [self slot:i on:v right:right]; NSRect r = NSMakeRect(p.x - kSmall / 2, p.y - kSmall * H / W / 2, kSmall, kSmall * H / W); BOOL clear = YES;
        for (Deck *d in _decks) if (NSIntersectsRect(r, d.front.panel.frame)) clear = NO; if (clear) return p;
    }
    return [self slot:0 on:v right:right];
}
- (void)stack {
    [self stepOut:NULL restore:YES]; [_saved setBool:NO forKey:@"apart"]; Deck *to = _decks.firstObject; for (Deck *d in _decks) if (d.preview == Shown) { to = d; break; }
    for (Deck *d in _decks.copy) if (d != to) { NSArray *c = d.cards.copy; [d.cards removeAllObjects]; [_decks removeObject:d]; [to add:c inFront:NO]; }
    if (to.preview == Hidden) [to show]; else { [to fold]; [to layout:YES]; }
}
- (void)lineUp {
    [self stepOut:NULL restore:YES]; [_saved setBool:YES forKey:@"apart"]; NSRect v = [_decks.firstObject area]; BOOL right = _decks.firstObject.right; [_decks removeAllObjects]; int i = 0;
    for (Space *s in _spaces) { [s.deck.cards removeObject:s]; s.grown = NO; [[self newDeck:s at:[self slot:i++ on:v right:right]] layout:YES]; }
}
- (void)showAll { for (Deck *d in _decks) [d show]; }
- (void)hideAll { for (Deck *d in _decks) [d hide]; }

#pragma mark Menu bar

- (void)styleStatus {
    if (!_status && _spaces.count) { _status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength]; _status.button.toolTip = @"Mecua space"; _status.menu = [NSMenu new]; _status.menu.delegate = self; }
    BOOL asking = NO; for (Space *s in _spaces) if (s.ask) asking = YES;
    _status.button.image = [NSImage imageWithSystemSymbolName:asking ? @"exclamationmark.bubble.fill" : @"pip" accessibilityDescription:asking ? @"Mecua space needs you" : @"Mecua space"];
    _status.button.contentTintColor = asking ? NSColor.systemOrangeColor : nil;
}
- (void)run:(NSMenuItem *)i { ((dispatch_block_t)i.representedObject)(); }
- (NSMenuItem *)item:(NSString *)title icon:(NSString *)icon to:(NSMenu *)m key:(NSString *)key do:(dispatch_block_t)b {
    NSMenuItem *i = [m addItemWithTitle:title action:@selector(run:) keyEquivalent:key ?: @""]; i.target = self; i.representedObject = b; i.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagOption;
    i.image = [NSImage imageWithSystemSymbolName:icon accessibilityDescription:nil]; return i;
}
- (void)menuNeedsUpdate:(NSMenu *)m {
    if (_spaces.count == 1) { [self fill:m for:_spaces[0]]; return; }
    [m removeAllItems]; if (!_spaces.count) { [m addItemWithTitle:@"No space is open" action:nil keyEquivalent:@""]; [self item:@"Quit" icon:@"xmark" to:m key:nil do:^{ [self stopAll]; }]; return; }
    BOOL hidden = NO, shown = NO; for (Deck *d in _decks) if (d.preview == Hidden) hidden = YES; else shown = YES;
    for (Space *s in _spaces) {
        NSMenuItem *i = [m addItemWithTitle:s.label ?: s.name action:nil keyEquivalent:@""]; i.submenu = [NSMenu new]; [self fill:i.submenu for:s];
        i.image = [NSImage imageWithSystemSymbolName:s.ask ? @"exclamationmark.bubble.fill" : @"pip" accessibilityDescription:s.ask ? @"Needs you" : nil];
    }
    [m addItem:NSMenuItem.separatorItem]; [self arrange:m];
    if (hidden) [self item:@"Show Previews" icon:@"pip" to:m key:nil do:^{ [self showAll]; }];
    if (shown) [self item:@"Hide Previews" icon:@"eye.slash" to:m key:nil do:^{ [self hideAll]; }];
    [self item:@"Bring Pointer Back" icon:@"cursorarrow" to:m key:@"\e" do:^{ [self letGo]; }];
    [m addItem:NSMenuItem.separatorItem]; [self item:@"Close All" icon:@"xmark" to:m key:nil do:^{ [self stopAll]; }];
}
- (void)arrange:(NSMenu *)m {
    if (_decks.count > 1) [self item:@"Stack Previews" icon:@"square.stack" to:m key:nil do:^{ [self stack]; }];
    [self item:@"Line Up Previews" icon:@"rectangle.grid.1x2" to:m key:nil do:^{ [self lineUp]; }];
}
- (void)fill:(NSMenu *)m for:(Space *)s {
    [m removeAllItems]; Deck *d = s.deck; BOOL alone = _spaces.count == 1, card = m == s.root.menu;
    dispatch_block_t (^open)(dispatch_block_t) = ^(dispatch_block_t b) { return ^{ if ([self->_spaces containsObject:s]) b(); }; }; // it may close while the menu is up
    if (s.askText) { [m addItemWithTitle:s.askText action:nil keyEquivalent:@""]; [m addItem:NSMenuItem.separatorItem]; }
    [self item:@"Step In" icon:@"cursorarrow.rays" to:m key:alone ? @" " : nil do:open(^{ [self stepInto:s]; })];
    if (alone || card) [self item:@"Bring Pointer Back" icon:@"cursorarrow" to:m key:@"\e" do:^{ [self letGo]; }];
    if (d.preview != Shown) [self item:@"Show Preview" icon:@"pip" to:m key:nil do:open(^{ [d bring:s]; [d show]; })];
    if (d.preview != Tucked) [self item:@"Tuck into Edge" icon:@"arrow.right.to.line" to:m key:nil do:open(^{ [d tuck]; })];
    if (d.preview != Hidden) [self item:@"Hide Preview" icon:@"eye.slash" to:m key:nil do:open(^{ [d hide]; })];
    if (d.cards.count > 1) {
        [m addItem:NSMenuItem.separatorItem];
        [self item:@"Fan Out" icon:@"rectangle.split.3x1" to:m key:nil do:open(^{ [d fanOut]; })];
        [self item:@"Take Out of Stack" icon:@"square.on.square.dashed" to:m key:nil do:open(^{ [s.panel setFrameOrigin:d.front.panel.frame.origin]; Deck *own = [d pull:s]; own.spot = [self freeSlot]; [own layout:YES]; })];
    }
    if (card && !alone) { [m addItem:NSMenuItem.separatorItem]; [self arrange:m]; }
    [m addItem:NSMenuItem.separatorItem]; [self item:@"Close Space" icon:@"xmark" to:m key:nil do:^{ [self close:s then:^{}]; }];
}

#pragma mark Stepping in and out

// The rule: the pointer may be in a space only while the user is inside it and its preview is large. Whatever breaks
// it (another app coming forward, a small or hidden preview, the pointer slipping in) ends here.
- (void)startGuard {
    gBeat = CACurrentMediaTime();
    _guard = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_guard, DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC, 30 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(_guard, ^{ gBeat = CACurrentMediaTime(); [self check]; for (Deck *d in self->_decks) [d tick]; static int n; if (++n % 3 == 0) { [self clear:@[]]; [self rest]; } });
    dispatch_resume(_guard);
    // If this app itself freezes, a second thread still brings the pointer back.
    [NSThread detachNewThreadWithBlock:^{ for (;;) { usleep(300000); if (CACurrentMediaTime() - gBeat > 1.5 && pointerInSpace()) bringBack(); } }];
}
- (void)check {
    if (_inside && (_held || -_entered.timeIntervalSinceNow < .2)) return;
    if (_inside && (!CGRectContainsPoint(_inside.rect, cursor()) || !_inside.grown || !_inside.panel.visible)) [self stepOut:NULL restore:YES];
    else if (!_inside && pointerInSpace()) bringBack();
}
- (void)letGo { if (_inside) [self stepOut:NULL restore:YES]; bringBack(); }
// Into the one that asks, else the last one used, else the one in front.
- (void)toggle { if (_inside) { [self letGo]; return; } Space *s = _last ?: _decks.firstObject.front; for (Space *x in _spaces) if (x.ask) { s = x; break; } [self stepInto:s]; }

- (void)stepInto:(Space *)s {
    if (_inside || ![_spaces containsObject:s]) return; if (_parking) { [self park:^{ [self stepInto:s]; }]; return; }
    if (!s.live) { [s startCapture:8]; [s say:@"No picture yet. Try again in a moment" for:4]; return; } // never into a screen nobody can see
    Deck *d = s.deck; [d fold]; [d bring:s]; _inside = _last = s; s.grown = YES; _push = 0; _entered = [NSDate date];
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (front && ![self home:front.processIdentifier]) _userApp = front;
    [s.panel orderFrontRegardless]; [d hover]; [d layout:YES]; if (_hints++ < 3) [s say:@"Push past an edge to leave, or press ⌃⌥Esc" for:2.5];
    warp(CGPointMake(s.rect.origin.x + W / 2, s.rect.origin.y + H / 2));
    _moves = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskMouseMoved handler:^(NSEvent *e) { [self moved:e]; }];
}

- (void)moved:(NSEvent *)e {
    if (!_inside || _held) return;
    CGPoint p = cursor(); CGRect r = _inside.rect;
    if (!CGRectContainsPoint(CGRectInset(r, -1, -1), p)) { [self check]; return; }
    CGFloat x = p.x - r.origin.x, y = p.y - r.origin.y, out = 0, need = kPush;
    if (x <= 1 && e.deltaX < 0) out = -e.deltaX; else if (x >= W - 2 && e.deltaX > 0) out = e.deltaX;
    else if (y >= H - 2 && e.deltaY > 0) out = e.deltaY; else if (y <= 1 && e.deltaY < 0) { out = -e.deltaY; need = kPushTop; }
    if (out == 0) { if (x > 2 && x < W - 3 && y > 2 && y < H - 3) _push = 0; return; }
    if ((_push += out) < need) return;
    // Come out on the same side of the preview.
    NSRect f = _inside.panel.frame; CGFloat bar = _inside.ask ? kBar : 0, ih = f.size.height - bar, top = NSScreen.screens.firstObject.frame.size.height - NSMaxY(f);
    CGPoint to = CGPointMake(f.origin.x + x / W * f.size.width, top + y / H * ih);
    if (x <= 1) to.x = f.origin.x - 8; else if (x >= W - 2) to.x = NSMaxX(f) + 8; else if (y <= 1) to.y = top - 8; else to.y = top + ih + (bar ? bar / 2 : 8);
    [self stepOut:&to restore:YES];
}

- (void)stepOut:(CGPoint *)to restore:(BOOL)restore {
    Space *s = _inside; if (!s) return;
    _inside = nil; _held = NO; [s say:nil for:0]; if (_moves) { [NSEvent removeMonitor:_moves]; _moves = nil; }
    if (to) warp(*to); else if (pointerInSpace()) bringBack();
    if (restore) [self giveBack];
    // Stay large while the pointer is on the preview, so Done is where it was.
    s.grown = NSPointInRect(NSEvent.mouseLocation, s.panel.frame) && to; [s.deck askFirst]; [s.deck layout:YES];
}

// Hand the keyboard back to the user's app. macOS may accept a request and ignore it, so check, and ask again.
- (void)giveBack { [self giveBack:4]; }
- (void)giveBack:(int)tries {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication, *u = _userApp;
    if (u && [self home:u.processIdentifier]) u = _userApp = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"].firstObject; // theirs has moved to a space
    if (_inside || !u || u.terminated || [front isEqual:u]) return;
    [u activateWithOptions:0];
    AXUIElementRef a = AXUIElementCreateApplication(u.processIdentifier); AXUIElementSetAttributeValue(a, kAXFrontmostAttribute, kCFBooleanTrue); CFRelease(a);
    if (tries > 1) after(.1, ^{ if ([self->_userApp isEqual:u]) [self giveBack:tries - 1]; });
}

// An app in a space that pushes itself to the front gets sent back, unless the user did it.
- (void)activated:(NSNotification *)n {
    NSRunningApplication *a = n.userInfo[NSWorkspaceApplicationKey]; BOOL ours = [self home:a.processIdentifier] != nil;
    BOOL clicked = since(kCGEventLeftMouseDown) < .5, switched = (CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState) & kCGEventFlagMaskCommand) || since(kCGEventFlagsChanged) < .4;
    if (_inside) { if (!ours && !clicked) { _userApp = a; [self stepOut:NULL restore:NO]; } return; }
    if (!ours) { _userApp = a; return; }
    // It may be a link or a file the user opened, which would seem to vanish.
    Space *s = [self home:a.processIdentifier]; if (!s.settling) [s.deck look:s say:[NSString stringWithFormat:@"%@ is in here", a.localizedName]];
    if (clicked || switched) return;
    if (!_bounceStart || -_bounceStart.timeIntervalSinceNow > 3) { _bounceStart = [NSDate date]; _bounces = 0; }
    if (++_bounces <= 5) [self giveBack];
}
- (void)quit:(NSNotification *)n { NSNumber *pid = @([n.userInfo[NSWorkspaceApplicationKey] processIdentifier]); for (Space *s in _spaces) [s forget:pid]; }

#pragma mark Commands

// Returns what to do if whoever asked goes away before the answer.
- (dispatch_block_t)handle:(NSDictionary *)r reply:(Reply)reply {
    NSString *c = r[@"cmd"], *in = r[@"in"] ?: @"Space"; NSArray<NSString *> *a = r[@"args"] ?: @[];
    if (!_spaces.count && ![c isEqual:@"start"]) { reply(@"No space is open. Run: space start", 1); return nil; }
    if ([c isEqual:@"start"]) { [self start:in by:r[@"by"] reply:reply]; return nil; }
    if ([c isEqual:@"status"]) {
        NSMutableArray *all = [NSMutableArray new];
        for (Space *s in _spaces) {
            NSMutableArray *names = [NSMutableArray new]; for (NSNumber *p in s.apps) [names addObject:[NSRunningApplication runningApplicationWithProcessIdentifier:p.intValue].localizedName ?: p.stringValue];
            Deck *d = s.deck; CGRect f = s.rect; [all addObject:@{@"name": s.name, @"label": s.label ?: NSNull.null, @"display": @(s.display), @"frame": @[@(f.origin.x), @(f.origin.y), @(f.size.width), @(f.size.height)], @"apps": names, @"userInside": @((BOOL)(_inside == s)), @"asking": s.askText ?: NSNull.null,
                @"preview": @[@"shown", @"tucked", @"hidden"][d.preview], @"previewWindow": @(s.panel.windowNumber), @"stack": @([_decks indexOfObject:d]), @"front": @((BOOL)(d.front == s))}];
        }
        reply([[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:@{@"spaces": all} options:NSJSONWritingSortedKeys error:nil] encoding:NSUTF8StringEncoding], 0); return nil;
    }
    Space *s = [self named:in];
    if (!s) { reply([NSString stringWithFormat:@"No space is called %@. Open now: %@", in, [[_spaces valueForKey:@"name"] componentsJoinedByString:@", "]], 1); return nil; }
    if ([c isEqual:@"open"] && a.count) [s open:a[0] items:[a subarrayWithRange:NSMakeRange(1, a.count - 1)] take:[r[@"take"] boolValue] reply:reply];
    else if ([c isEqual:@"ask"] && a.count) { [s ask:a[0] reply:reply]; return ^{ [s cancelAsk]; }; }
    else if ([c isEqual:@"stop"]) [self close:s then:^{ reply(@"closed", 0); }];
    else reply(@"unknown command", 1);
    return nil;
}
@end

#pragma mark - Socket and command line

static struct sockaddr_un address(void) {
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    strlcpy(a.sun_path, [NSTemporaryDirectory() stringByAppendingPathComponent:@"mecua-space.sock"].fileSystemRepresentation, sizeof a.sun_path); return a;
}
static int dial(void) { struct sockaddr_un a = address(); int s = socket(AF_UNIX, SOCK_STREAM, 0); if (connect(s, (struct sockaddr *)&a, sizeof a) == 0) return s; close(s); return -1; }

static int gListen = -1, gLock = -1;
// From here on nobody can reach this one, and the next can start.
static void stopServing(void) { if (gListen < 0) return; unlink(address().sun_path); close(gListen); gListen = -1; close(gLock); }

static void serve(void) {
    struct sockaddr_un a = address(); unlink(a.sun_path);
    int s = gListen = socket(AF_UNIX, SOCK_STREAM, 0); umask(077);
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 8)) { perror("socket"); exit(1); }
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ for (;;) {
        int c = accept(s, NULL, NULL); if (c < 0) { if (errno == EBADF || errno == ECONNABORTED || errno == EINVAL) return; continue; } int one = 1; setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            char buf[8192]; ssize_t n; NSMutableData *in = [NSMutableData new]; // one line of JSON
            do { if ((n = read(c, buf, sizeof buf)) <= 0 || in.length > 1 << 20) { close(c); return; } [in appendBytes:buf length:n]; } while (buf[n - 1] != '\n');
            NSDictionary *request = [NSJSONSerialization JSONObjectWithData:in options:0 error:nil];
            if (![request isKindOfClass:NSDictionary.class]) { close(c); return; }
            __block BOOL answered = NO; __block dispatch_block_t dropped = nil;
            // A late answer must not reach whoever has this connection's number next.
            Reply reply = ^(NSString *t, int code) { if (answered) return; answered = YES; dprintf(c, "%d%s\n", code, t.UTF8String); shutdown(c, SHUT_RDWR); };
            dispatch_async(dispatch_get_main_queue(), ^{ @try { dropped = [gHub handle:request reply:reply]; } @catch (NSException *e) { fprintf(stderr, "%s\n", e.reason.UTF8String); reply(@"That didn't work", 1); } });
            // If the agent goes away while it waits, take its question down.
            while (read(c, buf, sizeof buf) > 0) {}
            dispatch_async(dispatch_get_main_queue(), ^{ if (!answered && dropped) dropped(); answered = YES; close(c); });
        });
    } });
}

static int run(void) {
    // One hub at a time. The lock goes when the process does, however it ends.
    gLock = open([NSTemporaryDirectory() stringByAppendingPathComponent:@"mecua-space.lock"].fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (flock(gLock, LOCK_EX | LOCK_NB)) return 0;
    stat(NSBundle.mainBundle.executablePath.fileSystemRepresentation, &gSelf); ftruncate(STDERR_FILENO, 0); // the log starts over with each hub
    [NSApplication sharedApplication]; NSApp.activationPolicy = NSApplicationActivationPolicyAccessory;
    gHub = [Hub new]; NSApp.delegate = gHub;
    signal(SIGPIPE, SIG_IGN); static dispatch_source_t t[3]; int sig[] = {SIGTERM, SIGINT, SIGHUP};
    for (int i = 0; i < 3; i++) { signal(sig[i], SIG_IGN); t[i] = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, sig[i], 0, dispatch_get_main_queue()); dispatch_source_set_event_handler(t[i], ^{ [gHub stopAll]; }); dispatch_resume(t[i]); }
    [NSApp run]; return 0;
}

// Reach the hub, starting it if there is none.
static int reach(const char *self) {
    extern char **environ; pid_t pid = 0; posix_spawnattr_t at; posix_spawnattr_init(&at); posix_spawnattr_setflags(&at, POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT);
    posix_spawn_file_actions_t fa; posix_spawn_file_actions_init(&fa); NSString *log = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mecua-space.log"];
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0); posix_spawn_file_actions_addopen(&fa, 1, log.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0600); posix_spawn_file_actions_adddup2(&fa, 1, 2);
    for (int i = 0; i < 100; i++) {
        int s = dial(); if (s >= 0) return s;
        if (pid && waitpid(pid, NULL, WNOHANG) == pid) pid = 0; // lost to another that is starting, or closing
        if (!pid && posix_spawn(&pid, self, &fa, &at, (char *[]){(char *)self, "run", NULL}, environ)) { perror("space"); return -1; }
        usleep(100000);
    }
    fprintf(stderr, "The space didn't open. See %s\n", log.UTF8String); return -1;
}

int main(int c, const char **v) { @autoreleasepool {
    NSMutableDictionary *r = [NSMutableDictionary new]; NSMutableArray *a = [NSMutableArray new]; NSString *cmd = c > 1 ? @(v[1]) : nil; r[@"cmd"] = cmd; r[@"args"] = a;
    if ([cmd isEqual:@"run"]) return run();
    BOOL start = [cmd isEqual:@"start"], stop = [cmd isEqual:@"stop"], bad = ![@[@"start", @"open", @"ask", @"status", @"stop"] containsObject:cmd ?: @""];
    for (int i = 2; i < c && !bad; i++) {
        NSString *s = @(v[i]); BOOL in = [s isEqual:@"--in"], by = [s isEqual:@"--by"];
        if ((in || by) && i + 1 < c) r[in ? @"in" : @"by"] = @(v[++i]); else if ([s isEqual:@"--take"]) r[@"take"] = @YES;
        else if ([s hasPrefix:@"--"] || ((start || stop) && r[@"in"])) bad = YES; else if (start || stop) r[@"in"] = s; else [a addObject:s];
    }
    if (bad || (([cmd isEqual:@"open"] || [cmd isEqual:@"ask"]) && !a.count)) {
        puts("space start [NAME] [--by AGENT]     open a display for the agent, with a small preview\nspace open APP [FILE] [--in NAME]   open an app there, without taking focus\nspace ask \"MESSAGE\" [--in NAME]     ask the user to step in; waits for Done\nspace status                        every open space, as JSON\nspace stop [NAME]                   close it");
        return cmd ? 1 : 0;
    }
    for (NSString *k in @[@"in", @"by"]) { NSString *s = [[r[k] componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "]; s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; r[k] = s.length ? s : nil; }
    if ([cmd isEqual:@"open"]) for (NSUInteger i = 1; i < a.count; i++) if ([a[i] length] && ![a[i] containsString:@"://"]) a[i] = [NSURL fileURLWithPath:a[i]].path;
    int s = start ? reach(NSBundle.mainBundle.executablePath.fileSystemRepresentation) : dial();
    if (s < 0) { if (!start) fprintf(stderr, "No space is open. Run: space start\n"); return 1; }
    NSMutableData *d = [[NSJSONSerialization dataWithJSONObject:r options:0 error:nil] mutableCopy]; [d appendBytes:"\n" length:1]; signal(SIGPIPE, SIG_IGN);
    for (size_t at = 0; at < d.length;) { ssize_t k = write(s, (char *)d.bytes + at, d.length - at); if (k <= 0) break; at += k; }
    NSMutableData *out = [NSMutableData new]; char buf[4096]; ssize_t n; while ((n = read(s, buf, sizeof buf)) > 0) [out appendBytes:buf length:n];
    if (out.length < 2) { fprintf(stderr, "The space program ended before it answered\n"); return 1; }
    int code = ((char *)out.bytes)[0] - '0'; fwrite((char *)out.bytes + 1, 1, out.length - 1, code ? stderr : stdout); return code;
} }
