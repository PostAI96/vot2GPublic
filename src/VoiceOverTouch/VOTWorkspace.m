/* VOT2G: VOTWorkspace, the heart of vot (3GS vot 0x115fc-0x14694): it starts the output pipeline,
 * says "VoiceOver on.", listens to the accessibility preferences, keeps an AX observer on the
 * system-wide server (SpringBoard) and runs the main run loop until VoiceOver is turned off.
 *
 * Milestone 4 ported the life cycle; Milestone 5 adds the touch path: SpringBoard.axbundle captures
 * touches and button presses and posts each GS event record to vot as AX notification 1003.
 * -_handleGSEventWithData: turns touch records into VOTGestureEvents for -_processGestureEvent:,
 * which feeds ScreenReaderCore's gesture factory and turns its states (tracking, flicks, rotation,
 * pinch, two- and three-finger flicks) into VOTEvent commands for the VOTElementManager. The
 * factory reports taps through -gestureTappingCallbackWithFactory: (and split taps, a second finger
 * tapping while one rests, through -gestureSplitTappingCallbackWithFactory:), and finger movement
 * through -gestureTrackingCallbackWithFactory:. A double tap held down starts tap-and-hold mode,
 * in which vot drives SpringBoard's own finger (touch, drag, lift) at the element's position.
 *
 * Timing and geometry constants (3GS values, kept; Stephen tunes them on the 2G): see
 * analysis/m5_notes_vot.md. Locations are normalized (0..1 of the screen) until VOTDenormalizePoint. */
#include "VOTInternal.h"
#if VOT2G_BRAILLE_SCREEN_INPUT
#include "VOTBrailleScreenInput.h"
#endif

/* Start times for the echo, lock-button and retry clocks: "long ago" (the 3GS constant). */
#define kVOTDistantPastTime (-3061152000.0)

/* AX notifications vot observes on the system-wide element (the 3GS list, in its order). */
static const uint32_t kVOTObservedNotifications[] = {
    1000, 1003, 1004, 1005, 1006, 1001, 1007, 1008, 1009, 1010, 1011, 1012, 1013, 1014, 1015, 1016,
};
enum {
    kVOTNotificationGSEvent            = 1003,   /* 0x3eb: a touch/button event SpringBoard captured */
    kVOTNotificationScreenLocked       = 1004,   /* 0x3ec: the screen locked (VOTElementManager -_handleScreenLock) */
    kVOTNotificationOrientationChanged = 1011,   /* 0x3f3 */
    kVOTNotificationSpringBoardReturn  = 1015,   /* 0x3f7: back on the home screen */
};

static unsigned int sStopCount = 0;

/* ---- C callbacks ---- */

static void VOTPreferencesTypingFeedbackChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                                const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace preferencesTypingFeedbackChange:nil];
}

static void VOTPreferencesSpeechRateChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                            const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace preferencesSpeechRateChange:nil];
}

static void VOTPreferencesSpeakHintsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                            const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace preferencesSpeakHintsChange:nil];
}

static void VOTVoiceOverTouchEnabledChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                            const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace _voiceOverTouchEnabledChange];
}

static void VOTSpeakCorrectionsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                       const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace _speakCorrectionsChanged];
}

static void VOTLanguageChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                               const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace performSelector:@selector(_languageChanged) withObject:nil afterDelay:2.0];
}

static void VOTVoiceOverUsageConfirmed(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                       const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [VOTSharedWorkspace _voiceOverUsageConfirmed];
}

static void VOTSystemWideServerDied(void *userInfo) {
    (void)userInfo;
    void *pool = NSPushAutoreleasePool(NULL);
    [VOTSharedWorkspace _systemWideServerDied];
    NSPopAutoreleasePool(pool);
}

/* AX notifications from SpringBoard's system-wide server. */
static void VOTAXEventCallback(AXObserverRef observer, AXUIElementRef element, uint32_t notification, CFTypeRef data,
                               void *refcon) {
    (void)observer; (void)element;
    VOTWorkspace *workspace = (VOTWorkspace *)refcon;
    void *pool = NSPushAutoreleasePool(NULL);
    @try {
#if VOT2G_BRAILLE_SCREEN_INPUT
        VOTBSIAXNotification((int)notification);   /* the screen locked, the home screen: off */
#endif
        switch (notification) {
            case kVOTNotificationGSEvent:
                [workspace _handleGSEventWithData:(id)data];
                goto done;
            case kVOTNotificationOrientationChanged:
                [workspace _handleOrientationChangedNotification:(CFDataRef)data];
                goto done;
            case kVOTNotificationScreenLocked:
                /* VOT2G (M5): M4 named 1004 "usage confirmed"; the element manager shows it is the screen
                 * lock. The 3GS checks the confirmation, falls through to the SpringBoard return
                 * (0x12e32 -> 0x12e36) and forwards it to the element manager like every notification
                 * but 1003 and 1011. */
                [workspace _checkVoiceOverWasConfirmed];
                [workspace _springBoardReturn];
                break;
            case kVOTNotificationSpringBoardReturn:
                [workspace _springBoardReturn];
                break;
            default:
                break;
        }
        [[workspace _elementManager] handleNotification:(int)notification withData:(id)data];
    done:;
    } @catch (id exception) {
        /* the 3GS swallows exceptions here (landing pad 0x12e7d) */
    }
    NSPopAutoreleasePool(pool);
}

@implementation VOTWorkspace

/* ---- simple state ---- */

