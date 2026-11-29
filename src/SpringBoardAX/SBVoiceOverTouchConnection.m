#include "SBAXInternal.h"

/* SBVoiceOverTouchConnection: SpringBoard's end of vot's link. It registers the Mach service
 * com.apple.SpringBoard.VOT and serves the MIG subsystem SBVOTMIGSBVOTDefs (ids 6738134-6738135)
 * whose client is vot's VOTSpringBoardConnection (src/VoiceOverTouch/VOTSpringBoardConnection.m):
 *
 *   RegisterSpringBoardVoiceOver (6738134, reply 6738234): SpringBoard makes a fresh port, keeps a
 *   send right (a CFMachPort whose invalidation means vot died) and moves the receive right to vot.
 *   PostSpringBoardVoiceOverData (6738135, one-way): a message type 0x5dd-0x5ea plus an
 *   AXSerialize'd value (inline up to 4096 bytes, else out of line): repost a GS event, the
 *   VoiceOver cursor frame, the capture mode, synthetic taps and finger events, orientation,
 *   the confirmation panel, the screen curtain, answer/hang up, "user event occurred".
 *
 * It also owns the VoiceOver window: a full-screen, non-interactive SBVOTWindow just below the
 * HUD level holding the cursor (SBVoiceOverTouchCursorDisplay) and the screen curtain.
 * 3GS __text 0x277c-0x3a10. */

static id _SBVOTConnection = nil;                   /* +defaultConnection */
static mach_port_t _SBVOTPort = MACH_PORT_NULL;     /* vot's connection port; 0 = no vot */
static CFRunLoopSourceRef server_source = NULL;     /* the MIG server source */

/* VOT2G: the CFMachPort of the CURRENT vot registration. A dead-name callback from an older
 * registration must not tear down a newer one (see _registerVOTConnectionWithPort:). */
static CFMachPortRef sSBAXCurrentVOTMachPort = NULL;

/* VOT2G: trace at most this many PostSpringBoardVoiceOverData lines per vot registration; every
 * cursor frame and pass-through drag is a post, and the trace writes a file on the main thread. */
static int sSBAXPostTraceBudget = 200;

/* VOT2G: why the next tear-down happens (trace only). */
__attribute__((visibility("hidden"))) const char *gSBAXTearDownReason = NULL;
__attribute__((visibility("hidden"))) extern int gSBAXTraceEventBudget;

/* The MIG subsystem table (defined at the end of this file). */
struct SBVOTMIGSubsystem {
    mig_routine_t (*server)(mach_msg_header_t *);
    mach_msg_id_t start;
    mach_msg_id_t end;
    mach_msg_size_t maxsize;
    vm_address_t reserved;
    struct routine_descriptor routine[2];
};
extern const struct SBVOTMIGSubsystem _SERVER_SBVOTMIGSBVOTDefs_subsystem;

static void _voiceOverTouchDied(CFMachPortRef port, void *info);

/* CFMachPort invalidation callback: vot's receive right went away (dead name). */
static void _voiceOverTouchDied(CFMachPortRef port, void *info) {
    void *pool = NSPushAutoreleasePool(NULL);
    puts("VoiceOverTouch died...");
    /* VOT2G: the 3GS tears down whatever connection is current. When vot re-registers (its posts use
     * a zero send timeout, so a busy SpringBoard makes vot think the link died), the death of an
     * older registration would then cut off the newer vot, silently: posts are one-way. */
    if (port != sSBAXCurrentVOTMachPort) {
        SBAX_TRACE(@"VOT2G: stale dead-name callback for CFMachPort %p ignored (current %p)", port, sSBAXCurrentVOTMachPort);
        NSPopAutoreleasePool(pool);
        return;
    }
    if (info != NULL) {
        gSBAXTearDownReason = "dead name: vot's port was invalidated";
        [(id)info tearDownVoiceOverTouchConnection];
    }
    NSPopAutoreleasePool(pool);
}

