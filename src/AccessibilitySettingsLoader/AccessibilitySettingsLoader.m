#include "ASLInternal.h"

/* Principal class of AccessibilitySettingsLoader.bundle. UIKit messages it after loading the
 * bundle; it applies accessibility options that iTunes set through lockdownd (VoiceOver, Zoom,
 * White on Black, Mono Audio, Speak Auto-text) and owns the triple-click Home controller.
 * Method order follows the 3GS. */

static BOOL sListeningForNotifications = NO;
static BOOL sVoiceOverOriginallySetByiTunes = NO;
static BOOL sZoomOriginallySetByiTunes = NO;
static BOOL sInvertOriginallySetByiTunes = NO;
static BOOL sMonoAudioOriginallySetByiTunes = NO;
static BOOL sSpeakAutofillOriginallySetByiTunes = NO;

static void _accessibilityiTunesSettings(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [AccessibilitySettingsLoader checkAccessibilityOptions];
}

static void _logLibAccessibilityMissing(void) {
    NSLog(@"******* AX Error: libAccessibility not present");
}

@implementation AccessibilitySettingsLoader

+ (void)_update {
    NSAutoreleasePool *pool = [[NSAutoreleasePool allocWithZone:NULL] init];
    [self _updateAccessibilitySpeakCorrections];
    [pool release];
}

+ (void)_updateITunesSettings {
    NSAutoreleasePool *pool = [[NSAutoreleasePool allocWithZone:NULL] init];
    [pool release];
}

+ (void)updateITunesSettings {
    ASLDebugLog(@"+updateITunesSettings");
    [NSThread detachNewThreadSelector:@selector(_updateITunesSettings) toTarget:self withObject:nil];
}

+ (void)update {
    ASLDebugLog(@"+update");
    [NSThread detachNewThreadSelector:@selector(_update) toTarget:self withObject:nil];
}

+ (void)initialize {
    sVoiceOverOriginallySetByiTunes = _AXSAccessibilityOptionEnabledByiTunes(kAXSVoiceOverTouchEnabledByiTunesPreference);
    sZoomOriginallySetByiTunes = _AXSAccessibilityOptionEnabledByiTunes(kAXSZoomTouchEnabledByiTunesPreference);
    sInvertOriginallySetByiTunes = _AXSAccessibilityOptionEnabledByiTunes(kAXSInvertColorsEnabledByiTunesPreference);
    sMonoAudioOriginallySetByiTunes = _AXSAccessibilityOptionEnabledByiTunes(kAXSMonoAudioEnabledByiTunesPreference);
    sSpeakAutofillOriginallySetByiTunes = _AXSAccessibilityOptionEnabledByiTunes(kAXSSpeakAutoCorrectionsEnabledByiTunesPreference);
    [self _registerForNotifications];
    [TripleHomeController controller];
    if (ASLDebugEnabled()) {
        ASLDebugLog(@"+initialize done (system-wide server %d, triple-click %d)",
                    [UIApp _accessibilityApplicationIsSystemWideServer] ? 1 : 0,
                    [[TripleHomeController controller] isTripleHomeEnabled] ? 1 : 0);
    }
}

+ (void)_registerForNotifications {
    if (!sListeningForNotifications && [UIApp _accessibilityApplicationIsSystemWideServer]) {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), self, _accessibilityiTunesSettings,
                                        kAXSiTunesAccessibilityStatusChangedNotification, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    sListeningForNotifications = YES;
}

+ (void)_checkAccessibilityOptionsSetByiTunes {
    [self _checkVoiceOverTouchSetByiTunes];
    [self _checkZoomTouchSetByiTunes];
    [self _checkInvertColorsSetByiTunes];
    [self _checkMonoAudioSetByiTunes];
    [self _checkSpeakAutofillSetByiTunes];
}

+ (void)checkAccessibilityOptions {
    ASLDebugLog(@"+checkAccessibilityOptions");
    NSAutoreleasePool *pool = [[NSAutoreleasePool allocWithZone:NULL] init];
    [NSThread detachNewThreadSelector:@selector(_checkAccessibilityOptionsSetByiTunes) toTarget:self withObject:nil];
    [pool release];
}

+ (void)_checkSpeakAutofillSetByiTunes {
    if (&_AXSSpeakCorrectionsEnabled == NULL) {
        _logLibAccessibilityMissing();
        return;
    }
    BOOL current = _AXSSpeakCorrectionsEnabled() ? YES : NO;
    BOOL wasSet = NO;
    BOOL fromITunes = [self _lockdownOptionEnabled:kAXSSpeakAutoCorrectionsEnabledByiTunesPreference wasSet:&wasSet];
    if (!wasSet) {
        return;
    }
    if (fromITunes && !current) {
        _AXSSpeakCorrectionsSetEnabled(true);
    } else if (!fromITunes && current) {
        _AXSSpeakCorrectionsSetEnabled(false);
    }
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSSpeakAutoCorrectionsEnabledByiTunesPreference, fromITunes, false);
    sSpeakAutofillOriginallySetByiTunes = fromITunes;
}