- (BOOL)isSystemWideServerAlive        { return _retryState.connected; }
- (VOTElementManager *)_elementManager { return _elementManager; }
- (BOOL)isHomeButtonBeingHeld          { return _vtwFlags.homeButtonHeld; }
- (BOOL)speakAutocorrectionsEnabled    { return _vtwFlags.speakAutocorrectionsEnabled; }
- (int)deviceOrientation               { return _orientation; }
- (void)setTestingMode:(BOOL)flag      { _vtwFlags.testingMode = flag; }
- (BOOL)testingMode                    { return _vtwFlags.testingMode; }
- (BOOL)speechMuted                    { return _speechMuted; }
- (BOOL)tapAndHoldMode                 { return _vtwFlags.tapAndHoldMode; }
- (BOOL)isAudioRoutedToSpeaker         { return _vtwFlags.audioIsRoutedToSpeaker; }
- (BOOL)isRingerSwitchSilent           { return _vtwFlags.ringerSwitchSilent; }
- (double)lastLockButtonPressTime      { return _lastLockButtonPress; }
- (int)typingFeedback                  { return _typingFeedback; }
- (void)setTypingFeedback:(int)value   { _typingFeedback = value; }
- (BOOL)AXInspectorEnabled             { return _AXInspectorEnabled; }
- (void)setAXInspectorEnabled:(BOOL)f  { _AXInspectorEnabled = f; }
- (BOOL)hintsEnabled                   { return _hintsEnabled; }
- (void)setHintsEnabled:(BOOL)flag     { _hintsEnabled = flag; }
- (BOOL)voiceOverMuted                 { return _voiceOverMuted; }
- (BOOL)soundMuted                     { return _soundMuted; }
- (void)setSoundMuted:(BOOL)flag       { _soundMuted = flag; }
- (void)setSpeechMuted:(BOOL)flag      { _speechMuted = flag; }

/* ---- audio route, orientation ---- */

- (void)_activeAudioRouteChanged:(NSNotification *)notification {
    (void)notification;
    id route = [[AVSystemController sharedAVSystemController] attributeForKey:AVController_ActiveAudioRouteAttribute];
    _vtwFlags.audioIsRoutedToSpeaker = [route isEqualToString:@"Speaker"];
#if VOT2G_PIEZO_EARCONS
    VOT2GPiezoSetAudioRoute((CFTypeRef)route);   /* the buzzer's lead-in rule (VOT2GPiezo.h) */
#endif
    [[VOTOutputManager outputManager] updateVolume];
}

/* Orientation numbers: 1 portrait, 2 upside down, 3 landscape left, 4 landscape right. */
- (void)rotateDeviceOrientation:(BOOL)clockwise {
    int orientation;
    switch ([[VOTElement systemWideElement] applicationOrientation]) {
        case 0:
        case 1: orientation = clockwise ? 4 : 3; break;
        case 2: orientation = clockwise ? 3 : 4; break;
        case 3: orientation = clockwise ? 1 : 2; break;
        case 4: orientation = clockwise ? 2 : 1; break;
        default: return;
    }
    [[VOTSpringBoardConnection defaultConnection] setDeviceOrientation:orientation];
}

- (void)resetOrientation {
    [self _setDeviceOrientation:[[VOTElement systemWideElement] applicationOrientation]];
}

- (void)_handleOrientationChangedNotification:(CFDataRef)data {
    (void)data;
    [self performSelector:@selector(resetOrientation) withObject:nil afterDelay:0.35];
}

- (void)_languageChanged {
    [self _stopRunLoop];
}

- (unsigned int)fingerCount {
    return (unsigned int)[[_gestureFactory valueForKeyPathOnMainThread:@"absoluteFingerCount"] integerValue];
}

- (CGPoint)fingerPosition {
    CGPoint raw = CGPointZero;   /* VOT2G: zeroed, a stret message to nil leaves it undefined */
    id value = [_gestureFactory valueForKeyPathOnMainThread:@"rawLocation"];
    if (value != nil) {
        raw = [value pointValue];
    }
    CGPoint position;
    VOTDenormalizePoint(&position, raw);
    return position;
}

- (void)_springBoardReturn {
    [_elementManager handleHomeButtonPress];
    [self performSelector:@selector(resetOrientation) withObject:nil afterDelay:0.35];
}

/* A GS event record from SpringBoard (AX notification 1003, the data is the record and its info).
 * Touches become gesture events; the rest are the buttons SpringBoard.axbundle forwards. */
enum {
    kVOTGSEventHomeButtonDown = 1000,
    kVOTGSEventHomeButtonUp   = 1001,
    kVOTGSEventVolumeUp       = 1007,
    kVOTGSEventVolumeDown     = 1009,
    kVOTGSEventLockButtonDown = 1011,
    kVOTGSEventRingerChanged1 = 1012,
    kVOTGSEventRingerChanged2 = 1013,
};

- (void)_handleGSEventWithData:(id)data {
    VOTGSEventRecord *record = (VOTGSEventRecord *)[data bytes];
    if (record == NULL) {
        return;
    }
    VOTGestureEvent *event = [VOTGestureEvent gestureEventWithGSEventRecord:record];
    if (VOT2GDebugEnabled()) {
        /* VOT2G (M5): the raw touch data, for Stephen's finger tests on the 2G's Zephyr 1 controller:
         * hand type, path count, each path's index/proximity flags, and the fingers vot took. */
        if (record->type == 3001 && record->infoSize >= 0x24) {
            VOTGSHandInfo *hand = (VOTGSHandInfo *)((char *)record + 0x34);
            char paths[256] = "";
            for (unsigned int i = 0; i < hand->pathCount && 0x24 + (i + 1) * sizeof(VOTGSPathInfo) <= record->infoSize; i++) {
                char one[48];
                snprintf(one, sizeof(one), " %u:0x%x(%.0f,%.0f)", (unsigned)hand->paths[i].pathIndex,
                         (unsigned)hand->paths[i].pathProximity, (double)hand->paths[i].pathLocation.x,
                         (double)hand->paths[i].pathLocation.y);
                strlcat(paths, one, sizeof(paths));
            }
            VOT2GDebugLog(@"VOT2G: touch hand type %d, %u paths%s -> %u fingers, flags 0x%x, factory state %d",
                          hand->type, (unsigned)hand->pathCount, paths, (event != nil) ? [event fingerCount] : 0,
                          (unsigned)record->flags, [_gestureFactory gestureState]);
        } else {
            VOT2GDebugLog(@"VOT2G: GS event %d (subtype %u, flags 0x%x)", record->type, record->subtype,
                          (unsigned)record->flags);
        }
    }
#if VOT2G_BRAILLE_SCREEN_INPUT
    /* Braille Screen Input on: the core gets the touches; VoiceOver's gesture factory still sees them,
     * but -_processGestureEvent: then reads only the way out (VOTBrailleScreenInput.h). */
    if (event != nil) {
        switch (VOTBSITakeTouches(record, [_gestureFactory tapSpeed])) {
            case kVOTBSITouchesDropped:
                return;
            case kVOTBSITouchesTaken:
                [self _processGestureEvent:event];
                return;
            default:
                break;
        }
    }
#endif
    if (event != nil) {
        [self _processGestureEvent:event];
        return;
    }
    switch (record->type) {
        case kVOTGSEventHomeButtonDown:
            _vtwFlags.homeButtonHeld = YES;
            break;
        case kVOTGSEventHomeButtonUp:
#if VOT2G_BRAILLE_SCREEN_INPUT
            VOTBSILeave();
#endif
            [self _checkVoiceOverWasConfirmed];
            _vtwFlags.homeButtonHeld = NO;
            [_gestureFactory reset];
            [[VOTCommandHelper commandHelper] setHelpEnabled:NO];
            break;
        case kVOTGSEventVolumeUp:
        case kVOTGSEventVolumeDown: {
            VOTOutputManager *outputManager = [VOTOutputManager outputManager];
            [outputManager alterVoiceOverVolume:(record->type == kVOTGSEventVolumeUp)];
            if (![outputManager isSpeaking]) {
                [[VOTOutputManager outputManager] playSoundFast:@"Sounds/Volume.aiff"];
            }
            if ([self voiceOverMuted]) {
                [self setVoiceOverMuted:NO];
            }
            break;
        }
        case kVOTGSEventLockButtonDown: {
#if VOT2G_BRAILLE_SCREEN_INPUT
            VOTBSILeave();
#endif
            /* Five lock-button presses less than 0.5 s apart restart voiced and mediaserverd. */
            [self _checkVoiceOverWasConfirmed];
            double now = CFAbsoluteTimeGetCurrent();
            if (_lockButtonPressCount == 0 || now - _lastLockButtonPress < 0.5) {
                _lockButtonPressCount++;
                if (_lockButtonPressCount == 5) {
                    [self _selfDestruct];
                    _lockButtonPressCount = 0;
                }
            } else {
                _lockButtonPressCount = 1;
            }
            _lastLockButtonPress = now;
            [[VOTCommandHelper commandHelper] setHelpEnabled:NO];
            [_gestureFactory reset];
            break;
        }
        case kVOTGSEventRingerChanged1:
        case kVOTGSEventRingerChanged2:
            [self _updateRingerSwitchStatus];
            break;
        default:
            break;
    }
}

