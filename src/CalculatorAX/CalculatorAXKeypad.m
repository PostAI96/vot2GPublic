#include "CALCAXInternal.h"

/* Calculator.axbundle, the rest of the 3GS bundle (__text 0x1540-0x2400): the display (the number
 * as a static-text summary element), the keypad as 23 (basic) or 24 (scientific) synthesized
 * button elements labelled from the key tags (CalculatorAccessibilityElement), and announcing the
 * result after "=". */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitStaticText;
extern UIAccessibilityTraits UIAccessibilityTraitTextEntry;
extern UIAccessibilityTraits UIAccessibilityTraitSummaryElement;
extern UIAccessibilityTraits UIAccessibilityTraitKeyboardKey;
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitPlaysSound;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern BOOL _DidSetDisplay;

/* UIKit's class is 8 bytes on 3.1.3 (2G dump: _storage at 0x4); declaring the ivar puts this
 * bundle's subclass ivar at 0x8, as on the 3GS. Build-only; _storage is never touched. */
@interface UIAccessibilityElement : NSObject {
    id _storage;
}
- (id)initWithAccessibilityContainer:(id)container;
- (id)accessibilityContainer;
@end

@interface NSObject (CALCAXKeypadMessages)
- (id)createFormattedStringForDisplayWithString:(id)string maxDigits:(unsigned int)maxDigits
                                       minSaved:(unsigned int)minSaved precision:(int)precision;
- (unsigned int)unsignedIntValue;
- (NSInteger)integerValue;
+ (id)numberWithInteger:(NSInteger)value;
+ (id)stringWithCharacters:(const unichar *)characters length:(NSUInteger)length;
- (BOOL)_isBasicKeypad;
- (BOOL)_accessibilityButtonsAreShifted;
- (NSInteger)accessibilityElementCount;
- (id)_accessibilityChildren;
- (id)_accessibilityLabelForButtonTag:(int)tag;
- (int)tag;
- (CGRect)buttonFrameForTag:(int)tag;
- (CGRect)convertRect:(CGRect)rect toView:(id)view;
- (id)window;
- (CGPoint)convertWindowToDevice:(CGPoint)point;
- (void)_setDisplayVal:(id)value;
- (void)_equals;
- (void)_rotateToOrientation:(int)orientation;
@end

CALCAX_SAFE_CATEGORY_INTERFACE(CalcDisplayViewAccessibility)
CALCAX_SAFE_CATEGORY_INTERFACE(CalcKeypadViewAccessibility)
CALCAX_SAFE_CATEGORY_INTERFACE(CalculatorControllerAccessibility)

/* The 3GS __const key-tag tables (private): the basic keypad's 23 keys, and the scientific
 * keypad's shift key followed by its 23 other keys. The scientific tags are the key titles packed
 * as characters (0x86f4840 is the 2nd key, "shift"). */
static const int BasicButtonTags[23] = {
    0x4d, 0x4e, 0x4c, 0x52, 0x43, 0x21, 0x2f, 0x2a, 0x37, 0x38, 0x39, 0x2d,
    0x34, 0x35, 0x36, 0x2b, 0x31, 0x32, 0x33, 0x3d, 0x30, 0x2e, 0x3d
};
static const int SciButtonTags[24] = {
    0x86f4840, 0x28, 0x29, 0x25, 0x329a6, 0x125c, 0x12ba, 0x5e, 0xf78, 0x170c, 0x76, 0x12d74c,
    0x14447a, 0x134877, 0x12e2d8, 0x2e68, 0x83bd190, 0x7d57058, 0x7ac27c0, 0x14b680, 0x10df88, 0x2df0,
    0x45, 0x7400c70
};

#pragma mark - CalcDisplayView (the number display)

@implementation CalcDisplayViewAccessibility

+ (void)_initializeSafeCategory {
    CALCAX_INSTALL_ON(@"CalcDisplayView");
}

