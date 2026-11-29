#include "SBAXInternal.h"

#ifndef SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT
#define SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT 0
#endif

/* SpringBoardAccessibility: the safe category on SpringBoard (the UIApplication subclass) that
 * makes SpringBoard the system-wide AX server, installs the event tap through which VoiceOver
 * (vot) captures touches and hardware buttons, reports orientation, lock and call state, and
 * announces power-down and reboot. Plus the bundle's exported C helpers for sending synthetic GS
 * events. 3GS __text 0x15f8-0x277c; method order follows the 3GS method list. */

/* 3GS statics (names as in the 3GS symbol table). */
static int _SBAXMenuButtonClickCount = 0;        /* reset by _simulateHomeButtonPress */
static id _SBAXDoubleTapLockButtonTimer = nil;   /* never set in this bundle; released as on the 3GS */
static id _SBAXLockButtonTimer = nil;            /* likewise */
static id _SBAXInstance = nil;                   /* the SpringBoard instance (UIApp) */
static id _VOTConnection = nil;                  /* +[SBVoiceOverTouchConnection defaultConnection] */
static double _SBAXPhoneCallLastEnded = 0;
static int _SBAXCaptureMode = 0;                 /* vot's capture mode: 0 off, 1 VoiceOver, 2 inspector */
static BOOL _SBAXCaptureEventsEnabled = NO;      /* swallow captured touches (mode 1 or 2) */
static BOOL _SBAXScreenCurtainEnabled = NO;
static float _SBAXRealBacklightFactor = 1.0f;    /* the factor SpringBoard asked for */
static CGPoint _SBAXEventLocationOffset;         /* set by vot; never read on the 3GS either */

/* VOT2G: trace budget for captured events, reset when vot registers (SBVoiceOverTouchConnection). */
__attribute__((visibility("hidden"))) int gSBAXTraceEventBudget = 24;

void setCaptureEvents(BOOL enabled) {
    _SBAXCaptureEventsEnabled = enabled;
}

void setEventLocationOffset(CGPoint offset) {
    _SBAXEventLocationOffset = offset;
}

NSBundle *accessibilityBundle(void) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.SpringBoard.axbundle"];
    }
    return axBundle;
}