/* Undo the CoreAnimation context offset between the screen and the app under the screen centre
 * (the status-bar shift of a double-height bar), so the cursor lands on the element. */
CGPoint AXSpringBoardConvertPointForContext(CGPoint point) {
    static CGPoint CenterPoint;
    if (CenterPoint.x == 0.0f) {
        CGSize screen = [UIHardware mainScreenSize];
        CenterPoint.x = screen.width * 0.5f;
        CenterPoint.y = screen.height * 0.5f;
    }
    NSArray *displays = [[CAWindowServer serverIfRunning] displays];
    CAWindowServerDisplay *display = nil;
    if ([displays count] != 0) {
        display = [displays objectAtIndex:0];
    }
    unsigned int contextId = [display contextIdAtPosition:CenterPoint];
    CGPoint converted = [display convertPoint:point toContextId:contextId];
    if (point.x != converted.x || point.y != converted.y) {
        point.x = point.x - (converted.x - point.x);
        point.y = point.y - (converted.y - point.y);
    }
    return point;
}

@implementation SBVoiceOverTouchConnection

+ (id)defaultConnection {
    if (_SBVOTConnection == nil) {
        _SBVOTConnection = [[SBVoiceOverTouchConnection allocWithZone:NULL] init];
        [_SBVOTConnection _registerForMachConnection];
    }
    return _SBVOTConnection;
}

- (void)_sendUserEventOccurred {
    [UIApp sendUserEventToSpringBoard];
}

/* Screen curtain: a 99 % black view over the screen and the backlight held at 1 %. */
- (void)_setScreenCurtainEnabled:(BOOL)enabled {
    SBAX_TRACE(@"VOT2G: screen curtain %s", enabled ? "on" : "off");
    [UIView beginAnimations:@"VOTScreenCurtain" context:NULL];
    if (!enabled) {
        [_screenCurtain setBackgroundColor:[UIColor clearColor]];
        [UIView commitAnimations];
    } else {
        /* VOT2G: only with a content view to own it; the 3GS releases the new view right after
         * -addSubview:, so with a nil _contentView the ivar would dangle. */
        if (_screenCurtain == nil && _contentView != nil) {
            CGSize screen = [UIHardware mainScreenSize];
            _screenCurtain = [[SBVoiceOverTouchScreenCurtain allocWithZone:NULL]
                initWithFrame:CGRectMake(0.0f, 0.0f, screen.width, screen.height)];
            [_contentView setAlpha:1.0f];
            [_screenCurtain setOpaque:NO];
            [_screenCurtain setUserInteractionEnabled:NO];
            [_contentView addSubview:_screenCurtain];
            [_contentView bringSubviewToFront:_screenCurtain];
            [_screenCurtain release];
        }
        [_screenCurtain setBackgroundColor:[UIColor colorWithRed:0.0f green:0.0f blue:0.0f alpha:0.99f]];
        [UIView commitAnimations];
        if ([[(id)AXSpringBoardGlueSBAwayControllerClass() sharedAwayController] isDimmed]) {
            return;
        }
    }
    AXSpringBoardSetScreenCurtainEnabled(enabled);
}

/* vot's "answer / hang up" gesture. The 3GS sends the telephony manager's methods through
 * -safeValueForKey:, which runs them as a key-value lookup; kept. */
- (void)_toggleCallState {
    id telephony = [(id)AXSpringBoardGlueSBTelephonyManagerClass() safeValueForKey:@"sharedTelephonyManager"];
    NSString *action;
    if ([[telephony safeValueForKey:@"incomingCallExists"] boolValue]) {
        action = @"answerIncomingCall";
    } else if ([[telephony safeValueForKey:@"activeCallExists"] boolValue] ||
               [[telephony safeValueForKey:@"outgoingCallExists"] boolValue]) {
        action = @"disconnectCall";
    } else {
        return;
    }
    [telephony safeValueForKey:action];
}

/* Moves the VoiceOver cursor (a rounded rectangle at least 15 x 15, plus a 2-point margin) to
 * the frame, or hides it for an empty or off-screen frame. 3GS 0x2ed0-0x31ee. */