@end

@implementation CalcDisplayViewAccessibility_super
@end

/* The 3GS names this category (CalcDisplayViewAccessibility). */
@implementation CalcDisplayViewAccessibility (CalcDisplayViewAccessibility)

- (BOOL)_accessibilityServesAsFirstResponder {
    return YES;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitStaticText | UIAccessibilityTraitTextEntry | UIAccessibilityTraitSummaryElement;
}

/* The number as the display formats it (the value view's own formatter, then autoreleased). */
- (NSString *)accessibilityValue {
    id valueView = [self safeValueForKey:@"valueView"];
    id string = [valueView safeValueForKey:@"_stringValue"];
    unsigned int maxDigits = [[valueView safeValueForKey:@"_maximumDigitDisplay"] unsignedIntValue];
    unsigned int minSaved = [[valueView safeValueForKey:@"_minimumDigitsSavedBeforeScientific"] unsignedIntValue];
    int precision = [[valueView safeValueForKey:@"_fixedPrecision"] intValue];
    return [[valueView createFormattedStringForDisplayWithString:string maxDigits:maxDigits minSaved:minSaved
                                                       precision:precision] autorelease];
}

/* The caret position vot sets is remembered per display (length 0). */
- (NSRange)_accessibilitySelectedTextRange {
    NSRange range = {(NSUInteger)[UIAccessibilityObjectIvarForKey(self) integerValue], 0};
    return range;
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    UIAccessibilitySetObjectIvarForKey([NSNumber numberWithInteger:(NSInteger)range.location], self);
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"number.display");
}

@end

#pragma mark - CalculatorAccessibilityElement (one keypad key)

@interface CalculatorAccessibilityElement : UIAccessibilityElement {
    int tag;
}
@property (assign) int tag;
@end

@implementation CalculatorAccessibilityElement

@synthesize tag;

- (NSString *)accessibilityLabel {
    return [[self accessibilityContainer] _accessibilityLabelForButtonTag:[self tag]];
}

/* A key is a button that plays a sound; it is "selected" while it is the active shift key, or
 * while its operator / memory ring shows (the keypad's _alternateImageViews). VOT2G: the 3GS never
 * releases the two-key array it builds on every query; it is released here. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitKeyboardKey | UIAccessibilityTraitButton | UIAccessibilityTraitPlaysSound;
    if ([[self accessibilityContainer] _accessibilityButtonsAreShifted] && [self tag] == 0x86f4840) {
        return traits | UIAccessibilityTraitSelected;
    }
    id rings = [[self accessibilityContainer] safeValueForKey:@"_alternateImageViews"];
    NSArray *keys = [[NSArray allocWithZone:NULL] initWithObjects:@"OperatorRing", @"MemoryRing", nil];
    for (id key in keys) {
        id ring = [rings valueForKey:key];
        if (ring != nil && [ring tag] == [self tag]) {
            traits |= UIAccessibilityTraitSelected;
            break;
        }
    }
    [keys release];
    return traits;
}

/* The key's frame from the keypad, converted to window then device coordinates (the origin; the
 * size stays the window-relative one, as on the 3GS). */
- (CGRect)accessibilityFrame {
    id keypad = [self accessibilityContainer];
    CGRect frame = [keypad buttonFrameForTag:[self tag]];
    frame = [keypad convertRect:frame toView:nil];
    frame.origin = [[keypad window] convertWindowToDevice:frame.origin];
    return frame;
}

@end

#pragma mark - CalcKeypadView

@implementation CalcKeypadViewAccessibility

+ (void)_initializeSafeCategory {
    CALCAX_INSTALL_ON(@"CalcKeypadView");
}

@end

@implementation CalcKeypadViewAccessibility_super
@end

/* The 3GS names this category (Accessibility). */
@implementation CalcKeypadViewAccessibility (Accessibility)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (BOOL)_accessibilityButtonsAreShifted {
    return [[[self safeValueForKey:@"delegate"] safeValueForKey:@"_shift"] boolValue];
}