NSString *accessibilityLocalizedString(NSString *key) {
    NSBundle *bundle = accessibilityBundle();
    if (bundle == nil) {
        return nil;
    }
    return [bundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

void AXSpringBoardSetScreenCurtainEnabled(BOOL enabled) {
    _SBAXScreenCurtainEnabled = enabled;
    [UIApp setBacklightFactor:_SBAXRealBacklightFactor];
}

/* Darwin notification com.apple.mobile.SubstantialTransition: an app came or went. */
static void _appTransitionOccurred(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object,
                                   CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    NSAutoreleasePool *pool = [[NSAutoreleasePool allocWithZone:NULL] init];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    [pool release];
}

/* Hands a GS event to vot (UIAccessibility's GSEventReceived notification carries the raw record). */
void AXSpringBoardPostAXEvent(SBAXGSEventRecord *record, BOOL fallThrough) {
    record->timestamp = GSCurrentEventTimestamp();
    if (fallThrough) {
        record->flags |= kSBAXGSEventFlagFallThrough;
    }
    NSData *data = [[NSData allocWithZone:NULL] initWithBytes:record length:record->infoSize + 0x34];
    UIAccessibilityPostNotification(UIAccessibilityGSEventReceivedNotification, data);
    [data release];
}

/* AXRuntime relays system-wide broadcasts (posted by other processes) through here. */
static void _axBroadcastEventHandler(uint32_t notification, CFTypeRef data, void *userInfo) {
    (void)userInfo;
    UIAccessibilityPostNotificationForObservedElement(nil, nil, notification, data);
}

void AXSBPhoneCallEnded(void) {
    _SBAXPhoneCallLastEnded = CFAbsoluteTimeGetCurrent();
}

/* VOT2G: records the first events of each VoiceOver session (trace only). */
static void _SBAXTraceCapturedEvent(const SBAXGSEventRecord *record, int handType, int result) {
    if (gSBAXTraceEventBudget <= 0) {
        return;
    }
    gSBAXTraceEventBudget--;
    int fingers = (record->type == kSBAXGSEventHand && record->infoSize > 0x21) ? ((const uint8_t *)record)[0x34 + 0x21] : -1;
    SBAXTraceLog(@"VOT2G: tap event type %d hand %d fingers %d at (%.1f, %.1f) mode %d -> %s",
                 (int)record->type, handType, fingers, (double)record->windowLocation.x, (double)record->windowLocation.y,
                 _SBAXCaptureMode, result ? "SpringBoard handles it too" : "captured for vot");
}

/* SpringBoard's -_accessibilityEventTapCallback hook (stock in the 2G SpringBoard too): returns
 * 1 to let SpringBoard handle the event as usual, 0 to swallow it. Checked against the 3GS
 * disassembly 0x1ddc-0x1fd0. */
static int _accessibilityEventTapCallback(SBAXGSEventRecord *record) {
    static BOOL IsInAXWindow = NO;
    static id tripleHomeController = nil;
    static uint8_t sEventRecordBuffer[0xd0];   /* the last touch, up to 5 paths */
    static CGPoint sLocationCurrent __attribute__((unused));   /* written, never read (3GS too) */
    static BOOL sTouching __attribute__((unused)) = NO;        /* likewise */
    static BOOL sCompound = NO;                /* never set to YES in the 3GS bundle */

    if (record == NULL) {
        return 1;
    }
#if SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT
    BOOL tripleHomeOnly = NO;
#endif
    if (_SBAXCaptureMode != 1) {
        if (_SBAXCaptureMode != 2) {
#if SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT
            /* VOT2G (proposed, off unless built with -DSBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT=1): while vot
             * is not capturing (not yet connected, crashed, or failing its AX registration) the 3GS
             * passes everything through without asking TripleHomeController, so Triple-click Home,
             * the off switch, is dead until vot sends capture mode 1 again. Ask it, as M3's own tap
             * would, and leave every other event alone. */
            tripleHomeOnly = YES;
            goto capture;
#else
            return 1;
#endif
        }
        /* Mode 2: the accessibility inspector. Only touches in its window (or with it enabled) go on. */
        GSEventRef event = GSEventCreateWithEventRecord(record);
        SBAXGSHandInfo hand = GSEventGetHandInfo(event);
        int handType = hand.type;
        id window = nil;
        if (event != NULL) {
            window = (id)GSEventGetWindow(event);
            CFRelease(event);
        }
        BOOL inspectorOn = [[[SBVoiceOverTouchConnection defaultConnection] AXInspector] isInspectorEnabled];
        if (!IsInAXWindow) {
            if (!([window isKindOfClass:[SBAXInspectorWindow class]] && handType == 1)) {
                if (!inspectorOn) {
                    return 1;
                }
                goto capture;
            }
        } else if (handType != 1) {
            if (handType == 6) {
                IsInAXWindow = NO;
            }
            return 1;
        }
        if (inspectorOn || [window isPointInInspectorBar:record->windowLocation]) {
            IsInAXWindow = YES;
        }
        return 1;
    }

capture:
    if (tripleHomeController == nil) {
        tripleHomeController = [NSClassFromString(@"TripleHomeController") safeValueForKey:@"controller"];
    }
    if ([tripleHomeController isTripleHomeEnabled] && [tripleHomeController captureTripleHome:record]) {
        return 0;
    }
#if SBAX_VOT2G_TRIPLE_HOME_WITHOUT_VOT
    if (tripleHomeOnly) {
        return 1;
    }
#endif

    int type = record->type;
    BOOL result = !_SBAXCaptureEventsEnabled;
    if ((unsigned)(type - kSBAXGSEventLockButtonDown) < 2) {
        AXSpringBoardPostAXEvent(record, NO);
        if (SBAXTraceEnabled()) {
            _SBAXTraceCapturedEvent(record, 0, 1);
        }
        return 1;
    }
    int handType = 0;
    if (type == kSBAXGSEventMenuButtonDown || type == kSBAXGSEventMenuButtonUp || type != kSBAXGSEventHand) {
        result = YES;
    } else {
        handType = *(const int32_t *)((const uint8_t *)record + 0x34);
        BOOL touching = (handType == 5) || ((unsigned)(handType - 1) < 2);
        sTouching = touching;
        if (handType != 6 && !touching) {
            result = YES;
        } else if (touching) {
            size_t size = record->infoSize + 0x34;
            memset(sEventRecordBuffer, 0, sizeof(sEventRecordBuffer));
            memcpy(sEventRecordBuffer, record, size < sizeof(sEventRecordBuffer) ? size : sizeof(sEventRecordBuffer));
            sLocationCurrent = record->windowLocation;
        } else if (sCompound) {
            sCompound = touching;
            result = YES;
        }
    }
    AXSpringBoardPostAXEvent(record, result);
    if (SBAXTraceEnabled()) {
        _SBAXTraceCapturedEvent(record, handType, result);
    }
    return (signed char)result;
}

void AXSBSendEventUntapped(const void *record, mach_port_t port) {
    GSSendEvent(record, port);
}

/* Is a screen point inside the status bar, for the current interface orientation? */
BOOL accessibilityIsPositionInStatusBar(CGPoint point) {
    if ([[AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"statusBarMode"] intValue] == 104) {
        return NO;
    }
    float height = GSStatusBarHeight();
    CGSize screen;
    switch ([UIApp _accessibilityApplicationOrientation]) {
    case 1:
        return height > point.y;
    case 2:
        screen = [UIHardware mainScreenSize];
        return (screen.height - height) < point.y;
    case 3:
        screen = [UIHardware mainScreenSize];
        return (screen.width - height) < point.x;
    case 4:
        return height > point.x;
    default:
        return NO;
    }
}

/* A synthetic finger press (down = 1, up = 6), sent to the app under the point only when the
 * caller's flags ask for fall-through, and always reported to vot. */
void AXSpringBoardSendPressFingerEvent(BOOL down, CGPoint point, uint32_t flags, void *record) {
    mach_port_t port = [_SBAXInstance _machPortForPoint:point];
    SBAXGSEventRecord *event = (SBAXGSEventRecord *)accessibilityCreateRawFingerEvent(down ? 1 : 6, point, flags, record);
    flags |= event->flags;
    event->flags = flags;
    if ((flags & kSBAXGSEventFlagFallThrough) != 0) {
        GSSendEvent(event, port);
    }
    AXSpringBoardPostAXEvent(event, YES);
    free(event);
}

void AXSpringBoardSendRawFingerEvent(int handEventType, CGPoint point, uint32_t flags, void *record) {
    mach_port_t port = [_SBAXInstance _machPortForPoint:point];
    void *event = accessibilityCreateRawFingerEvent(handEventType, point, flags, record);
    GSSendEvent(event, port);
    free(event);
}

/* Tells the app at (100, 50) that the device orientation changed (GS event 50, 4 bytes of info). */
void AXSpringBoardSendDeviceChangeEvent(int orientation) {
    mach_port_t port = [_SBAXInstance _machPortForPoint:CGPointMake(100.0f, 50.0f)];
    struct {
        SBAXGSEventRecord header;
        int32_t orientation;
    } __attribute__((packed, aligned(4))) event;
    memset(&event.header, 0, sizeof(event.header));
    event.header.type = kSBAXGSEventDeviceOrientationChanged;
    event.header.infoSize = 4;
    event.orientation = orientation;
    GSSendEvent(&event, port);
}

void setCaptureMode(int mode) {
    _SBAXCaptureMode = mode;
    _SBAXCaptureEventsEnabled = (unsigned)(mode - 1) < 2;
    SBAX_TRACE(@"VOT2G: capture mode %d (events %s)", mode, _SBAXCaptureEventsEnabled ? "captured" : "passed through");
}

@implementation SpringBoardAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SpringBoard");
}

@end

@implementation SpringBoardAccessibility_super
@end

@implementation SpringBoardAccessibility (SafeCategory)

- (void)sendUserEventToSpringBoard {
    [UIApp performSelectorOnMainThread:@selector(userEventOccurred:) withObject:(id)kCFBooleanTrue waitUntilDone:NO];
}

/* The start/stop action (VoiceOver's two-finger double tap): play/pause, except within 6 s of
 * the end of a phone call. */
- (void)accessibilityStartStopToggle {
    if (CFAbsoluteTimeGetCurrent() - _SBAXPhoneCallLastEnded > 6.0) {
        [[NSClassFromString(@"SBMediaController") safeValueForKey:@"sharedInstance"] safeValueForKey:@"togglePlayPause"];
    }
}

/* 0 none, 1 active, 2 incoming, 3 outgoing. */
- (int)_accessibilityCurrentCallState {
    id telephony = [(id)AXSpringBoardGlueSBTelephonyManagerClass() safeValueForKey:@"sharedTelephonyManager"];
    if ([[telephony safeValueForKey:@"incomingCallExists"] boolValue]) {
        return 2;
    }
    if ([[telephony safeValueForKey:@"activeCallExists"] boolValue]) {
        return 1;
    }
    if ([[telephony safeValueForKey:@"outgoingCallExists"] boolValue]) {
        return 3;
    }
    return 0;
}

/* Screen curtain: while it is on, the backlight is held at 1 % (animated when the curtain state
 * changed since the last call). 3GS 0x17c4-0x18a8. */
- (void)setBacklightFactor:(float)factor {
    static BOOL wasEnabled = NO;
    BOOL changed = NO;
    if (_SBAXScreenCurtainEnabled != wasEnabled) {
        changed = YES;
        wasEnabled = _SBAXScreenCurtainEnabled;
    }
    _SBAXRealBacklightFactor = factor;
    if (!_UIAccessibilityIsEnabled()) {
        [super setBacklightFactor:factor];
        return;
    }
    if (_SBAXScreenCurtainEnabled && factor != 0.0f) {
        if (changed) {
            [self animateBacklightToFactor:0.01f duration:0.2 didFinishTarget:nil selector:NULL];
            return;
        }
        [super setBacklightFactor:0.01f];
        return;
    }
    if (changed) {
        [self animateBacklightToFactor:_SBAXRealBacklightFactor duration:0.2 didFinishTarget:nil selector:NULL];
        return;
    }
    [super setBacklightFactor:_SBAXRealBacklightFactor];
}

/* 1500: which app (pid) is at a screen point. */
- (id)accessibilityAttributeValue:(int)attribute forParameter:(id)parameter {
    if (attribute == 1500) {
        CGPoint point = [parameter pointValue];
        return [NSNumber numberWithInt:[self _accessibilityApplicationForPosition:point]];
    }
    return [super accessibilityAttributeValue:attribute forParameter:parameter];
}

/* System-wide attributes vot reads: 1001 orientation, 1002 dimmed ("system sleeping"), 1003 voice
 * control running, 1004 call state, 1005 locked. */
- (id)accessibilityAttributeValue:(int)attribute {
    switch (attribute) {
    case 1001:
        return [NSNumber numberWithInt:[self _accessibilityApplicationOrientation]];
    case 1002:
        return [NSNumber numberWithBool:[[[(id)AXSpringBoardGlueSBAwayControllerClass() safeValueForKey:@"sharedAwayController"]
                                            safeValueForKey:@"isDimmed"] boolValue]];
    case 1003:
        return [NSNumber numberWithBool:[self _accessibilityIsVoiceControlRunning]];
    case 1004:
        return [NSNumber numberWithInt:[self _accessibilityCurrentCallState]];
    case 1005:
        return [NSNumber numberWithBool:[[(id)AXSpringBoardGlueSBAwayControllerClass() sharedAwayController] isLocked]];
    default:
        return [super accessibilityAttributeValue:attribute];
    }
}

- (BOOL)_accessibilityIsVoiceControlRunning {
    static Class VoiceControlClass = Nil;
    if (VoiceControlClass == Nil) {
        VoiceControlClass = NSClassFromString(@"SBVoiceControlAlertDisplay");
    }
    NSArray *subviews = [[UIApp keyWindow] subviews];
    if ([subviews count] != 0) {
        subviews = [[subviews lastObject] subviews];
        if ([subviews count] != 0) {
            return [[subviews lastObject] isKindOfClass:VoiceControlClass];
        }
    }
    return NO;
}

/* SpringBoard's alertOrientation in degrees -> 1 portrait, 2 upside down, 3 landscape (90),
 * 4 landscape (-90), 0 unknown. */
- (int)_accessibilityApplicationOrientation {
    int degrees = [[UIApp valueForKey:@"alertOrientation"] intValue];
    if (degrees == 0) {
        return 1;
    }
    if (degrees < 1) {
        if (degrees == -90) {
            return 4;
        }
    } else {
        if (degrees == 90) {
            return 3;
        }
        if (degrees == 180) {
            return 2;
        }
    }
    return 0;
}

/* Pid of the app whose CoreAnimation context is at the point (0 = SpringBoard itself). The last
 * answer is cached by client port. */
- (int)_accessibilityApplicationForPosition:(CGPoint)point {
    static mach_port_t LastAppPort = MACH_PORT_NULL;
    static int LastAppPid = 0;
    mach_port_t port = [self _machPortForPoint:point];
    if (port == LastAppPort) {
        if (port == MACH_PORT_NULL && LastAppPid != 0) {
            LastAppPid = 0;
        }
        return LastAppPid;
    }
    NSArray *apps = [self _accessibilityRunningApplications];
    int count = (int)[apps count];
    for (int i = 0; i < count; i++) {
        id app = [apps objectAtIndex:i];
        const char *bundleID = [[app safeValueForKey:@"bundleIdentifier"] UTF8String];
        if (bundleID == NULL) {
            continue;
        }
        mach_port_t appPort = GSCopyPurpleNamedPort(bundleID);
        if (port == appPort) {
            LastAppPid = [[app safeValueForKey:@"pid"] intValue];
            LastAppPort = port;
            return LastAppPid;
        }
        if (appPort != MACH_PORT_NULL) {
            mach_port_deallocate(mach_task_self(), appPort);
        }
    }
    return 0;
}

- (void)_accessibilityDeactivationAnimationWillBegin {
    [super _accessibilityDeactivationAnimationWillBegin];
    UIAccessibilityPostNotification(UIAccessibilitySpringBoardReturnNotification, NULL);
}

- (void)powerDown {
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, accessibilityLocalizedString(@"shutting.down"));
    [super powerDown];
}