/* Tap and hold mode: one finger drags SpringBoard's finger, offset so it stays on the element;
 * lifting (any other finger count) lifts it and ends the mode. */
- (void)processTapAndHoldMode:(VOTGestureEvent *)event {
    if ([[VOTCommandHelper commandHelper] helpEnabled]) {
        return;
    }
    CGPoint raw = [_gestureFactory rawLocation];
    CGPoint point;
    if ([event fingerCount] == 1) {
        VOTDenormalizePoint(&point, raw);
        point.x = _tapHoldOffset.x + point.x;
        point.y = _tapHoldOffset.y + point.y;
        [[VOTSpringBoardConnection defaultConnection] postFingerDragAtPoint:point];
    } else {
        _vtwFlags.tapAndHoldMode = NO;
        VOTDenormalizePoint(&point, raw);
        point.x = _tapHoldOffset.x + point.x;
        point.y = _tapHoldOffset.y + point.y;
        [[VOTSpringBoardConnection defaultConnection] postFingerLiftAtPoint:point];
    }
}

/* The tap-hold timer (0.75 s after the second tap of a double tap went down and stayed down):
 * puts SpringBoard's finger down on the current element's centre and enters tap-and-hold mode.
 * Table index elements (the A-Z strip) keep the finger's own vertical position. */
- (void)_tapHoldFired {
    CGPoint point;
    if ([[VOTCommandHelper commandHelper] helpEnabled]) {
        VOTDenormalizePoint(&point, [_gestureFactory rawLocation]);
        [_elementManager handleEvent:[VOTEvent touchEventWithCommand:kVOTCommandTapAndHold point:point info:nil]];
        return;
    }
    VOTElement *element = [_elementManager currentElement];
    if (element == nil) {
        return;
    }
    [element updateCenterPoint];
    CGPoint center = [element centerPoint];
    VOTDenormalizePoint(&point, [_gestureFactory rawLocation]);
    _tapHoldOffset = point;
    _tapHoldOffset.x = center.x - _tapHoldOffset.x;
    if ([element doesHaveTraits:kAXTableIndexTrait]) {
        _tapHoldOffset.y = 0.0f;
    } else {
        _tapHoldOffset.y = center.y - _tapHoldOffset.y;
    }
    [[VOTSpringBoardConnection defaultConnection] postFingerTouchAtPoint:center];
    _vtwFlags.tapAndHoldMode = YES;
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/Drill.aiff"];
}

/* SCRCGestureFactory's tap callback, on every tap down and up.
 *   1 tap, 1 finger: touch at the tap point (command 2), then idle;
 *   1 tap, 2 fingers, up: pause (13) while speaking, else continue (12);
 *   1 tap, 3 fingers: scroll status (28), at once on the up, or after 0.5 s held;
 *   2 taps, 1 finger, up: activate (22, the point as info 101); still down: start the tap-hold
 *     timer (0.75 s) if the taps were within 0.33 x 0.33 of the surface, more than 0.1 s apart and
 *     the finger travelled less than 0.1;
 *   2 taps, 2 fingers, up: start/stop toggle (23); 2 taps, 3 fingers, up: toggle mute (31);
 *   3 taps, 3 fingers, up: toggle the screen curtain (32). */