- (NSInteger)accessibilityElementCount {
    return [self _isBasicKeypad] ? 23 : 24;
}

/* Landscape (orientation 3 or 4): the controller's landscapeMode; otherwise orientation - 1, with
 * portrait (1, 2) giving 0 (3GS 0x188c, from the disassembly). */
- (int)currentMode {
    id controller = [self safeValueForKey:@"delegate"];
    int orientation = [[controller safeValueForKey:@"orientation"] intValue];
    if ((unsigned int)(orientation - 3) <= 1) {
        return [[controller safeValueForKey:@"landscapeMode"] intValue];
    }
    int mode = orientation - 1;
    if ((unsigned int)mode <= 1) {
        mode = 0;
    }
    return mode;
}

- (BOOL)_isBasicKeypad {
    id portrait = [[self safeValueForKey:@"delegate"] safeValueForKey:@"_portraitBasicKeypad"];
    id landscape = [[self safeValueForKey:@"delegate"] safeValueForKey:@"_landscapeBasicKeypad"];
    return (id)self == portrait || (id)self == landscape;
}

/* The spoken name of a key by its tag (3GS 0x1c0c, every constant read from the disassembly):
 * digits and unknown keys are their own character; operators, memory keys and the scientific
 * functions use the Accessibility.strings keys; with shift active the trigonometric keys, ln and
 * e^x speak their inverse (INV_SINE ... LOG_2, 2X). Tag 0 (low byte 0) has no label. */
