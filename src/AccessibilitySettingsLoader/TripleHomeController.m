#include "ASLInternal.h"

/* Triple-click Home: in SpringBoard (the system-wide server) this controller taps hardware button
 * events, swallows a triple press of Home and posts kAXSTripleHomeFiredNotification, then toggles
 * VoiceOver, White on Black, or shows the "ask" action sheet per Settings > Accessibility >
 * Triple-click Home. Presses that turn out not to be a triple click are replayed to SpringBoard.
 * Method order follows the 3GS. */

static TripleHomeController *sController = nil;
static BOOL sTripleHomeEnabled = NO;
static NSTimer *sTripleTapHomeButtonTimer = nil;
static int sMenuButtonDownCount = 0;
static int sMenuButtonUpCount = 0;
static BOOL sLockButtonDown = NO;
static NSBundle *sAXSettingsBundle = nil;

enum {
    kASLTripleClickOff = 0,
    kASLTripleClickVoiceOver = 1,
    kASLTripleClickWhiteOnBlack = 2,
    kASLTripleClickAsk = 3
};

/* GSEventType 50 is swallowed while the ask sheet is showing (3GS behaviour). */
enum { kASLSwallowedWhileAskSheetShown = 50 };

static void _accessibilityTripleHomeFired(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    switch (_AXSTripleClickOption()) {
        case kASLTripleClickVoiceOver:
            [sController _toggleVoiceOver];
            break;
        case kASLTripleClickWhiteOnBlack:
            [sController _toggleWhiteOnBlack];
            break;
        case kASLTripleClickAsk:
            [sController _toggleDisplayAskSheet];
            break;
        default:
            break;
    }
}

static Boolean _tripleHomeEventTapCallback(ASLGSEventRecord *record) {
    if (record == NULL) {
        return true;
    }
    /* true = let SpringBoard handle the event, false = consumed here */
    return [sController captureTripleHome:record] ? false : true;
}

static void _accessibilityTripleHomeStatusChange(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [sController _updateTripleHomeSettings];
}

/* Replays one Home button edge to SpringBoard, flagged so the event tap lets it through. */
static void _postHomeButtonPress(BOOL up) {
    VO2GGSEventRecord record;
    memset(&record, 0, sizeof(record));
    record.type = up ? kGSEventMenuButtonUp : kGSEventMenuButtonDown;
    record.flags = 0x1000000; /* kUIAccessibilityGSEventFlagEventFallThru */
    GSSendEvent(&record, GSGetPurpleSystemEventPort());
}

@implementation TripleHomeController

+ (void)initialize {
    if ([UIApp _accessibilityApplicationIsSystemWideServer]) {
        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, self, _accessibilityTripleHomeStatusChange, kAXSTripleHomeEnabledNotification,
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, self, _accessibilityTripleHomeStatusChange, kAXSVoiceOverTouchEnabledNotification,
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, self, _accessibilityTripleHomeStatusChange, kAXSZoomTouchEnabledNotification,
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, self, _accessibilityTripleHomeFired, kAXSTripleHomeFiredNotification,
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}

+ (id)controller {
    if (sController == nil) {
        sController = [[TripleHomeController allocWithZone:NULL] init];
        [sController _updateTripleHomeSettings];
    }
    return sController;
}

- (BOOL)captureTripleHome:(ASLGSEventRecord *)record {
    int type = record->type;
    if (_askSheet != nil) {
        if (type == kASLSwallowedWhileAskSheetShown) {
            return YES;
        }
        if (type == kGSEventMenuButtonUp || type == kGSEventLockButtonUp) {
            BOOL captured = NO;
            [sTripleTapHomeButtonTimer invalidate];
            if (record->type == kGSEventMenuButtonUp && !sLockButtonDown) {
                captured = YES;
                sMenuButtonUpCount = 0;
                sMenuButtonDownCount = 0;
            } else {
                [self _fireHomeButtons];
                if (record->type == kGSEventLockButtonUp) {
                    sLockButtonDown = NO;
                }
            }
            [self _toggleDisplayAskSheet];
            return captured;
        }
        if (type == kGSEventLockButtonDown) {
            sLockButtonDown = YES;
            return NO;
        }
        if (type == kGSEventMenuButtonDown) {
            sMenuButtonDownCount++;
            return YES;
        }
    }

    if (type == kGSEventLockButtonUp) {
        sLockButtonDown = NO;
        return NO;
    }
    if (type != kGSEventMenuButtonDown && type != kGSEventMenuButtonUp) {
        return NO;
    }

    [sTripleTapHomeButtonTimer invalidate];
    [sTripleTapHomeButtonTimer release];
    sTripleTapHomeButtonTimer = nil;

    if (record->type == kGSEventMenuButtonUp) {
        if (sMenuButtonDownCount == 0) {
            return NO;
        }
        sMenuButtonUpCount++;
    } else {
        sMenuButtonDownCount++;
    }

    if (sMenuButtonUpCount != 3) {
        /* Not (yet) a triple click: hold the presses and replay them if no third one follows. */
        sTripleTapHomeButtonTimer = [[NSTimer scheduledTimerWithTimeInterval:(NSTimeInterval)0.3f target:self
                                                                    selector:@selector(_fireHomeButtons)
                                                                    userInfo:nil repeats:NO] retain];
        return YES;
    }

    sMenuButtonDownCount = 0;
    sMenuButtonUpCount = 0;
    [sTripleTapHomeButtonTimer release];
    sTripleTapHomeButtonTimer = nil;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kAXSTripleHomeFiredNotification, NULL, NULL, true);
    return YES;
}

