#include "UIKAXInternal.h"

/* Controls family of UIKit.axbundle (Milestone 5 core): safe categories on UIControl, UIButton,
 * UIPushButton (two: UIKitPushButtonAccessibility and UIPushButtonAccessibility), _UILabeledPushButton,
 * UISwitch, _UISwitchSlider, UISlider, UISegment, UISegmentedControl, UIPageControl and UIProgressView,
 * plus the plain category NSObject (UISliderAccessibility). Reconstructed from the 3GS decompile and
 * checked against the disassembly (CFStrings, float arithmetic, comparisons, message order).
 * Method order in each category follows the 3GS method lists. */

@interface UISearchBar : UIView
@end
@interface UISearchDisplayController : NSObject
@end

extern id UIImageGetTableNextButton(void);

@interface NSObject (UIKAXControlsSelectors)
/* UIAccessibility (NSObject (NSObjectAccessibility)): user-set attribute values, nil when unset. */
- (id)isAccessibilityUserDefinedElement;
- (id)accessibilityUserDefinedTraits;
- (id)accessibilityUserDefinedLabel;
- (id)accessibilityUserDefinedValue;
/* UIKit 3.1.3 */
- (id)titleForState:(NSUInteger)state;
- (id)imageForState:(NSUInteger)state;
- (id)backgroundImageForState:(NSUInteger)state;
- (NSInteger)selectedSegmentIndex;
- (void)setEnabled:(BOOL)enabled;
- (void)setCurrentPage:(int)page;
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event;
@end

/* ---- UIControl ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIControlAccessibility, @"UIControl")

@implementation UIControlAccessibility (SafeCategory)

/* User-set traits win; otherwise the inherited traits plus not-enabled (user interaction off or
 * control disabled) and selected. The 3GS also reads isHighlighted and ignores it. */
- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] != nil) {
        return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if (![[self safeValueForKey:@"isUserInteractionEnabled"] boolValue]) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    (void)[[self safeValueForKey:@"isHighlighted"] boolValue];
    UIAccessibilityTraits notEnabled = [[self safeValueForKey:@"isEnabled"] boolValue] ? 0 : UIAccessibilityTraitNotEnabled;
    UIAccessibilityTraits selected = [[self safeValueForKey:@"isSelected"] boolValue] ? UIAccessibilityTraitSelected : 0;
    return notEnabled | traits | selected;
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] == nil) {
        return NO;
    }
    return [[self isAccessibilityUserDefinedElement] boolValue];
}

- (BOOL)_accessibilityIgnoresMouseEvents {
    return NO;
}

@end

/* ---- UIButton ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIKitButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIKitButtonAccessibility, @"UIButton")

@implementation UIKitButtonAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] != nil) {
        return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

/* A button is an element unless it is a table cell's disclosure button, has a zero-size frame, is
 * hidden or fully transparent. */
- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] != nil) {
        return [[self isAccessibilityUserDefinedElement] boolValue];
    }
    if ([[self accessibilityIdentification] isEqualToString:@"UITableCellViewDisclosure"]) {
        return NO;
    }
    CGRect frame = [self accessibilityFrame];
    if (frame.size.width != CGSizeZero.width || CGSizeZero.height != frame.size.height) {
        if ([[self safeValueForKey:@"hidden"] boolValue]) {
            return NO;
        }
        return ([[self safeValueForKey:@"alpha"] floatValue] > 0.0f) ? YES : NO;
    }
    return NO;
}

/* Current title; the table disclosure image or identification gives "disclosure button"; else
 * the name of the button's image (identification up to ".png", at most 20 characters), with the
 * ForgotPasswordButton image read as "help button". */
- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    NSString *label = [self safeValueForKey:@"currentTitle"];
    if ([label length] == 0) {
        id image = [self safeValueForKey:@"currentImage"];
        if (UIImageGetTableNextButton() == image) {
            label = accessibilityLocalizedString(@"disclosure.button.text");
        }
    }
    if ([label length] == 0) {
        label = [(id)self titleForState:0];
    }
    if ([label length] == 0 && [[self accessibilityIdentification] isEqualToString:@"UITableCellViewDisclosure"]) {
        return accessibilityLocalizedString(@"disclosure.button.text");
    }
    if ([label length] != 0) {
        return label;
    }
    id image = [(id)self imageForState:0];
    if (image == nil) {
        image = [(id)self backgroundImageForState:0];
    }
    NSString *name = [image accessibilityIdentification];
    if (name == nil) {
        return label;
    }
    if ([name rangeOfString:@"ForgotPasswordButton"].location != NSNotFound) {
        return accessibilityLocalizedString(@"help.button");
    }
    NSRange png = [name rangeOfString:@".png"];
    if (png.location == NSNotFound) {
        return name;
    }
    name = [name substringToIndex:png.location];
    if ([name length] > 20) {
        name = [name substringToIndex:20];
    }
    return name;
}

@end

/* ---- UIPushButton (two safe categories target it; this one is installed first) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIKitPushButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIKitPushButtonAccessibility, @"UIPushButton")

@implementation UIKitPushButtonAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UIPushButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPushButtonAccessibility, @"UIPushButton")

@implementation UIPushButtonAccessibility (SafeCategory)

/* Button; not enabled when disabled or in state 2; selected when selected or in state 1 or 4. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    int state = [[self safeValueForKey:@"state"] intValue];
    if (![[self safeValueForKey:@"isEnabled"] boolValue] || state == 2) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    if ([[self safeValueForKey:@"isSelected"] boolValue] || state == 1 || state == 4) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    if (label == nil) {
        if ([[self accessibilityIdentification] isEqualToString:@"UIClearButton"]) {
            label = accessibilityLocalizedString(@"clear.button.text");
        } else {
            label = [self safeValueForKey:@"title"];
        }
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    if ([[self safeValueForKey:@"hidden"] boolValue]) {
        return NO;
    }
    return ([[self safeValueForKey:@"alpha"] floatValue] > 0.0f) ? YES : NO;
}

@end

/* ---- _UILabeledPushButton ---- */

UIKAX_DECLARE_SAFE_CATEGORY(_UILabeledPushButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(_UILabeledPushButtonAccessibility, @"_UILabeledPushButton")

@implementation _UILabeledPushButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_textLabel"] accessibilityLabel];
}

@end

/* ---- UISwitch and its slider ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UISwitchAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UISwitchAccessibility, @"UISwitch")

@implementation UISwitchAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    id userTraits = [self accessibilityUserDefinedTraits];
    if (userTraits != nil) {
        return [userTraits unsignedLongLongValue];
    }
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    return ([[self safeValueForKey:@"isOn"] boolValue] ? UIAccessibilityTraitOn : UIAccessibilityTraitOff) | traits;
}

/* "switch" (localized); inside a table cell, the cell's text first: "<cell text>. switch". */
- (NSString *)accessibilityLabel {
    NSString *label = [self accessibilityUserDefinedLabel];
    if (label != nil) {
        return label;
    }
    label = accessibilityLocalizedString(@"switch.control");
    id cell = [self safeValueForKey:@"superview"];
    if (![cell isKindOfClass:[UITableCell class]] && ![cell isKindOfClass:[UITableViewCell class]]) {
        return label;
    }
    id cellText = [cell safeValueForKey:@"accessibilityTableViewCellText"];
    if ([cellText length] != 0) {
        label = [NSString stringWithFormat:@"%@. %@", cellText, label];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] == nil) {
        return YES;
    }
    return [[self isAccessibilityUserDefinedElement] boolValue];
}

/* When the enabled state changes inside a table cell, drop the cell's cached accessibility object
 * (keyed by the cell) and post a layout change. */