- (void)gestureTappingCallbackWithFactory:(SCRCGestureFactory *)factory {
#if VOT2G_BRAILLE_SCREEN_INPUT
    if (VOTBSIIsActive()) {   /* Braille Screen Input has the touches */
        return;
    }
#endif
    unsigned int tapCount = [factory tapCount];
    BOOL down = [factory tapIsDown];
    _fingerCount = [factory fingerCount];
    [self _cancelTapAndHold];
    VOTEvent *event = nil;
    BOOL idle = NO;
    CGPoint point;
    int command = 0;

    if (tapCount == 1 && _fingerCount == 1) {
        VOTDenormalizePoint(&point, [factory rawLocation]);
        event = [VOTEvent touchEventWithCommand:kVOTCommandTracking point:point info:nil];
        [event setObject:(id)(_lastEventSimulatesPress ? kCFBooleanTrue : kCFBooleanFalse) forIndex:100];
        idle = YES;
    } else if (tapCount == 2 && _fingerCount == 1) {
        if (!down) {
            SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
            VOTDenormalizePoint(&point, [factory rawLocation]);
            [info setObject:[NSValue valueWithPoint:point] forIndex:101];
            event = [VOTEvent simpleEventWithCommand:kVOTCommandSimpleTap info:info];
            [info release];
        } else {
            CGRect frame = [factory multiTapFrame];
            if (frame.size.width < 0.33f && frame.size.height < 0.33f && [factory tapInterval] > 0.1 &&
                _travelDistance < 0.1f) {
                [_tapHoldTimer dispatchAfterDelay:0.75];
            }
            goto done;
        }
    } else if (tapCount == 1) {
        if (!down && _fingerCount == 2) {
            VOTOutputManager *outputManager = [VOTOutputManager outputManager];
            command = ([outputManager isSpeaking] && ![outputManager isPaused]) ? kVOTCommandPauseSpeaking
                                                                                 : kVOTCommandContinueSpeaking;
        } else if (_fingerCount == 3) {
            if (!_vtwFlags.firedScrollStatus) {
                if (down) {
                    if (![_scrollStatusTimer isPending] || [_scrollStatusTimer isCancelled]) {
                        [_scrollStatusTimer dispatchAfterDelay:0.5];
                    }
                    goto done;
                }
                [_scrollStatusTimer cancel];
                [self _scrollStatusFired];
            } else if (down) {
                return;
            }
            _vtwFlags.firedScrollStatus = NO;
            goto done;
        } else {
            goto done;
        }
    } else if (tapCount == 2) {
        if (!down && _fingerCount == 2) {
            command = kVOTCommandStartStopToggle;
        } else if (!down && _fingerCount == 3) {
            command = kVOTCommandToggleMute;
        } else {
            goto done;
        }
    } else if (tapCount == 3) {
        if (!down && _fingerCount == 3) {
            command = kVOTCommandToggleScreenCurtain;
        } else {
            goto done;
        }
    } else {
        goto done;
    }
    if (command != 0) {
        event = [VOTEvent simpleEventWithCommand:command info:nil];
    }
    if (event != nil && [event command] != kVOTCommandTracking) {
        VOT2GDebugLog(@"VOT2G: tap count %u fingers %u -> command %d", tapCount, _fingerCount, [event command]);
    }
    if (event != nil) {
        [_elementManager handleEvent:event];
    }
    if (idle) {
        [self _processIdle];
    }
done:
    if (!down) {
        _fingerCount = 0;
    }
}

/* A second finger tapped while the first rests on the screen ("split tap"): activate. */
- (void)gestureSplitTappingCallbackWithFactory:(SCRCGestureFactory *)factory {
#if VOT2G_BRAILLE_SCREEN_INPUT
    if (VOTBSIIsActive()) {
        return;
    }
#endif
    CGPoint point;
    VOTDenormalizePoint(&point, [factory rawLocation]);
    SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
    [info setObject:[NSValue valueWithPoint:point] forIndex:101];
    VOTEvent *event = [VOTEvent simpleEventWithCommand:kVOTCommandSimpleTap info:info];
    [info release];
    [_elementManager handleEvent:event];
}

/* A finger moving: speak what is under it (command 2). While the tap-hold timer runs, movement
 * shorter than 0.12 is ignored; longer movement cancels the timer. */
- (void)gestureTrackingCallbackWithFactory:(SCRCGestureFactory *)factory {
#if VOT2G_BRAILLE_SCREEN_INPUT
    if (VOTBSIIsActive()) {
        return;
    }
#endif
    BOOL tapHoldPending = [_tapHoldTimer isPending] && ![_tapHoldTimer isCancelled];
    if (_fingerCount == 0 || _vtwFlags.tapAndHoldMode) {
        return;
    }
    if (tapHoldPending && _travelDistance < 0.12f) {
        return;
    }
    CGPoint point;
    VOTDenormalizePoint(&point, [factory rawLocation]);
    VOTEvent *event = [VOTEvent touchEventWithCommand:kVOTCommandTracking point:point info:nil];
    [event setObject:(id)(_lastEventSimulatesPress ? kCFBooleanTrue : kCFBooleanFalse) forIndex:100];
    [_elementManager handleEvent:event];
    if (tapHoldPending) {
        [self _cancelTapAndHold];
    }
}

/* SCRCGestureFactory states, as this method reads them (numbers are ScreenReaderCore's; the factory
 * sets 4 rotating, 5 pinching, 6 multi-finger drag, and state + 6 when that gesture ends). */
enum {
    kVOTGestureStateIdle       = 0,
    kVOTGestureStateTracking   = 2,
    kVOTGestureStateRotating   = 4,
    kVOTGestureStatePinching   = 5,
    kVOTGestureStateFlick      = 8,
    kVOTGestureStateFlick2     = 9,
    kVOTGestureStateRotateEnded = 10,
    kVOTGestureStatePinchEnded      = 11,
    kVOTGestureStateMultiDragEnded = 12,
};

/* Factory directions: 1 left, 2 right, 3 up, 4 down; 5 horizontal and 6 vertical for multi-finger
 * flicks (the sign of -distance gives the way). */