- (void)reboot {
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, accessibilityLocalizedString(@"rebooting"));
    [super reboot];
}

- (void)_accessibilityStatusChanged:(id)notification {
    [super _accessibilityStatusChanged:notification];
    if (_UIAccessibilityIsEnabled()) {
        [self accessibilityInitialize];
    }
}

- (void)accessibilityDisable {
    if ([self _accessibilityEventTapCallback] == (void *)_accessibilityEventTapCallback) {
        [self _accessibilitySetEventTapCallback:NULL];
        SBAX_TRACE(@"VOT2G: event tap off (accessibilityDisable)");
    }
    /* 3GS quirk kept: the observer was added with a NULL observer, so this removal (observer self)
     * leaves it registered. */
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), self,
                                       CFSTR("com.apple.mobile.SubstantialTransition"), NULL);
    SBAX_TRACE(@"VOT2G: tear down requested (explicit: accessibilityDisable)");
    [_VOTConnection tearDownVoiceOverTouchConnection];
}

- (void)accessibilityInitialize {
    _SBAXInstance = self;
    [self _registerForBroadcastNotifications];
    _VOTConnection = [SBVoiceOverTouchConnection defaultConnection];
    [self _accessibilitySetEventTapCallback:(void *)_accessibilityEventTapCallback];
    _SBAXEventLocationOffset = CGPointZero;
    _SBAXPhoneCallLastEnded = CFAbsoluteTimeGetCurrent() - 6.0;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, _appTransitionOccurred,
                                    CFSTR("com.apple.mobile.SubstantialTransition"), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    SBAX_TRACE(@"VOT2G: accessibilityInitialize: event tap on (callback %s), connection %p",
               [self _accessibilityEventTapCallback] == (void *)_accessibilityEventTapCallback ? "installed" : "NOT INSTALLED",
               _VOTConnection);
}

