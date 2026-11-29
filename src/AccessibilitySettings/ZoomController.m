#include "ASInternal.h"

/* Kept for class parity with the 3GS. Its row is hidden from the top-level list on VOT2G until
 * ZoomTouch.bundle is ported (see AccessibilitySettingsController.m, VO2G_HIDE_ZOOM). */
@implementation ZoomController

+ (void)setZoomEnabled:(BOOL)enabled {
    _AXSZoomTouchSetEnabled(enabled);
    _AXSAccessibilityOptionSetEnabledByiTunes(kAXSZoomTouchEnabledByiTunesPreference, 0, 0);
}

- (id)zoomTouchEnabled:(PSSpecifier *)specifier {
    (void)specifier;
    return [NSNumber numberWithBool:_AXSZoomTouchEnabled() ? YES : NO];
}

- (void)setZoomTouchEnabled:(id)value specifier:(PSSpecifier *)specifier {
    BOOL enabled = [value boolValue];
    if (!enabled) {
        NSString *message = accessibilitySettingLocalizedStringForKey(@"CONFIRM_ZOT_REMOVAL", AS_TABLE_ACCESSIBILITY);
        if (![_parentController confirmDisablingWithString:message forKey:(NSString *)kAXSZoomTouchEnabledByiTunesPreference]) {
            PSSpecifier *spec = [self _zoomTouchEnabledSpecifier];
            [spec setProperty:[NSNumber numberWithBool:YES] forKey:PSValueKey];
            [self reloadSpecifier:spec];
            return;
        }
    } else {
        if (_AXSVoiceOverTouchEnabled()) {
            /* Zoom and VoiceOver are exclusive: ask before turning VoiceOver off. */
            _zoomOnSpecifier = specifier;
            UIAlertView *alert = [[UIAlertView alloc]
                     initWithTitle:accessibilitySettingLocalizedStringForKey(@"IMPORTANT", AS_TABLE_ACCESSIBILITY)
                           message:accessibilitySettingLocalizedStringForKey(@"CONFIRM_VOT_OFF", AS_TABLE_ZOOM)
                          delegate:self
                 cancelButtonTitle:accessibilitySettingLocalizedStringForKey(@"CONFIRM_VOT_USAGE", AS_TABLE_ACCESSIBILITY)
                 otherButtonTitles:accessibilitySettingLocalizedStringForKey(@"CONFIRM_ZOOM_USAGE", AS_TABLE_ACCESSIBILITY), nil];
            [alert show];
            [alert autorelease];
            return;
        }
        [_parentController disableOption:(NSString *)kAXSVoiceOverTouchEnabledPreference];
    }
    [ZoomController setZoomEnabled:enabled];
}

- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    UIAlertView *alert = (UIAlertView *)alertView;
    [alert dismissWithClickedButtonIndex:buttonIndex animated:YES];
    if ([alert firstOtherButtonIndex] == buttonIndex) {
        /* "Use Zoom": turn VoiceOver off, then Zoom on. */
        [_parentController disableOption:(NSString *)kAXSVoiceOverTouchEnabledPreference];
        [ZoomController setZoomEnabled:YES];
    } else if ([alert cancelButtonIndex] == buttonIndex) {
        /* "Use VoiceOver": put the Zoom switch back to off. */
        [_zoomOnSpecifier setProperty:[NSNumber numberWithBool:NO] forKey:PSValueKey];
        [self reloadSpecifier:_zoomOnSpecifier];
    }
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [[self loadSpecifiersFromPlistName:AS_TABLE_ZOOM target:self] retain];
    }
    return _specifiers;
}

- (PSSpecifier *)_zoomTouchEnabledSpecifier {
    for (PSSpecifier *spec in [self specifiers]) {
        if ([[spec propertyForKey:PSKeyNameKey] isEqualToString:@"ZoomTouchEnabled"]) {
            return spec;
        }
    }
    return nil;
}

@end
