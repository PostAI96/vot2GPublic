#include "PreferencesAXInternal.h"

/* The 12 safe categories of Preferences.axbundle (3GS __text 0x1570-0x22b4), in the 3GS __text order;
 * method order inside each category follows the 3GS method lists. Format and key strings were checked
 * against the thumb disassembly where Ghidra dropped arguments.
 *
 * Cost per accessibility query (for the Wi-Fi password lag question): the only category consulted on
 * every element query in Settings' lists is PSPrefTableCellAccessibility (on PSTableCell):
 * -accessibilityLabel does one -accessibilityIdentification and one -isEqualToString: before
 * deferring to super. The -specifiers categories run once per pane load, the pane -initWithFrame:
 * categories once per pane. Nothing here runs per keystroke in a text field. */

#pragma mark - FailureBarView (passcode failure count)

APPAX_DECLARE_SAFE_CATEGORY(FailureBarViewAccessibility)

@implementation FailureBarViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
}

/* Announces the new "N failed passcode attempts" text. */
- (void)setFailureCount:(int)count {
    [super setFailureCount:count];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                    [[self safeValueForKey:@"_titleLabel"] accessibilityLabel]);
}

@end

APPAX_DEFINE_SAFE_CATEGORY(FailureBarViewAccessibility, @"FailureBarView")

#pragma mark - PINView, PINKeypad (passcode entry)

APPAX_DECLARE_SAFE_CATEGORY(PINViewAccessibility)

@implementation PINViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PINViewAccessibility, @"PINView")

/* Keys of the Settings passcode keypad, 0-11: digits 1-9, the unused "*" slot (9, skipped), 0 and
 * delete. The labels are Accessibility.strings keys (3GS __const table _AX_kKeyStrs). */
static NSString *const _AX_kKeyStrs[12] = {
    @"pin.key.1", @"pin.key.2", @"pin.key.3", @"pin.key.4", @"pin.key.5", @"pin.key.6",
    @"pin.key.7", @"pin.key.8", @"pin.key.9", @"pin.key.*", @"pin.key.0", @"pin.key.backspace"
};

APPAX_DECLARE_SAFE_CATEGORY(PINKeypadAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(PINKeypadAccessibility, @"PINKeypad")

@implementation PINKeypadAccessibility (SafeCategory)

/* The 11 key elements (key 9 skipped), built once and cached as an object ivar keyed by the keypad
 * itself; traits plays-sound | keyboard-key; label = the key button's own label if non-empty, else the
 * localized pin.key.* string; frame = the key's rect plus the keypad's own accessibilityFrame origin
 * (as in TelephonyUI's dialler pad), converted view -> window -> device. The 3GS never clears the
 * cache (no -dealloc in this category); kept. */
- (id)_accessibilityInternalChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray alloc] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        for (int key = 0; key != 12; key++) {
            if (key == 9) {
                continue;
            }
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityTraits:(UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey)];
            NSString *label = accessibilityLocalizedString(_AX_kKeyStrs[key]);
            id button = [self _buttonForKeyAtIndex:key];
            if (button != nil) {
                NSString *buttonLabel = [button accessibilityLabel];
                if ([buttonLabel length] != 0) {
                    label = buttonLabel;
                }
            }
            [element setAccessibilityLabel:label];
            CGRect rect = [self _rectForKey:key];
            CGRect padFrame = [super accessibilityFrame];
            CGPoint origin = {rect.origin.x + padFrame.origin.x, rect.origin.y + padFrame.origin.y};
            id window = [self window];
            CGPoint inWindow = [self convertPoint:origin toView:nil];
            CGPoint onDevice = [window convertWindowToDevice:inWindow];
            CGRect frame = {onDevice, rect.size};
            [element setAccessibilityFrame:frame];
            [children addObject:element];
            [element release];
        }
    }
    return children;
}

@end

#pragma mark - International (language list, language change)