- (void)displayVoiceOverTouchCursor:(CGRect)frame {
    CGSize screen = [UIHardware mainScreenSize];
    if (frame.size.height < 1.0f || frame.size.width < 1.0f || frame.size.width > screen.width ||
        !(frame.size.height <= screen.height)) {
        [_cursorDisplay setIsHidden:YES];
        frame.size = CGSizeZero;
        [_cursorDisplay setCursorFrame:frame];
        return;
    }
    float dx = (frame.size.width < 15.0f) ? (15.0f - frame.size.width) + 2.0f : 2.0f;
    float dy = (frame.size.height < 15.0f) ? (15.0f - frame.size.height) + 2.0f : 2.0f;
    CGRect cursor = CGRectInset(frame, -dx, -dy);
    cursor.origin = AXSpringBoardConvertPointForContext(cursor.origin);
    if (_cursorDisplay == nil) {
        if (_contentView == nil) {
            return; /* VOT2G: as for the curtain, never leave _cursorDisplay dangling */
        }
        _cursorDisplay = [[SBVoiceOverTouchCursorDisplay allocWithZone:NULL] initWithFrame:cursor];
        [_cursorDisplay setBackgroundColor:[UIColor clearColor]];
        [_contentView setAlpha:1.0f];
        [_cursorDisplay setAlpha:0.75f];
        [_cursorDisplay setOpaque:NO];
        [_cursorDisplay setUserInteractionEnabled:NO];
        [_contentView addSubview:_cursorDisplay];
        [_cursorDisplay release];
        [_cursorDisplay setCursorFrame:cursor];
        if (_screenCurtain != nil) {
            [_contentView bringSubviewToFront:_screenCurtain];
        }
        return;
    }
    if ([_cursorDisplay isHidden]) {
        [_cursorDisplay setIsHidden:NO];
    }
    [_cursorDisplay setCursorFrame:cursor];
}

/* vot hands back a captured event to deliver to the app under its window location, untapped. */
- (void)repostEventForVoiceOverTouch:(NSData *)eventData {
    const SBAXGSEventRecord *record = (const SBAXGSEventRecord *)[eventData bytes];
    if (record != NULL && eventData != nil) {
        mach_port_t port = [UIApp _machPortForPoint:record->windowLocation];
        AXSBSendEventUntapped(record, port);
    }
}

/* A VoiceOver double tap: finger down and up at the point, passed through to the app. */
- (void)simulatePressAtPoint:(CGPoint)point {
    AXSpringBoardSendPressFingerEvent(YES, point, 0x3000000, NULL);
    AXSpringBoardSendPressFingerEvent(NO, point, 0x3000000, NULL);
}

- (void)setDeviceOrientation:(int)orientation {
    AXSpringBoardSendDeviceChangeEvent(orientation);
}

- (void)setAccessibilityInspectorInfo:(id)info {
    if (_inspector == nil) {
        _inspector = [[SBAXInspector allocWithZone:NULL] init];
    }
    [_inspector setAccessibilityInfo:info];
}

- (void)dealloc {
    gSBAXTearDownReason = "explicit: connection deallocated";
    [self tearDownVoiceOverTouchConnection];
    [_votWindow release];
    [_inspector release];
    if (server_source != NULL) {
        mach_port_name_t name = MSHGetMachPortFromSource(server_source);
        CFRunLoopSourceInvalidate(server_source);
        mach_port_destroy(mach_task_self(), name);
        CFRelease(server_source);
        server_source = NULL;
    }
    [super dealloc];
}