- (id)_accessibilityLabelForButtonTag:(int)tag {
    id controller = [NSClassFromString(@"CalculatorController") safeValueForKey:@"sharedCalculatorController"];
    BOOL usingComma = [[controller safeValueForKey:@"_usingCommaForDecimal"] boolValue];
    BOOL clearPressed = [[controller safeValueForKey:@"_clearKeyPressed"] boolValue];
    if ((tag & 0xff) == 0) {
        return nil;
    }
    unichar character = (unichar)(short)(signed char)tag;
    NSString *key = nil;
    switch (tag) {
    case 0x76: key = @"ROOT"; break;
    case 0x2f: key = @"DIVIDE"; break;
    case 0x29: key = @"CLOSE_PAREN"; break;
    case 0x25: key = @"PERCENT"; break;
    case 0x28: key = @"OPEN_PAREN"; break;
    case 0x21: key = @"INVERT"; break;
    case 0x2b: key = @"ADD"; break;
    case 0x2a: key = @"MULTIPLY"; break;
    case 0x2d: key = @"SUBTRACT"; break;
    case 0x2e: key = usingComma ? @"COMMA" : @"DECIMAL"; break;
    case 0x4c: key = @"MSUB"; break;
    case 0x43: key = clearPressed ? @"ALLCLEAR" : @"CLEAR"; break;
    case 0x45: key = @"EE"; break;
    case 0x3d: key = @"EQUALS"; break;
    case 0x4e: key = @"MADD"; break;
    case 0x4d: key = @"MC"; break;
    case 0x52: key = @"MR"; break;
    case 0x5e: key = @"POWER"; break;
    case 0x12d74c: key = @"LOG10"; break;
    case 0x170c: key = @"SQRT"; break;
    case 0x125c: key = @"SQUARE"; break;
    case 0x12ba: key = @"CUBE"; break;
    case 0xf78: key = @"FACTORIAL"; break;
    case 0x2e68: key = @"LN"; break;
    case 0x2df0: key = @"PI"; break;
    case 0x329a6: key = @"RECIPROCAL"; break;
    case 0x10df88: key = @"RAD"; break;
    case 0x7400c70: key = @"RAND"; break;
    case 0x134877: key = @"COSINE"; break;
    case 0x12e2d8: key = @"TANGENT"; break;
    case 0x14447a: key = @"SINE"; break;
    case 0x14b680: key = @"EXP"; break;
    case 0x7d57058: key = @"COSH"; break;
    case 0x7ac27c0: key = @"TANH"; break;
    case 0x83bd190: key = @"SINH"; break;
    case 0x86f4840: key = @"SHIFT"; break;
    default: break;
    }
    id label = key != nil ? accessibilityLocalizedString(key)
                          : [NSString stringWithCharacters:&character length:1];
    if ([self _accessibilityButtonsAreShifted]) {
        NSString *shifted = nil;
        switch (tag) {
        case 0x14447a: shifted = @"INV_SINE"; break;
        case 0x12e2d8: shifted = @"INV_TANGENT"; break;
        case 0x134877: shifted = @"INV_COSINE"; break;
        case 0x2e68: shifted = @"LOG_2"; break;
        case 0x7ac27c0: shifted = @"INV_TANH"; break;
        case 0x7d57058: shifted = @"INV_COSH"; break;
        case 0x83bd190: shifted = @"INV_SINH"; break;
        case 0x14b680: shifted = @"2X"; break;
        default: break;
        }
        if (shifted != nil) {
            label = accessibilityLocalizedString(shifted);
        }
    }
    return label;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* The key elements, built once per keypad and cached as an object ivar keyed by the keypad. */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        if ([self _isBasicKeypad]) {
            NSInteger count = [self accessibilityElementCount];
            children = [[NSMutableArray allocWithZone:NULL] initWithCapacity:(NSUInteger)count];
            for (NSInteger index = 0; index != count; index++) {
                CalculatorAccessibilityElement *element =
                    [[CalculatorAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
                [element setTag:BasicButtonTags[index]];
                [children addObject:element];
                [element release];
            }
        } else {
            children = [[NSMutableArray allocWithZone:NULL] initWithCapacity:(NSUInteger)[self accessibilityElementCount]];
            CalculatorAccessibilityElement *shift =
                [[CalculatorAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [shift setTag:0x86f4840];
            [children addObject:shift];
            [shift release];
            for (int index = 1; index != 24; index++) {
                CalculatorAccessibilityElement *element =
                    [[CalculatorAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
                [element setTag:SciButtonTags[index]];
                [children addObject:element];
                [element release];
            }
        }
        CALCAX_TRACE(@"VOT2G: Calculator keypad %p: %d key elements", self, (int)[children count]);
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
    }
    return children;
}

@end

#pragma mark - CalculatorController

@implementation CalculatorControllerAccessibility

+ (void)_initializeSafeCategory {
    CALCAX_INSTALL_ON(@"CalculatorController");
}

@end

@implementation CalculatorControllerAccessibility_super
@end

@implementation CalculatorControllerAccessibility (SafeCategory)

- (void)_setDisplayVal:(id)value {
    [super _setDisplayVal:value];
    _DidSetDisplay = YES;
}

/* After "=", announce "<number display>, <result>" when the display changed. */
- (void)_equals {
    [super _equals];
    if (_DidSetDisplay) {
        NSString *announcement = [NSString stringWithFormat:@"%@, %@", accessibilityLocalizedString(@"number.display"),
                                                            [self safeValueForKey:@"_displayVal"]];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, announcement);
    }
    _DidSetDisplay = NO;
}

/* Rotation swaps keypads: drop each keypad's cached key elements. */
- (void)_rotateToOrientation:(int)orientation {
    [super _rotateToOrientation:orientation];
    UIAccessibilitySetObjectIvarForKey(nil, [self safeValueForKey:@"_portraitBasicKeypad"]);
    UIAccessibilitySetObjectIvarForKey(nil, [self safeValueForKey:@"_landscapeBasicKeypad"]);
    UIAccessibilitySetObjectIvarForKey(nil, [self safeValueForKey:@"_scientificKeypad"]);
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