APPAX_DECLARE_SAFE_CATEGORY(InternationalLanguageControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(InternationalLanguageControllerAccessibility, @"InternationalLanguageController")

APPAX_DECLARE_SAFE_CATEGORY(InternationalLanguageSetupControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(InternationalLanguageSetupControllerAccessibility, @"InternationalLanguageSetupController")

@implementation InternationalLanguageSetupControllerAccessibility (SafeCategory)

/* With VoiceOver on, switching to a language VoiceOver cannot speak asks first: the languages are
 * lockdown's com.apple.mobile.iTunes AccessibilityLanguages plus zh-Hans, zh-Hant, pt-PT, nb and ms.
 * The value lockdown_copy_value returns is not released (3GS). */
- (void)commit {
    if (!_AXSVoiceOverTouchEnabled()) {
        [super commit];
        return;
    }
    id language = [self safeValueForKey:@"_languageToSet"];
    void *connection = lockdown_connect();
    id copied = (id)lockdown_copy_value(connection, (CFStringRef)@"com.apple.mobile.iTunes",
                                        (CFStringRef)@"AccessibilityLanguages");
    NSMutableArray *languages = [copied mutableCopyWithZone:NULL];
    lockdown_disconnect(connection);
    [languages addObject:@"zh-Hans"];
    [languages addObject:@"zh-Hant"];
    [languages addObject:@"pt-PT"];
    [languages addObject:@"nb"];
    [languages addObject:@"ms"];
    if (language == nil || [languages containsObject:language]) {
        [super commit];
    } else {
        id alert = [[UIAlertView allocWithZone:NULL] initWithTitle:accessibilityLocalizedString(@"important.title")
                                                           message:accessibilityLocalizedString(@"language.unsupported.message")
                                                          delegate:self
                                                 cancelButtonTitle:accessibilityLocalizedString(@"cancel.button.title")
                                                 otherButtonTitles:accessibilityLocalizedString(@"ok.button.title"), nil];
        [alert show];
        [alert release];
    }
    [languages release];
}

/* "OK" in that alert commits after all. */
- (void)alertView:(id)alertView clickedButtonAtIndex:(int)index {
    (void)alertView;
    if (index != 0) {
        [super commit];
    }
}

@end

@implementation InternationalLanguageControllerAccessibility (SafeCategory)

/* Each language row is spoken in its own language (the first of its values). */
- (id)specifiers {
    id specifiers = [super specifiers];
    for (id specifier in specifiers) {
        id values = [specifier safeValueForKey:@"values"];
        if ([values count] != 0) {
            [specifier setAccessibilityLanguage:[values objectAtIndex:0]];
        }
    }
    return specifiers;
}

@end

#pragma mark - Keyboard settings, table cells

APPAX_DECLARE_SAFE_CATEGORY(KeyboardControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(KeyboardControllerAccessibility, @"KeyboardController")

@implementation KeyboardControllerAccessibility (SafeCategory)

/* Tags the "." shortcut row (identification KeyboardPeriodShortcut) so its cell gets a spoken label. */
- (id)specifiers {
    id specifiers = [super specifiers];
    for (id specifier in specifiers) {
        if ([[specifier propertyForKey:PSKeyNameKey] isEqualToString:@"KeyboardPeriodShortcut"]) {
            [specifier accessibilitySetIdentification:@"KeyboardPeriodShortcut"];
            return specifiers;
        }
    }
    return specifiers;
}

@end

/* Installed on Preferences.framework's PSTableCell (the class name says PSPrefTableCell). */
APPAX_DECLARE_SAFE_CATEGORY(PSPrefTableCellAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(PSPrefTableCellAccessibility, @"PSTableCell")

@implementation PSPrefTableCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"KeyboardPeriodShortcut"]) {
        return accessibilityLocalizedString(@"keyboard.period.shortcut");
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - About > Regulatory, carrier reject code, legal

APPAX_DECLARE_SAFE_CATEGORY(RegulatoryPaneAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(RegulatoryPaneAccessibility, @"RegulatoryPane")

@implementation RegulatoryPaneAccessibility (SafeCategory)

/* The regulatory marks are one image: the first UIImageView among the pane's subviews (or inside its
 * first scroll view that has one) becomes an English element whose label is the image name's entry in
 * NonLocalizedStrings.strings, else the generic "Regulatory Information". VOT2G: on a mutation during
 * the enumerations the 3GS (gcc) re-read -subviews for objc_enumerationMutation; clang passes the
 * collection it is enumerating (the call raises either way). */
- (id)initWithFrame:(CGRect)frame {
    id pane = [super initWithFrame:frame];
    if (pane == nil) {
        return pane;
    }
    id target = pane;
    for (id subview in [pane subviews]) {
        if ([subview isKindOfClass:[UIScrollView class]]) {
            for (id inner in [subview subviews]) {
                if ([inner isKindOfClass:[UIImageView class]]) {
                    target = inner;
                    break;
                }
            }
        } else if ([subview isKindOfClass:[UIImageView class]]) {
            target = subview;
        }
        if (target != pane) {
            break;
        }
    }
    NSString *imageName = [[[target accessibilityIdentification] lastPathComponent] stringByDeletingPathExtension];
    id label = accessibilityNonLocalizedStringForKey(imageName);
    if ([label length] == 0) {
        label = accessibilityNonLocalizedStringForKey(@"regulatory");
    }
    [target setAccessibilityLabel:label];
    [target setIsAccessibilityElement:YES];
    [target setAccessibilityLanguage:@"en-us"];
    [target setAccessibilityTraits:[target accessibilityTraits] & ~UIAccessibilityTraitNotEnabled];
    return pane;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(PSCarrierRejectCodePaneAccessibility)

@implementation PSCarrierRejectCodePaneAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"_rejectMessage"];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PSCarrierRejectCodePaneAccessibility, @"PSCarrierRejectCodePane")

APPAX_DECLARE_SAFE_CATEGORY(LegalMessagePaneAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(LegalMessagePaneAccessibility, @"LegalMessagePane")

@implementation LegalMessagePaneAccessibility (SafeCategory)

/* The legal text (a web view) is English. */
- (id)initWithFrame:(CGRect)frame {
    id pane = [super initWithFrame:frame];
    [[[pane safeValueForKey:@"_webView"] safeValueForKey:@"_documentView"] setAccessibilityLanguage:@"en-US"];
    return pane;
}

@end

#pragma mark - Search results, device passcode

APPAX_DECLARE_SAFE_CATEGORY(SearchResultsControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(SearchResultsControllerAccessibility, @"SearchResultsController")

@implementation SearchResultsControllerAccessibility (SafeCategory)

/* A result row showing the blue check mark is "selected". */
- (void)_updateCell:(id)cell forDomain:(int)domain {
    [super _updateCell:cell forDomain:domain];
    BOOL checked = [[[[cell imageView] image] accessibilityIdentification] isEqualToString:@"UIPreferencesBlueCheck.png"];
    [cell setAccessibilityTraits:checked ? UIAccessibilityTraitSelected : 0];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(DevicePINPaneAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(DevicePINPaneAccessibility, @"DevicePINPane")

@implementation DevicePINPaneAccessibility (SafeCategory)

/* Announces the passcode policy text when it changes. */
- (void)setPINPolicyString:(NSString *)string visible:(BOOL)visible {
    [super setPINPolicyString:string visible:visible];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, string);
}

@end