- (BOOL)_accessibilityIsSystemWideServer {
    return YES;
}

- (void)_registerForBroadcastNotifications {
    _AXUIElementRegisterSystemWideServerBroadcastRelayerCallback(_axBroadcastEventHandler, self);
}

- (void)_beginLockCountdown {
    [_SBAXLockButtonTimer release];
    _SBAXLockButtonTimer = nil;
    [self lockButtonWasHeld];
}

/* Lock button down then up, to the purple system event port. */
- (void)_simulateLockPhoneEvent {
    SBAXGSEventRecord event;
    memset(&event, 0, sizeof(event));
    event.type = kSBAXGSEventLockButtonDown;
    event.timestamp = GSCurrentEventTimestamp();
    mach_port_t port = GSGetPurpleSystemEventPort();
    GSSendEvent(&event, port);
    event.type = kSBAXGSEventLockButtonUp;
    event.timestamp = GSCurrentEventTimestamp();
    GSSendEvent(&event, port);
}

/* Menu (home) button down then up, with one timestamp. */
- (void)_simulateHomeButtonPress {
    _SBAXMenuButtonClickCount = 0;
    [_SBAXDoubleTapLockButtonTimer release];
    _SBAXDoubleTapLockButtonTimer = nil;
    SBAXGSEventRecord event;
    memset(&event, 0, sizeof(event));
    event.type = kSBAXGSEventMenuButtonDown;
    event.timestamp = GSCurrentEventTimestamp();
    mach_port_t port = GSGetPurpleSystemEventPort();
    GSSendEvent(&event, port);
    event.type = kSBAXGSEventMenuButtonUp;
    GSSendEvent(&event, port);
}

/* The CoreAnimation client (app) port under a point, else the purple system event port. */
- (unsigned int)_machPortForPoint:(CGPoint)point {
    NSArray *displays = [[CAWindowServer serverIfRunning] displays];
    CAWindowServerDisplay *display = nil;
    if ([displays count] != 0) {
        display = [displays objectAtIndex:0];
    }
    unsigned int port = [display clientPortAtPosition:point];
    if (port == 0) {
        port = GSGetPurpleSystemEventPort();
    }
    return port;
}

- (void)noteUIOrientationChanged:(int)orientation display:(id)display {
    [super noteUIOrientationChanged:orientation display:display];
    UIAccessibilityPostNotification(1011, NULL);
    [[NSNotificationCenter defaultCenter] postNotification:[NSNotification notificationWithName:@"SBAXStatusBarOrientationChange"
                                                                                         object:nil]];
}

- (BOOL)_accessibilityCaptureSimulatorEvent:(GSEventRef)event {
    (void)event;
    (void)_UIAccessibilityIsEnabled();
    return NO;
}

@end