- (void)setEnabled:(BOOL)enabled {
    BOOL wasEnabled = [[self safeValueForKey:@"isEnabled"] boolValue];
    [super setEnabled:enabled];
    BOOL isEnabled = [[self safeValueForKey:@"isEnabled"] boolValue];
    id cell = [self safeValueForKey:@"superview"];
    if (isEnabled != wasEnabled && [cell isKindOfClass:[UITableCell class]]) {
        UIAccessibilitySetObjectIvarForKey(NULL, cell);
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(_UISwitchSliderAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(_UISwitchSliderAccessibility, @"_UISwitchSlider")

@implementation _UISwitchSliderAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

/* ---- UISlider ---- */

/* Declares -_setValue:andSendAction: (UISlider's private setter) on every object, as the 3GS does;
 * UISlider's own implementation takes precedence. */
@interface NSObject (UISliderAccessibility)
- (void)_setValue:(float)value andSendAction:(BOOL)sendAction;
@end

@implementation NSObject (UISliderAccessibility)

- (void)_setValue:(float)value andSendAction:(BOOL)sendAction {
    (void)value;
    (void)sendAction;
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UISliderAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UISliderAccessibility, @"UISlider")

@implementation UISliderAccessibility (SafeCategory)

- (void)accessibilityDecrement {
    if ([[self safeValueForKey:@"isUserInteractionEnabled"] boolValue]) {
        [self _accessibilityBumpValue:NO];
    }
}

- (void)accessibilityIncrement {
    if ([[self safeValueForKey:@"isUserInteractionEnabled"] boolValue]) {
        [self _accessibilityBumpValue:YES];
    }
}

/* One VoiceOver step is an eighth of the slider's range; the new value sends the value-changed
 * action. */
- (void)_accessibilityBumpValue:(BOOL)increase {
    float minimum = [[self safeValueForKey:@"minimumValue"] floatValue];
    float maximum = [[self safeValueForKey:@"maximumValue"] floatValue];
    float value = [[self safeValueForKey:@"value"] floatValue];
    float step = (maximum - minimum) * 0.125f;
    [(id)self _setValue:(increase ? value + step : value - step) andSendAction:YES];
}

/* While the user drags the thumb, announce the value each time it has moved by more than 5% of
 * the range since the last announcement. */
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event {
    static float lastValue = 0.0f;
    BOOL tracking = [super continueTrackingWithTouch:touch withEvent:event];
    float minimum = [[self safeValueForKey:@"minimumValue"] floatValue];
    float maximum = [[self safeValueForKey:@"maximumValue"] floatValue];
    float value = [[self safeValueForKey:@"value"] floatValue];
    float moved = __builtin_fabsf(value - lastValue);
    float threshold = (maximum - minimum) * 0.05; /* double product, rounded to float, as on the 3GS */
    if (moved > threshold) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [self accessibilityValue]);
        lastValue = value;
    }
    return tracking;
}

/* Incremental is added to the inherited traits (the second user-traits check can never succeed:
 * kept as on the 3GS). */
- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] != nil) {
        return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    UIAccessibilityTraits traits = [super accessibilityTraits] | UIAccessibilityTraitIncremental;
    if ([self accessibilityUserDefinedTraits] != nil) {
        traits |= [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    return traits;
}

/* The value as a percentage of the range (localized format, takes a double). */
- (NSString *)accessibilityValue {
    id value = [self accessibilityUserDefinedValue];
    if (value != nil) {
        return value;
    }
    float minimum = [[self safeValueForKey:@"minimumValue"] floatValue];
    float maximum = [[self safeValueForKey:@"maximumValue"] floatValue];
    float current = [[self safeValueForKey:@"value"] floatValue];
    NSString *format = accessibilityLocalizedString(@"percent.value.formatter");
    float percent = (current - minimum) * 100.0f / (maximum - minimum);
    return [NSString stringWithFormat:format, (double)percent];
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] == nil) {
        return YES;
    }
    return [[self isAccessibilityUserDefinedElement] boolValue];
}

- (CGPoint)accessibilityCenterPoint {
    return [[self safeValueForKey:@"_thumbView"] accessibilityCenterPoint];
}

@end