/* vot went away or VoiceOver was switched off: stop capturing, hide everything. */
- (void)tearDownVoiceOverTouchConnection {
    SBAX_TRACE(@"VOT2G: connection torn down (%s), vot port was 0x%x",
               gSBAXTearDownReason != NULL ? gSBAXTearDownReason : "explicit", _SBVOTPort);
    gSBAXTearDownReason = NULL;
    setCaptureEvents(NO);
    setCaptureMode(0);
    [self _handleVOTConfirmation:NO];
    [self _setScreenCurtainEnabled:NO];
    [self displayVoiceOverTouchCursor:CGRectZero];
    [_inspector release];
    _inspector = nil;
    _SBVOTPort = MACH_PORT_NULL;
    if (_votMachPort != NULL) {
        mach_port_name_t name = CFMachPortGetPort(_votMachPort);
        CFMachPortSetInvalidationCallBack(_votMachPort, NULL);
        mach_port_deallocate(mach_task_self(), name);
        CFRelease(_votMachPort);
        _votMachPort = NULL;
    }
    sSBAXCurrentVOTMachPort = NULL;
}

/* Checks in (or, as on both devices, registers: SpringBoard's launchd job does not declare the
 * service) com.apple.SpringBoard.VOT and serves the MIG subsystem on the main run loop. */
- (void)_registerForMachConnection {
    /* VOT2G: initialised; if both the check-in and mach_port_allocate failed, the 3GS handed an
     * uninitialised port to MSHCreateMIGServerSource (with 0 it allocates a port of its own). */
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_check_in(bootstrap_port, kSBAXVOTServiceName, &port);
    kern_return_t checkInResult = kr;
    kern_return_t registerResult = -1;
    if (kr != KERN_SUCCESS) {
        NSLog(@"Could not check in as: %s\n", kSBAXVOTServiceName);
        kr = mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port);
        if (kr == KERN_SUCCESS) {
            kr = mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
            if (kr == KERN_SUCCESS) {
                registerResult = bootstrap_register2(bootstrap_port, kSBAXVOTServiceName, port, 0);
            }
        }
    }
    /* VOT2G: the 3GS leaves the service port at the default queue limit (5). vot posts with a zero
     * send timeout, so while SpringBoard's main thread is busy (app launches, pass-through drags on
     * the 412 MHz 2G) posts fail and vot re-registers. Raise it as AXRuntime does for observer ports. */
    if (port != MACH_PORT_NULL) {
        integer_t qlimit = MACH_PORT_QLIMIT_LARGE;
        mach_port_set_attributes(mach_task_self(), port, MACH_PORT_LIMITS_INFO, &qlimit, 1);
    }
    server_source = MSHCreateMIGServerSource(NULL, 0, (mig_subsystem_t)&_SERVER_SBVOTMIGSBVOTDefs_subsystem, 0, port, NULL);
    if (server_source != NULL) {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), server_source, kCFRunLoopCommonModes);
    }
    SBAX_TRACE(@"VOT2G: Mach service %s: check-in kr 0x%x, fallback kr 0x%x, bootstrap_register2 kr 0x%x, port 0x%x, MIG source %p",
               kSBAXVOTServiceName, checkInResult, kr, registerResult, port, server_source);
}

- (id)AXInspector {
    return _inspector;
}

/* Shows (YES) or dismisses (NO) the "keep VoiceOver on?" panel vot asks for. */
- (void)_handleVOTConfirmation:(BOOL)show {
    if (!show) {
        if (_votConfirmAlertView != nil) {
            SBAX_TRACE(@"VOT2G: confirmation alert dismissed");
            [_votConfirmAlertView dismiss];
            [_votConfirmAlertView release];
            _votConfirmAlertView = nil;
        }
    } else if (_votConfirmAlertView == nil) {
        _votConfirmAlertView = [[UIAlertView allocWithZone:NULL] init];
        [_votConfirmAlertView setTitle:accessibilityLocalizedString(@"VoiceOver.confirmation.title")];
        [_votConfirmAlertView setMessage:accessibilityLocalizedString(GSSystemHasTelephonyCapability()
                                                                          ? @"VoiceOver.confirmation.message.iphone"
                                                                          : @"VoiceOver.confirmation.message.ipod")];
        [_votConfirmAlertView addButtonWithTitle:accessibilityLocalizedString(@"VoiceOver.confirmation.Cancel")];
        [_votConfirmAlertView addButtonWithTitle:accessibilityLocalizedString(@"VoiceOver.confirmation.OK")];
        [_votConfirmAlertView setDelegate:self];
        [_votConfirmAlertView show];
        SBAX_TRACE(@"VOT2G: confirmation alert shown (title %@)", accessibilityLocalizedString(@"VoiceOver.confirmation.title"));
    }
}