- (void)_processGestureEvent:(VOTGestureEvent *)gestureEvent {
    _lastEventSimulatesPress = [gestureEvent eventSimulatesPress];
    if (!_lastEventSimulatesPress) {
        [_gestureFactory handleGestureEvent:gestureEvent];
    }
    if (_vtwFlags.tapAndHoldMode) {
        if ([gestureEvent fingerCount] != 0) {
            _travelDistance = _travelDistance + [_gestureFactory distance];
        }
        [self processTapAndHoldMode:gestureEvent];
        return;
    }
    int state = [_gestureFactory gestureState];
    int direction = [_gestureFactory direction];
    unsigned int factoryFingers = [_gestureFactory fingerCount];
    unsigned int eventFingers = [gestureEvent fingerCount];
    if (eventFingers == 0) {
        _travelDistance = 0.0f;
    } else {
        _travelDistance = _travelDistance + [_gestureFactory distance];
    }

    VOTEvent *event = nil;
    BOOL tracked = NO;
    float distance;
    int zone;
#if VOT2G_BRAILLE_SCREEN_INPUT
    if (VOTBSIIsActive()) {
        /* Braille Screen Input has the touches. Of VoiceOver's gestures only the two ways out are read:
         * the rotor, whose first step turns Braille Screen Input off and moves the rotor on, as on iOS
         * (the rotation is measured exactly as below), and the pinch, which VOTBSIGestureFrameDone takes
         * when Braille Screen Input's own checks agree (VOTBrailleScreenInput.h). */
        if (state == kVOTGestureStateRotating && VOTBSIRotorStepLeaves(1)) {
            distance = [_gestureFactory distance];
            zone = (int)((distance < 0.0f) ? floorf(distance / 0.03f) : ceilf(distance / 0.03f));
            if (zone < _rotorSoundZone) {
                [[VOTOutputManager outputManager] playSoundFast:@"Sounds/RotorLeft.aiff"];
            } else if (zone > _rotorSoundZone) {
                [[VOTOutputManager outputManager] playSoundFast:@"Sounds/RotorRight.aiff"];
            }
            _rotorSoundZone = zone;
            zone = (int)((distance < 0.0f) ? floorf(distance / 0.15f) : ceilf(distance / 0.15f));
            if (zone < _continuityZone) {
                event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorLeft info:nil];
            } else if (zone > _continuityZone) {
                event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorRight info:nil];
            }
            _continuityZone = zone;
        } else if (state == kVOTGestureStateIdle) {
            _rotorSoundZone = 0;
            _continuityZone = 0;
        } else if (state == kVOTGestureStateRotateEnded) {
            _rotorSoundZone = 0;
            _continuityZone = 0;
            _vtwFlags.rotating = NO;
        }
        if (event != nil) {
            VOTBSILeave();
            VOT2GDebugLog(@"VOT2G: braille screen input: rotor step %d, off", [event command]);
            [_elementManager stopReadAll];
            [event setTouchVelocity:[_gestureFactory velocity]];
            [event setFingerCount:factoryFingers];
            [_elementManager handleEvent:event];
        }
        _fingerCount = eventFingers;
        _state = state;
        _direction = direction;
        VOTBSIGestureFrameDone(state == kVOTGestureStatePinching ? YES : NO);
        return;
    }
#endif
    switch (state) {
        case kVOTGestureStateIdle:
            _rotorSoundZone = 0;
            _continuityZone = 0;
            break;
        case kVOTGestureStateTracking: {
            /* echo at most every 0.1 s */
            double time = [gestureEvent time];
            if (fabs(time - _lastEchoTime) <= 0.1) {
                break;
            }
            [self gestureTrackingCallbackWithFactory:_gestureFactory];
            tracked = YES;
            _lastEchoTime = time;
            break;
        }
        case kVOTGestureStateRotating:
            /* a click every 0.03 of rotation, a rotor step every 0.15 */
            distance = [_gestureFactory distance];
            zone = (int)((distance < 0.0f) ? floorf(distance / 0.03f) : ceilf(distance / 0.03f));
            if (zone < _rotorSoundZone) {
                [[VOTOutputManager outputManager] playSoundFast:@"Sounds/RotorLeft.aiff"];
            } else if (zone > _rotorSoundZone) {
                [[VOTOutputManager outputManager] playSoundFast:@"Sounds/RotorRight.aiff"];
            }
            _rotorSoundZone = zone;
            zone = (int)((distance < 0.0f) ? floorf(distance / 0.15f) : ceilf(distance / 0.15f));
            if (zone < _continuityZone) {
                event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorLeft info:nil];
            } else if (zone > _continuityZone) {
                event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorRight info:nil];
            }
            _continuityZone = zone;
            break;
        case kVOTGestureStatePinching: {
            /* a selection step every 0.13 of pinch */
            distance = [_gestureFactory distance];
            float step = (float)(int)((distance < 0.0f) ? floorf(distance / 0.13f) : ceilf(distance / 0.13f));
            float current = (float)_continuityZone;
            if (step != current) {
                if (step < current) {
                    event = [VOTEvent simpleEventWithCommand:kVOTCommandSelectionLeft info:nil];
                } else if (step > current) {
                    event = [VOTEvent simpleEventWithCommand:kVOTCommandSelectionRight info:nil];
                }
            }
            _continuityZone = (int)step;
            break;
        }
        case kVOTGestureStateFlick:
        case kVOTGestureStateFlick2: {
            if ([gestureEvent didFallThruToDevice]) {
                break;
            }
            SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
            CGPoint start = [_gestureFactory startLocation];
            CGPoint end = [_gestureFactory endLocation];
            CGPoint middle = CGPointMake((end.x + start.x) * 0.5f, (end.y + start.y) * 0.5f);
            CGPoint point;
            VOTDenormalizePoint(&point, middle);
            [info setObject:[NSValue valueWithPoint:point] forIndex:101];
            switch (direction) {
                case 3: event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorUp info:info]; break;
                case 4: event = [VOTEvent simpleEventWithCommand:kVOTCommandRotorDown info:info]; break;
                case 1: event = [VOTEvent simpleEventWithCommand:kVOTCommandPreviousElement info:info]; break;
                case 2: event = [VOTEvent simpleEventWithCommand:kVOTCommandNextElement info:info]; break;
                default: break;
            }
            [info release];
            break;
        }
        case kVOTGestureStateRotateEnded:
            _rotorSoundZone = 0;
            _continuityZone = 0;
            _vtwFlags.rotating = NO;
            break;
        case kVOTGestureStatePinchEnded:
            _continuityZone = 0;
            break;
        case kVOTGestureStateMultiDragEnded:
            if (factoryFingers == 2) {
                /* two-finger flick up: read from the top; down: read all */
                if (direction != 6) {
                    break;
                }
                event = [VOTEvent simpleEventWithCommand:([_gestureFactory distance] < 0.0f) ? kVOTCommandReadAll
                                                                                              : kVOTCommandReadFromTop
                                                    info:nil];
            } else if (eventFingers == 0 && factoryFingers == 3) {
                /* three-finger flicks scroll by page */
                if (direction == 6) {
                    event = [VOTEvent simpleEventWithCommand:([_gestureFactory distance] < 0.0f) ? kVOTCommandScrollUpPage
                                                                                                  : kVOTCommandScrollDownPage
                                                        info:nil];
                } else if (direction == 5) {
                    event = [VOTEvent simpleEventWithCommand:([_gestureFactory distance] < 0.0f) ? kVOTCommandScrollRightPage
                                                                                                  : kVOTCommandScrollLeftPage
                                                        info:nil];
                } else {
                    break;
                }
            } else {
                break;
            }
            break;
        default:
            break;
    }

    /* No gesture command, but SpringBoard says the touch simulates a press and the finger came up:
     * press (command 3). */
    if (event == nil && _lastEventSimulatesPress && eventFingers == 0) {
        CGPoint point;
        VOTDenormalizePoint(&point, [_gestureFactory rawLocation]);
        event = [VOTEvent touchEventWithCommand:kVOTCommandSimulatedPress point:point info:nil];
    }
    if (event != nil) {
        VOT2GDebugLog(@"VOT2G: gesture state %d direction %d fingers %u -> command %d", state, direction,
                      factoryFingers, [event command]);
        [_elementManager stopReadAll];
        [event setTouchVelocity:[_gestureFactory velocity]];
        [event setFingerCount:factoryFingers];
        [_elementManager handleEvent:event];
    }

    if (state == kVOTGestureStateTracking) {
        eventFingers = factoryFingers;
    }
    _fingerCount = eventFingers;
    if (_fingerCount == 0 && (state == kVOTGestureStateIdle || _state == kVOTGestureStateTracking) && !tracked) {
        [self _processIdle];
    }
    _state = state;
    _direction = direction;
}

