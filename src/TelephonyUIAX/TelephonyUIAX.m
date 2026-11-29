#include "TPAXInternal.h"

/* The armv6 rewrite of TelephonyUIFramework.axbundle (3GS __text 0xbb4-0x15a0): accessibility for
 * TelephonyUI.framework's lock-screen and phone views, loaded by UIAccessibilityLoader into any
 * process that has TelephonyUI.framework loaded (SpringBoard, MobilePhone, ...).
 *
 * This bundle posts NO accessibility notifications (the 3GS binary does not import
 * UIAccessibilityPostNotification). How input reaches vot instead:
 *  - "slide to unlock": TPBottomLockBar is the accessibility element (button | plays-sound, its own
 *    label/hint, and the knob's centre as activation point); the knob itself is not an element.
 *    vot's activation touch ends on the knob; with VoiceOver (or the inspector) on,
 *    -[TPLockKnobView touchesEnded:withEvent:] does not run the drag-gesture logic but sends
 *    -unlock to the knob's superview (the bar), which unlocks the phone.
 *  - passcode / dialler digits: TPPhonePad hands out 12 UIAccessibilityElements (traits plays-sound
 *    | keyboard-key, label = the key's own label or "1".."#" with the phone-context token, hint =
 *    the letters "A-B-C"..., frame = the key's rect in device coordinates). vot activates one by
 *    touching its centre, the pad's own touch handling "types" the digit, and the keyboard-key
 *    trait is what makes vot echo it. */

#pragma mark - TPLockTextView

@implementation TPLockTextViewAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPLockTextView");
}

@end

@implementation TPLockTextViewAccessibility_super
@end

@implementation TPLockTextViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"label"];
}

@end

#pragma mark - TPLockKnobView

@implementation TPLockKnobViewAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPLockKnobView");
}

@end

@implementation TPLockKnobViewAccessibility_super
@end

@implementation TPLockKnobViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* With VoiceOver or the inspector on, any touch-up on the knob unlocks (via its superview, the
 * lock bar); otherwise the normal drag handling runs. */
- (void)touchesEnded:(id)touches withEvent:(id)event {
    if (!_AXSVoiceOverTouchEnabled() && !_AXSAXInspectorEnabled()) {
        [super touchesEnded:touches withEvent:event];
    } else {
        TPAX_TRACE(@"VOT2G: TPLockKnobView touchesEnded with VoiceOver/inspector on: unlock sent to superview");
        id bar = [self safeValueForKey:@"superview"];
        [bar safeValueForKey:@"unlock"];
    }
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"bottombar.lockbar.title");
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.TelephonyUIFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - TPPhonePad

/* The 3GS __const tables _AX_kKeyStrs / _AX_kLettersStrings: label and hint of the 12 keys,
 * 1-9, *, 0, #. */
static NSString *const _AX_kKeyStrs[12] = {
    @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"*", @"0", @"#"
};
static NSString *const _AX_kLettersStrings[12] = {
    @"", @"A-B-C", @"D-E-F", @"G-H-I", @"J-K-L", @"M-N-O", @"P-Q-R-S", @"T-U-V", @"W-X-Y-Z", @"", @"+", @""
};

@implementation TPPhonePadAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPPhonePad");
}

@end

@implementation TPPhonePadAccessibility_super
@end

@implementation TPPhonePadAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityInternalChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityInternalChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityInternalChildren] count];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* The 12 key elements, built once and cached as an object ivar keyed by the pad itself. */
- (id)_accessibilityInternalChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        TPAX_TRACE(@"VOT2G: TPPhonePad building its 12 accessibility key elements");
        for (int key = 0; key != 12; key++) {
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityTraits:(UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey)];
            NSString *label = _AX_kKeyStrs[key];
            id button = [self _buttonForKeyAtIndex:key];
            if (button != nil) {
                NSString *buttonLabel = [button accessibilityLabel];
                if ([buttonLabel length] != 0) {
                    label = buttonLabel;
                }
            }
            AXAttributedString *attributedLabel = [AXAttributedString axAttributedStringWithString:label];
            [attributedLabel setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenPhoneContext];
            [element setAccessibilityLabel:attributedLabel];
            AXAttributedString *attributedHint = [AXAttributedString axAttributedStringWithString:_AX_kLettersStrings[key]];
            [attributedHint setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenPhoneContext];
            [element setAccessibilityHint:attributedHint];
            /* The key's rect (view coordinates) plus the pad's own accessibilityFrame origin, as
             * on the 3GS, then converted view -> window -> device. Size stays the key's. */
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

#pragma mark - AXTelephonyUIGlue

id _Failover = nil;

/* The bundle's NSPrincipalClass. UIAccessibilityLoader sends +accessibilityInitializeBundle; it
 * registers a glue instance as the failover target for TPPhonePad (a selector the pad lacks
 * answers zero/nil instead of raising) and installs the 7 safe categories. */
@interface AXTelephonyUIGlue : NSObject
+ (void)accessibilityInitializeBundle;
- (void)unlock;
- (int)_keyForPoint:(CGPoint)point;
- (CGRect)_rectForKey:(int)key;
@end

@implementation AXTelephonyUIGlue