/* Cancel (0) turns VoiceOver off again; OK confirms that the user can use it. */
- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (_votConfirmAlertView == alertView) {
        SBAX_TRACE(@"VOT2G: confirmation alert button %d (%s)", (int)buttonIndex,
                   buttonIndex == 0 ? "Cancel: VoiceOver off" : "OK: usage confirmed");
        if (buttonIndex == 0) {
            _AXSApplicationAccessibilitySetEnabled(0);
            _AXSVoiceOverTouchSetEnabled(0);
        } else {
            _AXSVoiceOverTouchSetUsageConfirmed(1);
        }
        [self _handleVOTConfirmation:NO];
    }
}

/* vot registered (port != 0): watch the send right for vot's death and make the VoiceOver window. */
- (void)_registerVOTConnectionWithPort:(unsigned int)port {
    if (port == 0) {
        gSBAXTearDownReason = "explicit: registered with port 0";
        [self tearDownVoiceOverTouchConnection];
        return;
    }
    /* VOT2G: a re-registration (vot thought the link died) replaced _votMachPort without releasing
     * it on the 3GS, leaking the CFMachPort with its death callback still armed. Release the old
     * one exactly as -tearDownVoiceOverTouchConnection does, without tearing the session down. */
    if (_votMachPort != NULL) {
        mach_port_name_t oldName = CFMachPortGetPort(_votMachPort);
        CFMachPortSetInvalidationCallBack(_votMachPort, NULL);
        mach_port_deallocate(mach_task_self(), oldName);
        CFRelease(_votMachPort);
        _votMachPort = NULL;
        SBAX_TRACE(@"VOT2G: vot re-registered; previous connection port 0x%x released", oldName);
    }
    _SBVOTPort = port;
    CFMachPortContext context = { 0, self, NULL, NULL, NULL };
    _votMachPort = CFMachPortCreateWithPort(NULL, port, NULL, &context, NULL);
    sSBAXCurrentVOTMachPort = _votMachPort;
    if (_votMachPort != NULL) {
        CFMachPortSetInvalidationCallBack(_votMachPort, _voiceOverTouchDied);
    }
    if (_votWindow == nil) {
        _votWindow = [SBVOTWindow createWindow];
        _contentView = [[_votWindow subviews] lastObject];
    }
    printf("VoiceOverTouch is back... (%d)\n", _SBVOTPort);
    gSBAXTraceEventBudget = 24;
    sSBAXPostTraceBudget = 200;
    SBAX_TRACE(@"VOT2G: vot registered, connection port 0x%x, CFMachPort %p, VoiceOver window %p, content view %p",
               port, _votMachPort, _votWindow, _contentView);
}

@end

/* ---- MIG server (generated-code shape; checked against the 3GS disassembly 0x34b0-0x3a02) ---- */

/* PostSpringBoardVoiceOverData. Returns 5 (KERN_FAILURE) while no vot is registered. As on the 3GS,
 * a value that failed to unserialize but came back non-NULL is skipped (and not released). */