- (void)_processIdle {
    [self _cancelTapAndHold];
#if VOT2G_TYPING_MODES
    /* Touch Typing: the idle event also says where the finger lifted (the gesture factory's last
     * position) and whether SpringBoard said the touch simulates a press (info 100, as on tracking
     * events), as in the iPad's 3.2 vot; -[VOTElementManager _handleIdle:] types on lift with them. */
    VOTEvent *event = [VOTEvent simpleEventWithCommand:1 info:nil];
    CGPoint point;
    VOTDenormalizePoint(&point, [_gestureFactory rawLocation]);
    [event setTouchPoint:point];
    [event setObject:(id)(_lastEventSimulatesPress ? kCFBooleanTrue : kCFBooleanFalse) forIndex:100];
    [_elementManager handleEvent:event];
#else
    [_elementManager handleEvent:[VOTEvent simpleEventWithCommand:1 info:nil]];
#endif
}

- (void)_cancelTapAndHold {
    _vtwFlags.tapAndHoldMode = NO;
    [_tapHoldTimer cancel];
}

- (void)_scrollStatusFired {
    _vtwFlags.firedScrollStatus = YES;
    [_elementManager handleEvent:[VOTEvent simpleEventWithCommand:0x1c info:nil]];
}

/* ---- preferences ---- */

- (void)preferencesSpeechRateChange:(id)arg {
    (void)arg;
    [[VOTOutputManager outputManager] resetSpeechRate];
}

- (void)_voiceOverUsageConfirmed {
    _vtwFlags.voiceOverConfirmed = [self _voiceOverIsConfirmed];
    [self _checkVoiceOverWasConfirmed];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(_checkVoiceOverWasConfirmed) object:nil];
}

- (void)_showConfirmPanel {
    [[VOTSpringBoardConnection defaultConnection] showSpringBoardVOConfirmation:YES];
}

- (void)outputRequestFinished:(VOTOutputRequest *)request {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    if (_completionRequest == request) {
        [self _stopRunLoop];
    }
}

- (void)preferencesTypingFeedbackChange:(id)arg {
    (void)arg;
    [self setTypingFeedback:_AXSVoiceOverTouchTypingFeedback()];
}

- (void)preferencesSpeakHintsChange:(id)arg {
    (void)arg;
    [self setHintsEnabled:_AXSVoiceOverTouchHintsEnabled()];
}

- (void)_speakCorrectionsChanged {
    _vtwFlags.speakAutocorrectionsEnabled = _AXSSpeakCorrectionsEnabled();
}

/* SBGetRingerSwitchState: 0 = silent, 1 = ring. */
- (void)_updateRingerSwitchStatus {
    int state = 0;
    SBGetRingerSwitchState(SBSSpringBoardServerPort(), &state);
    _vtwFlags.ringerSwitchSilent = ((unsigned int)state <= 1) ? (BOOL)(1 - state) : NO;
}

/* ---- life cycle ---- */

- (id)init {
    if (VOTSharedWorkspace != nil) {
        [self release];   /* VOT2G: the 3GS leaks the new instance here */
        return [VOTSharedWorkspace retain];
    }
    self = [super init];
    if (self == nil) {
        return nil;
    }
    if (![self isAccessibilityEnabled]) {
        if (![self AXInspectorEnabled]) {
            NSLog(@"VoiceOverTouch exiting because accessibility is not enabled. To enable do this: 'defaults write com.apple.Accessibility AccessibilityEnabled true'");
        }
        [self release];   /* VOT2G: the 3GS leaks it */
        return nil;
    }
    VOTSharedWorkspace = self;
    _lastEchoTime = kVOTDistantPastTime;
    _lastLockButtonPress = kVOTDistantPastTime;
    return self;
}

- (void)_initialize {
    VOT2GDebugLog(@"VOT2G: initialize (AXAPIEnabled %d, VoiceOverTouchEnabled %d, usage confirmed %d, speech muted %d, sound muted %d)",
                  (int)AXAPIEnabled(), (int)_AXSVoiceOverTouchEnabled(), (int)_AXSVoiceOverTouchUsageConfirmed(),
                  (int)_speechMuted, (int)_soundMuted);
    VOTInitializeUtilities();
    [self _sendGreetingMessage];

    /* The touch surface in millimetres (50 x 74). */
    _gestureFactory = [[VOTGestureFactory allocWithZone:NULL] initWithSize:CGSizeMake(50.0f, 74.0f) delegate:self threadKey:nil];
    [_gestureFactory setTapSpeed:0.66f];
    _elementManager = [[VOTElementManager allocWithZone:NULL] init];

    _retryState.lastTime = kVOTDistantPastTime;
    _retryState.connected = YES;
    [self _registerForGSEvents];
    AXUIElementRegisterSystemWideServerDeathCallback(VOTSystemWideServerDied, self);

    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(center, self, VOTPreferencesSpeechRateChanged,
                                    kAXSVoiceOverTouchSpeakingRateChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTPreferencesSpeakHintsChanged,
                                    kAXSVoiceOverTouchHintsEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTPreferencesTypingFeedbackChanged,
                                    kAXSVoiceOverTouchTypingFeedbackNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTVoiceOverTouchEnabledChanged,
                                    kAXSVoiceOverTouchEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTSpeakCorrectionsChanged,
                                    kAXSSpeakCorrectionsEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTLanguageChanged,
                                    CFSTR("com.apple.language.changed"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(center, self, VOTVoiceOverUsageConfirmed,
                                    kAXSVoiceOverTouchUsageConfirmedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

    _vtwFlags.usesDoubleTap = [[[VOTConfiguration rootConfiguration] preferenceForKey:@"UseDoubleTapForInput"] boolValue];
    _orientation = 1;
    _tapHoldTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self selector:@selector(_tapHoldFired) threadKey:nil];
    _scrollStatusTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self selector:@selector(_scrollStatusFired) threadKey:nil];
    [_elementManager updateApplication];

    /* Not yet confirmed: SpringBoard shows its "use VoiceOver?" panel after 0.5 s, and if nobody
     * confirms within 30 s VoiceOver switches itself off again. */
    _vtwFlags.voiceOverConfirmed = [self _voiceOverIsConfirmed];
    if (!_vtwFlags.voiceOverConfirmed) {
        [self performSelector:@selector(_checkVoiceOverWasConfirmed) withObject:nil afterDelay:30.0];
        [self performSelector:@selector(_showConfirmPanel) withObject:nil afterDelay:0.5];
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_activeAudioRouteChanged:)
                                                 name:AVSystemController_ActiveAudioRouteDidChangeNotification
                                               object:[AVSystemController sharedAVSystemController]];
    [self _activeAudioRouteChanged:nil];
    [self _updateRingerSwitchStatus];
    [self preferencesTypingFeedbackChange:nil];
}

