#include "ASInternal.h"

static void _voiceOverTouchEnabledChange(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)name;
    (void)object;
    (void)userInfo;
    [(id)observer _voiceOverTouchEnabledChange];
}

@implementation VoiceOverController

+ (void)setVoiceOverEnabled:(BOOL)enabled {
    if (enabled && [UIApplication isRunningInStoreDemoMode]) {
        _AXSVoiceOverTouchSetUsageConfirmed(0);
    }
    _AXSApplicationAccessibilitySetEnabled(enabled);
    _AXSVoiceOverTouchSetEnabled(enabled);
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSVoiceOverTouchEnabledByiTunesPreference, 0, 0);
}

- (id)hintsEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithBool:_AXSVoiceOverTouchHintsEnabled() ? YES : NO];
}

- (void)setHintsEnabled:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    _AXSVoiceOverTouchSetHintsEnabled([value boolValue]);
}

- (id)speakingRate:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithFloat:_AXSVoiceOverTouchSpeakingRate()];
}

- (void)setSpeakingRate:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    _AXSVoiceOverTouchSetSpeakingRate([value floatValue]);
}

- (id)voiceOverTouchEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithBool:_AXSVoiceOverTouchEnabled() ? YES : NO];
}

/* Typing feedback is 0..3; anything else is stored as 2, as on the 3GS. */
- (void)setTypingFeedback:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    NSInteger mode = [value integerValue];
    if (mode != 1 && mode != 3 && mode != 0) {
        mode = 2;
    }
    _AXSVoiceOverTouchSetTypingFeedback((int32_t)mode);
}

- (id)typingFeedback:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithInteger:_AXSVoiceOverTouchTypingFeedback()];
}

- (void)startGestureHelp:(PSSpecifier *)specifier {
    (void)specifier;
    if (_gestureHelpView == nil) {
        _gestureHelpView = [[VoiceOverGestureHelpView allocWithZone:NULL] init];
    }
    [_gestureHelpView show];
}

- (void)setVoiceOverTouchEnabled:(id)value specifier:(PSSpecifier *)specifier {
    BOOL enabled = [value boolValue];
    if (!enabled) {
        NSString *message = accessibilitySettingLocalizedStringForKey(@"CONFIRM_VOT_REMOVAL", AS_TABLE_ACCESSIBILITY);
        if (![_parentController confirmDisablingWithString:message forKey:(NSString *)kAXSVoiceOverTouchEnabledByiTunesPreference]) {
            PSSpecifier *spec = [self _specifierForKey:@"VoiceOverTouchEnabled"];
            [spec setProperty:[NSNumber numberWithBool:YES] forKey:PSValueKey];
            [self reloadSpecifier:spec];
            return;
        }
        [VoiceOverController setVoiceOverEnabled:NO];
        return;
    }

    if (_AXSZoomTouchEnabled()) {
        /* VoiceOver and Zoom are exclusive: ask before turning Zoom off. */
        _voiceOverOnSpecifier = specifier;
        NSString *message = accessibilitySettingLocalizedStringForKey(
            GSSystemHasTelephonyCapability() ? @"VOT_CONFIRM_ON_WITH_ZOOM_IPHONE" : @"VOT_CONFIRM_ON_WITH_ZOOM_IPOD",
            AS_TABLE_VOICEOVER);
        UIAlertView *alert = [[UIAlertView alloc]
                 initWithTitle:accessibilitySettingLocalizedStringForKey(@"IMPORTANT", AS_TABLE_ACCESSIBILITY)
                       message:message
                      delegate:self
             cancelButtonTitle:accessibilitySettingLocalizedStringForKey(@"CONFIRM_ZOOM_USAGE", AS_TABLE_ACCESSIBILITY)
             otherButtonTitles:accessibilitySettingLocalizedStringForKey(@"CONFIRM_VOT_USAGE", AS_TABLE_ACCESSIBILITY), nil];
        [alert show];
        [alert autorelease];
        return;
    }
    [VoiceOverController setVoiceOverEnabled:YES];
}

- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    UIAlertView *alert = (UIAlertView *)alertView;
    [alert dismissWithClickedButtonIndex:buttonIndex animated:YES];
    if ([alert firstOtherButtonIndex] == buttonIndex) {
        /* "Use VoiceOver": turn Zoom off, then VoiceOver on. */
        [_parentController disableOption:(NSString *)kAXSZoomTouchEnabledPreference];
        [VoiceOverController setVoiceOverEnabled:YES];
    } else if ([alert cancelButtonIndex] == buttonIndex) {
        /* "Use Zoom": put the VoiceOver switch back to off. */
        [_voiceOverOnSpecifier setProperty:[NSNumber numberWithBool:NO] forKey:PSValueKey];
        [self reloadSpecifier:_voiceOverOnSpecifier];
    }
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [[self loadSpecifiersFromPlistName:AS_TABLE_VOICEOVER target:self] retain];
    }
    return _specifiers;
}

/* The "Practice VoiceOver Gestures" button is only enabled while VoiceOver is on. */
- (void)reloadSpecifier:(PSSpecifier *)specifier {
    [super reloadSpecifier:specifier];
    if ([[specifier propertyForKey:PSKeyNameKey] isEqualToString:@"VoiceOverTouchGestureHelpEnabled"]) {
        [self setButtonCellStatus:_AXSVoiceOverTouchEnabled() ? YES : NO forSpecifier:specifier];
    }
}

- (void)reload {
    [super reload];
    [self reloadSpecifier:[self _specifierForKey:@"VoiceOverTouchGestureHelpEnabled"]];
}

- (void)_voiceOverTouchEnabledChange {
    [self reloadSpecifier:[self _specifierForKey:@"VoiceOverTouchEnabled"]];
    [self reloadSpecifier:[self _specifierForKey:@"VoiceOverTouchGestureHelpEnabled"]];
}

- (PSSpecifier *)_specifierForKey:(NSString *)key {
    for (PSSpecifier *spec in [self specifiers]) {
        if ([[spec propertyForKey:PSKeyNameKey] isEqualToString:key]) {
            return spec;
        }
    }
    return nil;
}

- (void)dealloc {
    [_gestureHelpView release];
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), self);
    [super dealloc];
}

- (id)initForContentSize:(CGSize)size {
    self = [super initForContentSize:size];
    if (self != nil) {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), self, _voiceOverTouchEnabledChange,
                                        kAXSVoiceOverTouchEnabledNotification, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        [self reloadSpecifier:[self _specifierForKey:@"VoiceOverTouchGestureHelpEnabled"]];
    }
    return self;
}

@end
