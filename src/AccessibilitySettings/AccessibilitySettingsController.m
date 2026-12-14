#include "ASInternal.h"

/* VOT2G deviation: ZoomTouch.bundle is deferred (analysis/phase3_porting_plan.md), so the Zoom row
 * is removed from the top-level Accessibility list unless this is built with -DVO2G_HIDE_ZOOM=0,
 * which the opt-in Zoom build does (bootstrap.sh --zoom yes; docs/zoom-313.md).
 * ZoomController itself is still compiled so the class set matches the 3GS. */
#ifndef VO2G_HIDE_ZOOM
#define VO2G_HIDE_ZOOM 1
#endif

#if !VO2G_HIDE_ZOOM
/* Built with the Zoom row (bootstrap.sh --zoom yes, scripts/vot2g/build_zoom.sh): scripts/vot2g/payload.py
 * --zoom yes looks for this string. The default build (row hidden) has no such string and is unchanged. */
__attribute__((used)) static const char vo2g_zoom_row_marker[] = "VOT2G Zoom row: shown";
#endif

static void _accessibilityiTunesSettings(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)name;
    (void)object;
    (void)userInfo;
    [(id)observer performSelector:@selector(handleReloadSpecifiers) withObject:nil afterDelay:0.5];
}

#if VO2G_HIDE_ZOOM
static BOOL as_is_zoom_specifier(PSSpecifier *spec) {
    return (spec->detailControllerClass == [ZoomController class] ||
            spec->getter == @selector(zoomTouchEnabled:)) ? YES : NO;
}

/* Copies the list without the Zoom row(s); a group header that only held Zoom goes too. */
static NSArray *as_specifiers_without_zoom(NSArray *specifiers) {
    NSMutableArray *out = [NSMutableArray array];
    NSUInteger groupIndex = NSNotFound;
    BOOL groupLostRow = NO;
    BOOL groupKeptRow = NO;
    NSUInteger count = [specifiers count];

    for (NSUInteger i = 0; i <= count; i++) {
        PSSpecifier *spec = (i < count) ? [specifiers objectAtIndex:i] : nil;
        if (spec == nil || spec->cellType == PSGroupCell) {
            if (groupIndex != NSNotFound && groupLostRow && !groupKeptRow) {
                [out removeObjectAtIndex:groupIndex];
            }
            if (spec == nil) {
                break;
            }
            groupIndex = [out count];
            groupLostRow = NO;
            groupKeptRow = NO;
            [out addObject:spec];
        } else if (as_is_zoom_specifier(spec)) {
            groupLostRow = YES;
        } else {
            [out addObject:spec];
            groupKeptRow = YES;
        }
    }
    return out;
}
#endif

@implementation AccessibilitySettingsController

- (id)AXInspectorEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithBool:_AXSAXInspectorEnabled() ? YES : NO];
}

- (void)setAXInspectorEnabled:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    BOOL enabled = [value boolValue];
    _AXSApplicationAccessibilitySetEnabled(enabled);
    if (enabled) {
        [self performSelector:@selector(_enableAXInspector) withObject:nil afterDelay:0.5];
    } else {
        _AXSAXInspectorSetEnabled(enabled);
    }
}

- (void)_enableAXInspector {
    _AXSAXInspectorSetEnabled(1);
}

- (id)tripleClickStatus:(PSSpecifier *)specifier {
    (void)specifier;
    NSString *key;
    switch (_AXSTripleClickOption()) {
    case 0:
        key = @"TRIPLE_CLICK_OFF";
        break;
    case 1:
        key = @"TRIPLE_CLICK_VOICEOVER_SHORT";
        break;
    case 2:
        key = @"TRIPLE_CLICK_WHITEONBLACK_SHORT";
        break;
    case 3:
        key = @"TRIPLE_CLICK_ASK";
        break;
    default:
        return nil;
    }
    return accessibilitySettingLocalizedStringForKey(key, AS_TABLE_TRIPLECLICK);
}

- (id)voiceOverTouchEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return accessibilitySettingLocalizedStringForKey(_AXSVoiceOverTouchEnabled() ? @"ON" : @"OFF", AS_TABLE_ACCESSIBILITY);
}

- (id)zoomTouchEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return accessibilitySettingLocalizedStringForKey(_AXSZoomTouchEnabled() ? @"ON" : @"OFF", AS_TABLE_ACCESSIBILITY);
}

- (void)accessibilitySetPreference:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [[specifier properties] objectForKey:PSKeyNameKey];
    BOOL enabled = [value boolValue];
    if ([key isEqualToString:(NSString *)kAXSInvertColorsEnabledPreference]) {
        [self _handleInvertColorsEnabled:enabled];
    } else if ([key isEqualToString:(NSString *)kAXSSpeakCorrectionsEnabledPreference]) {
        [self _handleSpeakCorrectionsEnabled:enabled];
    } else if ([key isEqualToString:(NSString *)kAXSMonoAudioEnabledPreference]) {
        [self _handleMonoAudioEnabled:enabled];
    }
}