/* ---- UISegment and UISegmentedControl ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UISegmentAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UISegmentAccessibility, @"UISegment")

@implementation UISegmentAccessibility (SafeCategory)

/* Button; image when the segment shows an image; selected when it is the control's selected
 * segment. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if ([[self safeValueForKey:@"info"] isKindOfClass:[UIImage class]]) {
        traits |= UIAccessibilityTraitImage;
    }
    id control = [self safeValueForKey:@"superview"];
    if ([control isKindOfClass:[UISegmentedControl class]]) {
        NSInteger selected = [control selectedSegmentIndex];
        NSArray *segments = [control safeValueForKey:@"segments"];
        if (selected >= 0 && (NSUInteger)selected < [segments count] && [segments objectAtIndex:selected] == self) {
            traits |= UIAccessibilityTraitSelected;
        }
    }
    return traits;
}

- (NSString *)accessibilityLabel {
    id info = [self safeValueForKey:@"info"];
    if (![info isKindOfClass:[NSString class]]) {
        info = nil;
    }
    return info;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLanguage {
    return [[self safeValueForKey:@"superview"] accessibilityLanguage];
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UISegmentedControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UISegmentedControlAccessibility, @"UISegmentedControl")

@implementation UISegmentedControlAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* A search bar's scope bar is ignored while its search display controller is inactive. */
- (BOOL)_accessibilityIgnoresMouseEvents {
    if ([[self accessibilityIdentification] isEqualToString:@"scopeBar"]) {
        id searchBar = [self safeValueForKey:@"superview"];
        if ([searchBar isKindOfClass:[UISearchBar class]]) {
            id controller = [searchBar safeValueForKey:@"_controller"];
            if ([controller isKindOfClass:[UISearchDisplayController class]] &&
                ![[controller safeValueForKey:@"isActive"] boolValue]) {
                return YES;
            }
        }
    }
    return [super _accessibilityIgnoresMouseEvents];
}

@end

/* ---- UIPageControl ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPageControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPageControlAccessibility, @"UIPageControl")

@implementation UIPageControlAccessibility (SafeCategory)

/* "page <current + 1> of <count>" (localized format). */
- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    NSInteger page = [[self safeValueForKey:@"currentPage"] integerValue];
    NSInteger pages = [[self safeValueForKey:@"numberOfPages"] integerValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"page.control.format.text"), page + 1, pages];
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] != nil) {
        return [[self isAccessibilityUserDefinedElement] boolValue];
    }
    return [[self safeValueForKey:@"hidden"] boolValue] ? NO : YES;
}

/* Hit when the event's location in its window (not `point`) lies in the accessibility frame. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    (void)point;
    GSEventRef gsEvent = [event _gsEvent];
    CGPoint location = CGPointZero;
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    if ([self isAccessibilityElement] && CGRectContainsPoint([self accessibilityFrame], location)) {
        return self;
    }
    return nil;
}

/* The dots are small: the frame is 5 points taller than UIKit's. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.size.height += 5.0f;
    return frame;
}

/* A page change is a screen change. */
- (void)setCurrentPage:(int)page {
    NSInteger previous = [[self safeValueForKey:@"currentPage"] integerValue];
    [super setCurrentPage:page];
    if (previous != page) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

@end

/* ---- UIProgressView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIProgressViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIProgressViewAccessibility, @"UIProgressView")

@implementation UIProgressViewAccessibility (SafeCategory)

- (NSString *)accessibilityValue {
    if ([self accessibilityUserDefinedValue] != nil) {
        return [self accessibilityUserDefinedValue];
    }
    NSString *format = accessibilityLocalizedString(@"percent.value.formatter");
    float percent = [[self safeValueForKey:@"progress"] floatValue] * 100.0f;
    return [NSString stringWithFormat:format, (double)percent];
}

- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    return accessibilityLocalizedString(@"progress.text");
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] == nil) {
        return YES;
    }
    return [[self isAccessibilityUserDefinedElement] boolValue];
}

@end