- (void)_fireHomeButtons {
    for (int i = 0; i < sMenuButtonUpCount; i++) {
        _postHomeButtonPress(NO);
        _postHomeButtonPress(YES);
    }
    if (sMenuButtonUpCount < sMenuButtonDownCount) {
        _postHomeButtonPress(NO);
    }
    sMenuButtonUpCount = 0;
    sMenuButtonDownCount = 0;
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    switch (buttonIndex) {
        case 0:
            [self _toggleVoiceOver];
            break;
        case 1:
            [self _toggleZoom];
            break;
        case 2:
            [self _toggleWhiteOnBlack];
            break;
        default:
            break;
    }
    _askSheet = nil;
}

- (void)_toggleDisplayAskSheet {
    if (sAXSettingsBundle == nil) {
        sAXSettingsBundle = [[NSBundle bundleWithIdentifier:@"com.apple.AccessibilitySettingsLoader"] retain];
    }
    if (_askSheet != nil) {
        [_askSheet dismissWithClickedButtonIndex:-1 animated:YES];
        _askSheet = nil;
        return;
    }

    NSString *table = @"AccessibilitySettings";
    NSString *title = [sAXSettingsBundle localizedStringForKey:@"ask.sheet.title" value:@"" table:table];
    NSString *cancel = [sAXSettingsBundle localizedStringForKey:@"ask.sheet.option.cancel" value:@"" table:table];
    NSString *voiceOver = [sAXSettingsBundle localizedStringForKey:(_AXSVoiceOverTouchEnabled() ? @"ask.sheet.option.VoiceOver.off" : @"ask.sheet.option.VoiceOver.on")
                                                              value:@"" table:table];
    NSString *zoom = [sAXSettingsBundle localizedStringForKey:(_AXSZoomTouchEnabled() ? @"ask.sheet.option.Zoom.off" : @"ask.sheet.option.Zoom.on")
                                                         value:@"" table:table];
    NSString *whiteOnBlack = [sAXSettingsBundle localizedStringForKey:(_AXSInvertColorsEnabled() ? @"ask.sheet.option.WhiteOnBlack.off" : @"ask.sheet.option.WhiteOnBlack.on")
                                                                 value:@"" table:table];
    _askSheet = [[UIActionSheet allocWithZone:NULL] initWithTitle:title delegate:self cancelButtonTitle:cancel
                                           destructiveButtonTitle:nil otherButtonTitles:voiceOver, zoom, whiteOnBlack, nil];
    [_askSheet setActionSheetStyle:0];
    if (_presentationWindow == nil) {
        _presentationWindow = [[UIWindow allocWithZone:NULL] initWithContentRect:[UIHardware fullScreenApplicationContentRect]];
        [_presentationWindow setDelegate:self];
    }
    [_presentationWindow beginDisablingInterfaceAutorotation];
    [_askSheet showInView:_presentationWindow];
    [_presentationWindow endDisablingInterfaceAutorotation];
}

- (void)_toggleWhiteOnBlack {
    _AXSInvertColorsSetEnabled(_AXSInvertColorsEnabled() ? false : true);
}

- (void)_toggleZoom {
    Boolean zoom = _AXSZoomTouchEnabled();
    if (!zoom && _AXSVoiceOverTouchEnabled()) {
        [self _toggleVoiceOver];
    }
    _AXSZoomTouchSetEnabled(zoom ? false : true);
}

- (void)_toggleVoiceOver {
    if (!_AXSVoiceOverTouchUsageConfirmed()) {
        _AXSVoiceOverTouchSetUsageConfirmed(true);
    }
    Boolean voiceOver = _AXSVoiceOverTouchEnabled();
    if (!voiceOver) {
        if (_AXSZoomTouchEnabled()) {
            _AXSZoomTouchSetToggledByVoiceOver(true);
            _AXSZoomTouchSetEnabled(false);
        }
    } else if (_AXSZoomTouchToggledByVoiceOver()) {
        _AXSZoomTouchSetEnabled(true);
        _AXSZoomTouchSetToggledByVoiceOver(false);
    }
    _AXSVoiceOverTouchSetEnabled(voiceOver ? false : true);
    _AXSApplicationAccessibilitySetEnabled(voiceOver ? false : true);
}

- (void)_updateTripleHomeSettings {
    sTripleHomeEnabled = (_AXSTripleClickOption() != kASLTripleClickOff) ? YES : NO;
    if ([UIApp respondsToSelector:@selector(_accessibilityEventTapCallback)] &&
        !_AXSVoiceOverTouchEnabled() && !_AXSZoomTouchEnabled()) {
        [UIApp _accessibilitySetEventTapCallback:(sTripleHomeEnabled ? _tripleHomeEventTapCallback : NULL)];
    }
}

- (BOOL)isTripleHomeEnabled {
    return sTripleHomeEnabled;
}

@end