- (void)dealloc {
    VOTSharedWorkspace = nil;
    [_tapHoldTimer invalidate];
    [_tapHoldTimer release];
    [_scrollStatusTimer invalidate];
    [_scrollStatusTimer release];
    if (_axEventObserver != NULL) {
        [self _registerForAXNotifications:NO];
        CFRelease(_axEventObserver);
    }
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), self);
    [_completionRequest release];
    [_gestureFactory release];
    [_elementManager release];
    [super dealloc];
}

/* Reconnects to the system-wide server with a back-off: 0.5 s, doubled every 10 tries, at most 5 s;
 * reset after a minute without failures. */
- (void)_systemWideServerDied {
    if (_retryState.connected) {
        _retryState.connected = NO;
        [[VOTSpringBoardConnection defaultConnection] informConnectionDied];
        [_gestureFactory reset];
    }
    if (_axEventObserver != NULL) {
        [self _registerForAXNotifications:NO];
        CFRelease(_axEventObserver);
        _axEventObserver = NULL;
    }
    double now = CFAbsoluteTimeGetCurrent();
    if (now - _retryState.lastTime > 60.0) {
        _retryState.count = 0;
        _retryState.delay = 0.5;
    }
    double delay;
    if (++_retryState.count % 10 == 0) {
        _retryState.delay += _retryState.delay;
        _retryState.count = 0;
    }
    delay = _retryState.delay;
    if (delay > 5.0) {
        delay = 5.0;
        _retryState.delay = 5.0;
    }
    _retryState.lastTime = now;
    VOT2GDebugLog(@"VOT2G: system-wide server gone; retrying in %.2f s", delay);
    [self performSelector:@selector(_registerForGSEvents) withObject:nil afterDelay:delay];
}

- (BOOL)isAccessibilityEnabled {
    return AXAPIEnabled();
}

- (BOOL)isVoiceOverTouchPreferenceEnabled {
    return _AXSVoiceOverTouchEnabled();
}

/* Announces the new orientation and moves the cursor away while the app relayouts. */
- (void)_setDeviceOrientation:(int)orientation {
    int current = _orientation;
    if (current == orientation) {
        return;
    }
    if (orientation == 1) {
        if (current == 0) {
            return;   /* 0 and 1 are both portrait */
        }
    } else if (orientation == 0 && current == 1) {
        return;
    }
    _orientation = orientation;
    NSString *key;
    switch (_orientation) {
        case 0:
        case 1: [_gestureFactory setOrientation:0]; key = @"rotate.portrait"; break;
        case 2: [_gestureFactory setOrientation:1]; key = @"rotate.portrait.upsidedown"; break;
        case 3: [_gestureFactory setOrientation:3]; key = @"rotate.landscape.left"; break;
        case 4: [_gestureFactory setOrientation:2]; key = @"rotate.landscape.right"; break;
        default: key = nil; break;
    }
    NSString *announcement = (key != nil) ? VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil) : nil;
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:announcement];
    [request setCannotBeInterrupted:YES];
    [request send];
    [request release];
    [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
    [_elementManager performSelector:@selector(updateApplicationAndSpeak:) withObject:[NSNumber numberWithBool:NO] afterDelay:0.35];
}

- (void)setVoiceOverMuted:(BOOL)flag {
    _voiceOverMuted = flag;
    [self setSpeechMuted:flag];
    [self setSoundMuted:flag];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    /* As on the 3GS: voiceover.muted.on when unmuting, voiceover.muted.off when muting. */
    NSString *key = _voiceOverMuted ? @"voiceover.muted.off" : @"voiceover.muted.on";
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil)];
    [[[request outputActions] lastObject] setObject:(id)kCFBooleanTrue forVariant:0x17];
    [request send];
    [request release];
}

/* First call: say "VoiceOver off." and stop the run loop when it has been spoken (or after 3 s).
 * A third call stops at once. */
- (void)stop {
    VOT2GDebugLog(@"VOT2G: stop (call %u)", sStopCount + 1);
    if ([self AXInspectorEnabled]) {
        [self _stopRunLoop];
        return;
    }
    if (sStopCount == 0) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"voiceover.off", nil)];
        [request addCompletionDelegate:self];
        [request setCannotBeInterrupted:YES];
        _completionRequest = [request retain];
        [request send];
        [request release];
        [self performSelector:@selector(outputRequestFinished:) withObject:_completionRequest afterDelay:3.0];
    } else if (sStopCount == 2) {
        [self _stopRunLoop];
    }
    sStopCount++;
}

- (void)_sendGreetingMessage {
    if ([[VOTElement systemWideElement] isSystemSleeping]) {
        VOT2GDebugLog(@"VOT2G: greeting skipped: the system is sleeping");
        return;
    }
    VOT2GDebugLog(@"VOT2G: greeting \"%@\"", VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"welcome.message", nil));
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"welcome.message", nil)];
    [request setCannotBeInterrupted:YES];
    [request send];
    [request release];
}