kern_return_t _SERVER_SBVOTMIGPostSpringBoardVoiceOverData(mach_port_t server, int type, const void *inlineData,
                                                           mach_msg_type_number_t inlineCount, vm_address_t oolData,
                                                           mach_msg_type_number_t oolCount) {
    (void)server;
    if (_SBVOTPort == MACH_PORT_NULL) {
        SBAX_TRACE(@"VOT2G: PostSpringBoardVoiceOverData type 0x%x dropped: no vot registered", type);
        return 5;
    }
    CFTypeRef value = NULL;
    union {
        CGPoint point;
        CGRect rect;
    } geometry;
    memset(&geometry, 0, sizeof(geometry)); /* VOT2G: the 3GS leaves it uninitialised */
    AXError error = AXUnserializeWrapper(inlineData, inlineCount, oolData, oolCount, &value);
    if (SBAXTraceEnabled() && sSBAXPostTraceBudget-- > 0) {
        SBAXTraceLog(@"VOT2G: PostSpringBoardVoiceOverData type 0x%x (inline %u, out of line %u, unserialize %d)", type,
                     (unsigned)inlineCount, (unsigned)oolCount, (int)error);
    }
    if (error != kAXErrorSuccess && value != NULL) {
        goto done;
    }
    switch (type) {
    case kSBAXVOTRepostEvent:
        [[SBVoiceOverTouchConnection defaultConnection] repostEventForVoiceOverTouch:(id)value];
        break;
    case kSBAXVOTEventLocationOffset:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &geometry.point)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        setEventLocationOffset(geometry.point);
        break;
    case kSBAXVOTCursorFrame:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGRectType, &geometry.rect)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        [[SBVoiceOverTouchConnection defaultConnection] displayVoiceOverTouchCursor:geometry.rect];
        break;
    case kSBAXVOTCaptureMode:
        setCaptureMode([(id)value intValue]);
        break;
    case kSBAXVOTSimpleTap:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &geometry.point)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        [[SBVoiceOverTouchConnection defaultConnection] simulatePressAtPoint:geometry.point];
        break;
    case kSBAXVOTDeviceOrientation:
        [[SBVoiceOverTouchConnection defaultConnection] setDeviceOrientation:[(id)value integerValue]];
        break;
    case kSBAXVOTAXInspectorInfo:
        [[SBVoiceOverTouchConnection defaultConnection] setAccessibilityInspectorInfo:(id)value];
        break;
    case kSBAXVOTFingerTouch:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &geometry.point)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        AXSpringBoardSendRawFingerEvent(1, geometry.point, 0, NULL);
        break;
    case kSBAXVOTFingerDrag:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &geometry.point)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        AXSpringBoardSendRawFingerEvent(2, geometry.point, 0, NULL);
        break;
    case kSBAXVOTFingerLift:
        if (value == NULL) {
            goto done;
        }
        if (!AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &geometry.point)) {
            break; /* VOT2G: wrong value type: the 3GS used the uninitialised geometry */
        }
        AXSpringBoardSendRawFingerEvent(6, geometry.point, 0, NULL);
        break;
    case kSBAXVOTConfirmation:
        [[SBVoiceOverTouchConnection defaultConnection] _handleVOTConfirmation:[(id)value boolValue]];
        break;
    case kSBAXVOTScreenCurtain:
        [[SBVoiceOverTouchConnection defaultConnection] _setScreenCurtainEnabled:[(id)value boolValue]];
        break;
    case kSBAXVOTToggleCallState:
        [[SBVoiceOverTouchConnection defaultConnection] _toggleCallState];
        break;
    case kSBAXVOTUserEventOccurred:
        [[SBVoiceOverTouchConnection defaultConnection] _sendUserEventOccurred];
        break;
    default:
        break;
    }
    if (value != NULL) {
        CFRelease(value);
    }
done:
    if (oolData != 0 && oolCount != 0) {
        munmap((void *)oolData, oolCount);
    }
    return KERN_SUCCESS;
}

/* RegisterSpringBoardVoiceOver: a new receive right (queue limit 1) with a send right; a dead-name
 * request on it goes to the service port; the receive right is moved to vot in the reply. */