- (id)accessibilityPreferenceForSpecifier:(PSSpecifier *)specifier {
    NSString *key = [[specifier properties] objectForKey:PSKeyNameKey];
    Boolean enabled;
    if ([key isEqualToString:(NSString *)kAXSInvertColorsEnabledPreference]) {
        enabled = _AXSInvertColorsEnabled();
    } else if ([key isEqualToString:(NSString *)kAXSSpeakCorrectionsEnabledPreference]) {
        enabled = _AXSSpeakCorrectionsEnabled();
    } else if ([key isEqualToString:(NSString *)kAXSMonoAudioEnabledPreference]) {
        enabled = _AXSMonoAudioEnabled();
    } else {
        /* 3GS returns the (NO) result of the last comparison here, i.e. nil. */
        return nil;
    }
    return [NSNumber numberWithBool:enabled ? YES : NO];
}

- (void)_handleMonoAudioEnabled:(BOOL)enabled {
    _AXSMonoAudioSetEnabled(enabled);
}

- (void)_handleSpeakCorrectionsEnabled:(BOOL)enabled {
    _AXSSpeakCorrectionsSetEnabled(enabled);
}

- (void)_handleInvertColorsEnabled:(BOOL)enabled {
    if (!enabled) {
        NSString *message = accessibilitySettingLocalizedStringForKey(@"CONFIRM_INVERT_COLORS_REMOVAL", AS_TABLE_ACCESSIBILITY);
        if (![self confirmDisablingWithString:message forKey:(NSString *)kAXSInvertColorsEnabledByiTunesPreference]) {
            return;
        }
    }
    _AXSInvertColorsSetEnabled(enabled);
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSInvertColorsEnabledByiTunesPreference, 0, 0);
}

- (void)disableOption:(NSString *)preferenceKey {
    if ([preferenceKey isEqualToString:(NSString *)kAXSZoomTouchEnabledPreference]) {
        [ZoomController setZoomEnabled:NO];
    } else if ([preferenceKey isEqualToString:(NSString *)kAXSVoiceOverTouchEnabledPreference]) {
        [VoiceOverController setVoiceOverEnabled:NO];
    }
}

- (BOOL)confirmDisablingWithString:(NSString *)message forKey:(NSString *)iTunesKey {
    Boolean setByITunes = _AXSAccessibilityOptionEnabledByiTunes((CFStringRef)iTunesKey);
    _didConfirmDisabling = YES;
    if (setByITunes) {
        /* Option was turned on from iTunes: ask first. -setRunsModal: makes -show block until
         * -alertView:clickedButtonAtIndex: has recorded the answer in _didConfirmDisabling. */
        _didConfirmDisabling = NO;
        UIAlertView *alert = [[UIAlertView alloc]
                 initWithTitle:accessibilitySettingLocalizedStringForKey(@"IMPORTANT", AS_TABLE_ACCESSIBILITY)
                       message:message
                      delegate:self
             cancelButtonTitle:accessibilitySettingLocalizedStringForKey(@"CANCEL", AS_TABLE_ACCESSIBILITY)
             otherButtonTitles:accessibilitySettingLocalizedStringForKey(@"OK", AS_TABLE_ACCESSIBILITY), nil];
        [alert setRunsModal:YES];
        [alert show];
        [alert release];
    }
    return _didConfirmDisabling;
}

- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    UIAlertView *alert = (UIAlertView *)alertView;
    if ([alert firstOtherButtonIndex] == buttonIndex) {
        _didConfirmDisabling = YES;
    }
    [alert dismissWithClickedButtonIndex:buttonIndex animated:YES];
}

- (PSSpecifier *)specifierForKey:(NSString *)key {
    for (PSSpecifier *spec in _specifiers) {
        if ([[[spec properties] objectForKey:PSKeyNameKey] isEqualToString:key]) {
            return spec;
        }
    }
    return nil;
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        NSArray *loaded = [self loadSpecifiersFromPlistName:AS_TABLE_ACCESSIBILITY target:self];
#if VO2G_HIDE_ZOOM
        loaded = as_specifiers_without_zoom(loaded);
#endif
        _specifiers = [loaded retain];
    }
    return _specifiers;
}

- (void)handleReloadSpecifiers {
    [self reloadSpecifiers];
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), self);
    [super dealloc];
}

- (id)initForContentSize:(CGSize)size {
    self = [super initForContentSize:size];
    if (self != nil) {
        CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center, self, _accessibilityiTunesSettings, kAXSiTunesAccessibilityStatusChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, self, _accessibilityiTunesSettings, kAXSVoiceOverTouchEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, self, _accessibilityiTunesSettings, kAXSZoomTouchEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, self, _accessibilityiTunesSettings, kAXSInvertColorsEnabledNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

@end

NSString *accessibilitySettingLocalizedStringForKey(NSString *key, NSString *table) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.AccessibilitySettings"];
    }
    return [axBundle localizedStringForKey:key value:key table:table];
}