+ (void)_checkMonoAudioSetByiTunes {
    if (&_AXSMonoAudioEnabled == NULL) {
        _logLibAccessibilityMissing();
        return;
    }
    BOOL current = _AXSMonoAudioEnabled() ? YES : NO;
    BOOL wasSet = NO;
    BOOL fromITunes = [self _lockdownOptionEnabled:kAXSMonoAudioEnabledByiTunesPreference wasSet:&wasSet];
    if (!wasSet) {
        return;
    }
    if (fromITunes && !current) {
        _AXSMonoAudioSetEnabled(true);
    } else if (!fromITunes && current) {
        _AXSMonoAudioSetEnabled(false);
    }
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSMonoAudioEnabledByiTunesPreference, fromITunes, false);
    sMonoAudioOriginallySetByiTunes = fromITunes;
}

+ (void)_checkInvertColorsSetByiTunes {
    BOOL wasSet = NO;
    BOOL fromITunes = [self _lockdownOptionEnabled:kAXSInvertColorsEnabledByiTunesPreference wasSet:&wasSet];
    if (!wasSet) {
        return;
    }
    mach_port_t port = SBSSpringBoardServerPort();
    Boolean inverted = false;
    SBGetDisplayColorsInverted(port, &inverted);
    if (fromITunes && !inverted) {
        SBSetDisplayColorsInverted(port, true);
    } else if (!fromITunes && inverted) {
        SBSetDisplayColorsInverted(port, false);
    }
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSInvertColorsEnabledByiTunesPreference, fromITunes, false);
    sInvertOriginallySetByiTunes = fromITunes;
}

+ (void)_checkZoomTouchSetByiTunes {
    if (&_AXSZoomTouchEnabled == NULL) {
        _logLibAccessibilityMissing();
        return;
    }
    BOOL current = _AXSZoomTouchEnabled() ? YES : NO;
    BOOL wasSet = NO;
    BOOL fromITunes = [self _lockdownOptionEnabled:kAXSZoomTouchEnabledByiTunesPreference wasSet:&wasSet];
    if (!wasSet) {
        return;
    }
    if (fromITunes && !current) {
        /* Zoom and VoiceOver are mutually exclusive. */
        if (_AXSVoiceOverTouchEnabled()) {
            [self _setVoiceOverTouchSettings:NO];
        }
        _AXSZoomTouchSetEnabled(true);
    } else if (!fromITunes && current) {
        _AXSZoomTouchSetEnabled(false);
    }
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSZoomTouchEnabledByiTunesPreference, fromITunes, false);
    sZoomOriginallySetByiTunes = fromITunes;
}

+ (void)_checkVoiceOverTouchSetByiTunes {
    if (&_AXSVoiceOverTouchEnabled == NULL) {
        _logLibAccessibilityMissing();
        return;
    }
    BOOL current = _AXSVoiceOverTouchEnabled() ? YES : NO;
    BOOL wasSet = NO;
    BOOL fromITunes = [self _lockdownOptionEnabled:kAXSVoiceOverTouchEnabledByiTunesPreference wasSet:&wasSet];
    if (!wasSet) {
        return;
    }
    if (fromITunes && !current) {
        if (_AXSZoomTouchEnabled()) {
            _AXSZoomTouchSetEnabled(false);
        }
        [self _setVoiceOverTouchSettings:YES];
    } else if (!fromITunes && current) {
        [self _setVoiceOverTouchSettings:NO];
    }
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSVoiceOverTouchEnabledByiTunesPreference, fromITunes, false);
    sVoiceOverOriginallySetByiTunes = fromITunes;
}

+ (void)_setVoiceOverTouchSettings:(unsigned char)enabled {
    _AXSApplicationAccessibilitySetEnabled(enabled);
    _AXSVoiceOverTouchSetUsageConfirmed(enabled);
    _AXSVoiceOverTouchSetEnabled(enabled);
}

+ (void)_updateAccessibilitySpeakCorrections {
    [SpeakCorrections updateStatus];
}

+ (BOOL)_lockdownOptionEnabled:(CFStringRef)option wasSet:(BOOL *)wasSet {
    LockdownConnectionRef connection = lockdown_connect();
    if (connection == NULL) {
        return NO;
    }
    BOOL enabled = NO;
    CFTypeRef value = lockdown_copy_value(connection, kAXSAccessibilityPreferenceDomain, option);
    if (value == NULL) {
        *wasSet = NO;
    } else {
        if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
            enabled = CFBooleanGetValue((CFBooleanRef)value) ? YES : NO;
            *wasSet = YES;
        } else {
            *wasSet = NO;
        }
        CFRelease(value);
    }
    lockdown_disconnect(connection);
    return enabled;
}

@end