kern_return_t _SERVER_SBVOTMIGRegisterSpringBoardVoiceOver(mach_port_t server, mach_port_t *outPort) {
    ipc_space_t task = mach_task_self();
    integer_t limits = 1;                 /* mach_port_limits_t { mpl_qlimit = 1 } */
    mach_port_t previous = MACH_PORT_NULL;
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t allocResult = mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port);
    kern_return_t insertResult = mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND);
    /* 3GS: the count passed is 4 (the size of mach_port_limits_t, not MACH_PORT_LIMITS_INFO_COUNT). */
    mach_port_set_attributes(task, port, MACH_PORT_LIMITS_INFO, &limits, 4);
    kern_return_t notifyResult = mach_port_request_notification(mach_task_self(), port, MACH_NOTIFY_DEAD_NAME, 0, server,
                                                                MACH_MSG_TYPE_MAKE_SEND_ONCE, &previous);
    SBAX_TRACE(@"VOT2G: RegisterSpringBoardVoiceOver received on 0x%x: new port 0x%x (allocate kr 0x%x, insert kr 0x%x, "
               @"dead-name request kr 0x%x)", server, port, allocResult, insertResult, notifyResult);
    [_SBVOTConnection _registerVOTConnectionWithPort:port];
    *outPort = port;
    return KERN_SUCCESS;
}

typedef struct {
    mach_msg_header_t Head;                  /* 0x00 */
    mach_msg_body_t msgh_body;               /* 0x18 */
    mach_msg_ool_descriptor_t data;          /* 0x1c address, 0x20 size, 0x27 type */
    NDR_record_t NDR;                        /* 0x28 */
    int type;                                /* 0x30 */
    mach_msg_type_number_t inlineCount;      /* 0x34 */
    char inlineData[4096];                   /* 0x38, then the 4-byte out-of-line count */
    mach_msg_type_number_t oolCount;
} SBVOTPostDataRequest;

typedef struct {
    mach_msg_header_t Head;                  /* 0x00 */
    mach_msg_body_t msgh_body;               /* 0x18 */
    mach_port_t name;                        /* 0x1c */
    uint32_t pad1;                           /* 0x20 */
    uint16_t pad2;                           /* 0x24 */
    uint8_t disposition;                     /* 0x26 */
    uint8_t type;                            /* 0x27 */
} SBVOTRegisterReply;
_Static_assert(sizeof(SBVOTRegisterReply) == 0x28, "RegisterSpringBoardVoiceOver reply is 0x28 bytes");

static uint32_t _swap32(uint32_t v) {
    return (v << 24) | ((v >> 8 & 0xff) << 16) | ((v >> 16 & 0xff) << 8) | (v >> 24);
}

static void _XPostSpringBoardVoiceOverData(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    SBVOTPostDataRequest *In0P = (SBVOTPostDataRequest *)InHeadP;
    mig_reply_error_t *OutP = (mig_reply_error_t *)OutHeadP;
    kern_return_t rc = MIG_BAD_ARGUMENTS;
    mach_msg_size_t size = In0P->Head.msgh_size;
    if (!(In0P->Head.msgh_bits & MACH_MSGH_BITS_COMPLEX) || size < 0x3c || In0P->msgh_body.msgh_descriptor_count != 1 ||
        size > 0x103c) {
        goto bad;
    }
    if (In0P->data.type != MACH_MSG_OOL_DESCRIPTOR) {
        rc = MIG_TYPE_ERROR;
        goto bad;
    }
    if (In0P->NDR.int_rep != NDR_record.int_rep) {
        In0P->inlineCount = _swap32(In0P->inlineCount);
    }
    mach_msg_size_t padded = (In0P->inlineCount + 3) & ~3U;
    if (padded + 0x3c != size) {
        goto bad;
    }
    mach_msg_type_number_t *oolCount = (mach_msg_type_number_t *)(In0P->inlineData + padded);
    if (In0P->NDR.int_rep != NDR_record.int_rep) {
        In0P->type = _swap32((uint32_t)In0P->type);
        *oolCount = _swap32(*oolCount);
    }
    OutP->RetCode = _SERVER_SBVOTMIGPostSpringBoardVoiceOverData(In0P->Head.msgh_local_port, In0P->type, In0P->inlineData,
                                                                 In0P->inlineCount, (vm_address_t)In0P->data.address, *oolCount);
    return;
bad:
    OutP->RetCode = rc;
    memcpy(&OutP->NDR, &NDR_record, sizeof(NDR_record_t));
}

