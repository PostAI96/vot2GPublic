#include "MobilePhoneAXInternal.h"

/* MobilePhone.axbundle, part 1 (3GS __text 0xeb8-0x12e4): the keypad (dialler) and the pre-call
 * animation. Linked before MobilePhoneAX.m so the classes come in the 3GS __objc_classlist order;
 * method order inside each category follows the 3GS method lists. The dialler's digit keys
 * themselves are TelephonyUI's TPPhonePad (TelephonyUIFramework.axbundle, loaded through
 * +accessibilityBundles). */

#pragma mark - DialerButton, DialerController

APPAX_DECLARE_SAFE_CATEGORY(DialerButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(DialerButtonAccessibility, @"DialerButton")

@implementation DialerButtonAccessibility (SafeCategory)

/* The keypad's "Save as contact" and "Delete" buttons; nil for the others. */
- (NSString *)accessibilityLabel {
    id controller = [self safeValueForKey:@"controller"];
    NSString *key;
    if ([controller safeValueForKey:@"addContactButton"] == self) {
        key = @"add.contact.text";
    } else if ([controller safeValueForKey:@"deleteButton"] == self) {
        key = @"delete.text";
    } else {
        return nil;
    }
    return accessibilityLocalizedString(key);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(DialerControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(DialerControllerAccessibility, @"DialerController")

@implementation DialerControllerAccessibility (SafeCategory)

/* A digit typed or deleted on the keypad is a value change (insert / delete) of the number field. */
- (void)phonePad:(id)pad appendString:(NSString *)string {
    [super phonePad:pad appendString:string];
    UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, (void *)kAXValueChangeTypeInsert);
}

- (void)phonePadDeleteLastDigit:(id)pad {
    [super phonePadDeleteLastDigit:pad];
    UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, (void *)kAXValueChangeTypeDelete);
}

@end

#pragma mark - DialerNameView, DialerFieldView (the number being dialled)

APPAX_DECLARE_SAFE_CATEGORY(DialerNameViewAccessibility)

@implementation DialerNameViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"name"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(DialerNameViewAccessibility, @"DialerNameView")

APPAX_DECLARE_SAFE_CATEGORY(DialerFieldViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(DialerFieldViewAccessibility, @"DialerFieldView")

@implementation DialerFieldViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitUpdatesFrequently | UIAccessibilityTraitTextEntry | UIAccessibilityTraitSummaryElement |
           UIAccessibilityTraitStaticText;
}

/* "Phone number" / "Blank phone number". */
- (NSString *)accessibilityLabel {
    NSString *key = ([[self safeValueForKey:@"text"] length] != 0) ? @"phone.display" : @"empty.phone.display";
    return accessibilityLocalizedString(key);
}

/* The digits, as a phone number spoken digit by digit. */
- (id)accessibilityValue {
    AXAttributedString *value = [AXAttributedString axAttributedStringWithString:[self safeValueForKey:@"text"]];
    id yes = (id)kCFBooleanTrue;
    [value setAttribute:yes forKey:(NSString *)UIAccessibilityTokenPhoneNumber];
    [value setAttribute:yes forKey:(NSString *)UIAccessibilityTokenPhoneContext];
    return value;
}

/* Keeps the text cursor (an object ivar keyed by the view; never cleared, 3GS) at the end. */
- (void)setText:(NSString *)text {
    [super setText:text];
    UIAccessibilitySetObjectIvarForKey([NSNumber numberWithInteger:(NSInteger)[[self accessibilityValue] length]], self);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (BOOL)_accessibilityServesAsFirstResponder {
    return YES;
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    UIAccessibilitySetObjectIvarForKey([NSNumber numberWithInteger:(NSInteger)range.location], self);
}

- (NSRange)_accessibilitySelectedTextRange {
    NSRange range = {(NSUInteger)[UIAccessibilityObjectIvarForKey(self) integerValue], 0};
    return range;
}

/* Text operations (paste) go to the dialler view. */
- (id)_accessibilityTextViewTextOperationResponder {
    return [self safeValueForKey:@"superview"];
}

@end

#pragma mark - PhoneApplication

APPAX_DECLARE_SAFE_CATEGORY(PhoneApplicationAccesssibility)
APPAX_DEFINE_SAFE_CATEGORY(PhoneApplicationAccesssibility, @"PhoneApplication")

@implementation PhoneApplicationAccesssibility (SafeCategory)

/* The in-call screen replaced the previous one. */
- (void)animateToPreCallView:(id)view duration:(float)duration delay:(float)delay {
    [super animateToPreCallView:view duration:duration delay:delay];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