/* Observes SpringBoard's system-wide AX server, then asks SpringBoard to route events to vot
 * (capture mode 1; 2 in AX inspector mode) and restores the screen curtain. Any failure is handled
 * as a dead server (retry with back-off). */
- (void)_registerForGSEvents {
    pid_t pid = 0;
    AXUIElementGetPid([SCRCUIElement systemWideAXUIElement], &pid);
    CFRunLoopSourceRef source = NULL;
    long registerResult = 0;
    if ((_axEventObserver != NULL || AXObserverCreate(pid, VOTAXEventCallback, &_axEventObserver) == kAXErrorSuccess) &&
        (source = AXObserverGetRunLoopSource(_axEventObserver)) != NULL) {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        if ((registerResult = [self _registerForAXNotifications:YES]) == kAXErrorSuccess) {
            if (!_retryState.connected) {
                _retryState.connected = YES;
            } else {
                [_elementManager updateApplication];
            }
            int captureMode;
            if (![self AXInspectorEnabled]) {
                [NSThread sleepForTimeInterval:0.25];
                captureMode = 1;
            } else {
                [NSThread sleepForTimeInterval:1.0];
                captureMode = 2;
                [_elementManager updateApplication];
            }
            [[VOTSpringBoardConnection defaultConnection] setSpringBoardCaptureMode:captureMode];
            VOT2GDebugLog(@"VOT2G: observing the system-wide AX server (pid %d); capture mode %d sent, SpringBoard port %@",
                          (int)pid, captureMode, [[VOTSpringBoardConnection defaultConnection] _sbPort]);
            BOOL curtain = [[[VOTConfiguration rootConfiguration] preferenceForKey:@"ScreenCurtain"] boolValue];
            [[VOTSpringBoardConnection defaultConnection] setScreenCurtainEnabled:curtain];
            if (curtain && ![[VOTElement systemWideElement] isSystemSleeping]) {
                [[VOTOutputManager outputManager] speakSimpleString:
                    VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"screen.curtain.on", nil)];
            }
            return;
        }
    }
    VOT2GDebugLog(@"VOT2G: AX observer registration failed (pid %d, observer %p, source %p, last AXError %ld)", (int)pid,
                  _axEventObserver, source, registerResult);
    VOTSystemWideServerDied(self);
}

- (long)_registerForAXNotifications:(BOOL)registering {
    AXUIElementRef systemWide = [SCRCUIElement systemWideAXUIElement];
    AXError result = kAXErrorSuccess;
    for (unsigned int i = 0; i < sizeof(kVOTObservedNotifications) / sizeof(kVOTObservedNotifications[0]); i++) {
        if (registering) {
            result = AXObserverAddNotification(_axEventObserver, systemWide, kVOTObservedNotifications[i], self);
        } else {
            result = AXObserverRemoveNotification(_axEventObserver, systemWide, kVOTObservedNotifications[i]);
        }
    }
    return result;   /* as on the 3GS: the result of the last call only */
}

- (void)run {
    double timeout = [[NSDate distantFuture] timeIntervalSinceReferenceDate];
    CFRunLoopRef runLoop = CFRunLoopGetCurrent();
    _runLoop = runLoop;
    _vtwFlags.isRunLoopEnabled = YES;
    [self _initialize];
    do {
        void *pool = NSPushAutoreleasePool(NULL);
        CFRunLoopRunSpecific(runLoop, kCFRunLoopDefaultMode, timeout, true);
        NSPopAutoreleasePool(pool);
    } while (_vtwFlags.isRunLoopEnabled);
    VOT2GDebugLog(@"VOT2G: run loop ended; vot exits");
}

- (void)_stopRunLoop {
    VOT2GDebugLog(@"VOT2G: run loop stopping");
    _vtwFlags.isRunLoopEnabled = NO;
    if (_runLoop != NULL) {
        CFRunLoopStop(_runLoop);
    }
}

- (BOOL)_voiceOverIsConfirmed {
    return (_AXSVoiceOverTouchUsageConfirmed() || [self AXInspectorEnabled]) ? YES : NO;
}

/* Unconfirmed after 30 s: hide the panel and turn VoiceOver (and app accessibility) off, which
 * deletes launchd's trigger file and, through the notification, stops this process. */
- (void)_checkVoiceOverWasConfirmed {
    if (!_vtwFlags.voiceOverConfirmed) {
        VOT2GDebugLog(@"VOT2G: VoiceOver usage not confirmed: turning VoiceOver off");
        [[VOTSpringBoardConnection defaultConnection] showSpringBoardVOConfirmation:NO];
        _AXSVoiceOverTouchSetEnabled(0);
        _AXSApplicationAccessibilitySetEnabled(0);
    }
}

- (void)_voiceOverTouchEnabledChange {
    VOT2GDebugLog(@"VOT2G: VoiceOver enabled changed (preference now %d)", (int)[self isVoiceOverTouchPreferenceEnabled]);
    NSLog(@"*** VoiceOverTouch told to shut down");
    if ([self isVoiceOverTouchPreferenceEnabled] && (![self AXInspectorEnabled] || _AXSAXInspectorEnabled())) {
        NSLog(@"*** VO not shutting down because VO is still enabled in prefs");
        return;
    }
    [self stop];
}

- (int)_pidForLaunchLabel:(NSString *)label {
    launch_data_t request = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
    launch_data_dict_insert(request, launch_data_new_string([label UTF8String]), "GetJob");
    launch_data_t reply = launch_msg(request);
    launch_data_free(request);
    if (reply == NULL) {
        return -1;
    }
    int pid = -1;
    if (launch_data_get_type(reply) == LAUNCH_DATA_DICTIONARY) {
        launch_data_t value = launch_data_dict_lookup(reply, "PID");
        if (value != NULL && launch_data_get_type(value) == LAUNCH_DATA_INTEGER) {
            pid = (int)launch_data_get_integer(value);
        }
    }
    launch_data_free(reply);
    return pid;
}

/* Kills voiced and mediaserverd (launchd restarts them) and ends vot. */
- (void)_selfDestruct {
    kill([self _pidForLaunchLabel:@"com.apple.voiced"], SIGTERM);
    kill([self _pidForLaunchLabel:@"com.apple.mediaserverd"], SIGTERM);
    [self _stopRunLoop];
}

@end