static void _XRegisterSpringBoardVoiceOver(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    SBVOTRegisterReply *OutP = (SBVOTRegisterReply *)OutHeadP;
    kern_return_t rc;
    if ((InHeadP->msgh_bits & MACH_MSGH_BITS_COMPLEX) || InHeadP->msgh_size != sizeof(mach_msg_header_t)) {
        rc = MIG_BAD_ARGUMENTS;
    } else {
        OutP->disposition = MACH_MSG_TYPE_MOVE_RECEIVE;
        OutP->type = MACH_MSG_PORT_DESCRIPTOR;
        rc = _SERVER_SBVOTMIGRegisterSpringBoardVoiceOver(InHeadP->msgh_local_port, &OutP->name);
        if (rc == KERN_SUCCESS) {
            OutP->Head.msgh_bits |= MACH_MSGH_BITS_COMPLEX;
            OutP->Head.msgh_size = sizeof(SBVOTRegisterReply);
            OutP->msgh_body.msgh_descriptor_count = 1;
            return;
        }
    }
    ((mig_reply_error_t *)OutHeadP)->RetCode = rc;
    memcpy(&((mig_reply_error_t *)OutHeadP)->NDR, &NDR_record, sizeof(NDR_record_t));
}

/* The subsystem table: server routine, ids [6738134, 6738136), max reply 0x28, then per routine
 * {impl, stub, argc, descr_count, arg_descr, max_reply_msg} (3GS __DATA,__const 0x10218). */
const struct SBVOTMIGSubsystem _SERVER_SBVOTMIGSBVOTDefs_subsystem = {
    SBVOTDefs_server_routine,
    kSBVOTMIGRegisterID,
    kSBVOTMIGRegisterID + 2,
    (mach_msg_size_t)sizeof(SBVOTRegisterReply),
    0,
    {
        { NULL, _XRegisterSpringBoardVoiceOver, 2, 0, NULL, (unsigned int)sizeof(SBVOTRegisterReply) },
        { NULL, _XPostSpringBoardVoiceOverData, 6, 0, NULL, (unsigned int)sizeof(mig_reply_error_t) },
    }
};

boolean_t SBVOTDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    OutHeadP->msgh_bits = (uint8_t)InHeadP->msgh_bits;   /* MACH_MSGH_BITS(MACH_MSGH_BITS_REPLY(bits), 0) */
    OutHeadP->msgh_remote_port = InHeadP->msgh_remote_port;
    OutHeadP->msgh_size = (mach_msg_size_t)sizeof(mig_reply_error_t);
    OutHeadP->msgh_local_port = MACH_PORT_NULL;
    OutHeadP->msgh_id = InHeadP->msgh_id + 100;
    mig_routine_t routine;
    if ((uint32_t)(InHeadP->msgh_id - kSBVOTMIGRegisterID) > 1 ||
        (routine = _SERVER_SBVOTMIGSBVOTDefs_subsystem.routine[InHeadP->msgh_id - kSBVOTMIGRegisterID].stub_routine) == NULL) {
        memcpy(&((mig_reply_error_t *)OutHeadP)->NDR, &NDR_record, sizeof(NDR_record_t));
        ((mig_reply_error_t *)OutHeadP)->RetCode = MIG_BAD_ID;
        return 0;
    }
    (*routine)(InHeadP, OutHeadP);
    return 1;
}

mig_routine_t SBVOTDefs_server_routine(mach_msg_header_t *InHeadP) {
    int msgh_id = InHeadP->msgh_id - kSBVOTMIGRegisterID;
    if ((uint32_t)msgh_id > 1) {
        return NULL;
    }
    return _SERVER_SBVOTMIGSBVOTDefs_subsystem.routine[msgh_id].stub_routine;
}