- (CGRect)_rectForKey:(int)key {
    (void)key;
    return CGRectZero;
}

- (int)_keyForPoint:(CGPoint)point {
    (void)point;
    return 0;
}

- (void)unlock {
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        TPAX_TRACE(@"VOT2G: +[AXTelephonyUIGlue accessibilityInitializeBundle] in %@ (VoiceOver %d)",
                   [[NSBundle mainBundle] bundleIdentifier], (int)_AXSVoiceOverTouchEnabled());
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"TPPhonePad"];
        UIAccessibilityInstallSafeCategory(@"TPLCDTextViewAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPLockKnobViewAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPLockTextViewAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPBottomLockBarAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPPhonePadAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPPushButtonAccessibility");
        UIAccessibilityInstallSafeCategory(@"TPCallWaitingButtonAccessibility");
        TPAX_TRACE(@"VOT2G: bundle initialised: failover %p, 7 safe categories installed", _Failover);
    }
}

@end

#pragma mark - TPBottomLockBar

@implementation TPBottomLockBarAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPBottomLockBar");
}

@end

@implementation TPBottomLockBarAccessibility_super
@end

@implementation TPBottomLockBarAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton | UIAccessibilityTraitPlaysSound;
}

/* Activating the bar touches the knob's centre. */
- (CGPoint)accessibilityCenterPoint {
    id knob = [self safeValueForKey:@"_knobView"];
    return [knob accessibilityCenterPoint];
}

- (NSString *)accessibilityHint {
    NSString *label = [self accessibilityLabel];
    NSString *title = accessibilityLocalizedString(@"bottombar.lockbar.title");
    if ([label isEqualToString:title]) {
        return accessibilityLocalizedString(@"bottombar.lockbar.hint");
    }
    return nil;
}

/* "slide to unlock", "slide to sync" while syncing, or the emergency-call title when the bar sits
 * in SpringBoard's away view with its activation (passcode) view up. */
- (NSString *)accessibilityLabel {
    NSString *label = [self accessibilityUserDefinedLabel];
    if (label != nil) {
        return label;
    }
    id superview = [self safeValueForKey:@"superview"];
    Class awayView = NSClassFromString(@"SBAwayView");
    NSString *key;
    if ([superview isKindOfClass:awayView] && [superview safeValueForKey:@"_activationView"] != nil) {
        key = @"emergencyCallButton.title";
    } else {
        id awayController = NSClassFromString(@"SBAwayController");
        id controller = [awayController safeValueForKey:@"sharedAwayController"];
        id syncing = [controller safeValueForKey:@"isSyncing"];
        key = [syncing boolValue] ? @"bottombar.lockbar.sync.title" : @"bottombar.lockbar.title";
    }
    return accessibilityLocalizedString(key);
}

@end

#pragma mark - TPLCDTextView

@implementation TPLCDTextViewAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPLCDTextView");
}

@end

@implementation TPLCDTextViewAccessibility_super
@end

@implementation TPLCDTextViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitStaticText;
}

- (BOOL)isAccessibilityElement {
    return [[self accessibilityLabel] length] != 0;
}

/* The view's accessibility origin plus the text's own rect origin, sized to the text. */
- (CGRect)accessibilityFrame {
    CGRect viewFrame = [super accessibilityFrame];
    CGRect textRect = [[self safeValueForKey:@"textRect"] rectValue];
    CGFloat x = textRect.origin.x + viewFrame.origin.x;
    CGFloat y = textRect.origin.y + viewFrame.origin.y;
    CGSize size = [[self safeValueForKey:@"sizeToFit"] sizeValue];
    CGRect frame = {{x, y}, size};
    return frame;
}

- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    if ([label length] == 0) {
        label = [self safeValueForKey:@"text"];
    }
    return label;
}

@end

#pragma mark - TPPushButton

@implementation TPPushButtonAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPPushButton");
}

@end

@implementation TPPushButtonAccessibility_super
@end

@implementation TPPushButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    if (identification != nil) {
        if ([identification isEqualToString:@"emergencyCallButton"]) {
            return accessibilityLocalizedString(@"emergencyCallButton.title");
        }
        if ([identification isEqualToString:@"emergencyCancelButton"]) {
            return accessibilityLocalizedString(@"emergencyCancelButton.title");
        }
    }
    NSString *plusTitle = [self safeValueForKey:@"_plusSeparatedTitle"];
    if ([plusTitle length] == 0) {
        return [super accessibilityLabel];
    }
    return [NSString stringWithFormat:@"%@ + %@", [super accessibilityLabel], plusTitle];
}

@end

#pragma mark - TPCallWaitingButton

@implementation TPCallWaitingButtonAccessibility

+ (void)_initializeSafeCategory {
    TPAX_INSTALL_ON(@"TPCallWaitingButton");
}

@end

@implementation TPCallWaitingButtonAccessibility_super
@end

@implementation TPCallWaitingButtonAccessibility (SafeCategory)

/* A call-waiting button wrapping an inner button defers to that button. */
- (BOOL)isAccessibilityElement {
    if ([self safeValueForKey:@"_innerButton"] != nil) {
        return NO;
    }
    return [super isAccessibilityElement];
}

@end
