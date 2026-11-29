#include "UIKAXInternal.h"

/* Alerts and images: the safe categories on UIAlertView, UIActionSheet, UIModalView, UIImage,
 * UIImageView, UIImageNibPlaceholder and UIDateLabel, and NSObject (UIDateTableCellAccessibilityPrivate).
 * Alerts announce themselves (UIAccessibilityAlertNotification with their text) when they pop up
 * and post a screen change when they go away; images remember the name they were loaded under
 * (-accessibilitySetIdentification:) so UIImageView can use it as a label; UIDateLabel speaks its
 * time or date as an AXAttributedString carrying the clock-time or date token. Method order
 * follows the 3GS categories. */

/* CoreFoundation calendar calls UIDateLabelAccessibility makes (not in the shared headers).
 * CFGregorianDate: year at +0, month +4, day +5, hour +6, minute +7, second (double) +8. */
typedef struct {
    int32_t year;
    int8_t month;
    int8_t day;
    int8_t hour;
    int8_t minute;
    double second;
} UIKAXGregorianDate;
extern const void *CFTimeZoneCopySystem(void);
extern UIKAXGregorianDate CFAbsoluteTimeGetGregorianDate(CFAbsoluteTime at, const void *tz);
extern CFAbsoluteTime CFGregorianDateGetAbsoluteTime(UIKAXGregorianDate gdate, const void *tz);

@interface NSObject (UIKAXAlertsSelectors)
/* UIModalView / UIAlertView / UIActionSheet (Private) */
- (void)_performPopup:(BOOL)animated;
- (void)_performPopup:(BOOL)animated animationType:(int)type;
- (void)_performPopoutAnimationAnimated:(BOOL)animated;
- (void)_slideSheetOut:(BOOL)animated;
- (void)_presentSheetStartingFromYCoordinate:(double)y;
- (void)_setTextFieldsHidden:(BOOL)hidden;
- (void)dismissWithClickedButtonIndex:(int)index animated:(BOOL)animated;
- (void)_accessibilitySendAlert;
/* UIImage, UIImageView, UIImageNibPlaceholder */
+ (id)kitImageNamed:(NSString *)name;
+ (id)imageNamed:(NSString *)name inBundle:(NSBundle *)bundle;
+ (id)imageNamed:(NSString *)name;
+ (id)imageWithContentsOfFile:(NSString *)path;
- (id)initWithContentsOfFile:(NSString *)path;
- (id)initWithImage:(id)image;
- (id)initWithCoder:(id)coder;
- (id)initWithData:(id)data andRuntimeResourceName:(NSString *)name;
- (id)decodeObjectForKey:(NSString *)key;
/* UIAccessibility user-defined attribute storage (NSObject (NSObjectAccessibility) helpers) */
- (id)accessibilityUserDefinedLabel;
- (id)accessibilityUserDefinedTraits;
/* Foundation */
- (double)doubleValue;
- (unsigned long long)unsignedLongLongValue;
@end

/* ---- UIDateLabel ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIDateLabelAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIDateLabelAccessibility, @"UIDateLabel")

@implementation UIDateLabelAccessibility (SafeCategory)

/* The label's text with its AM/PM designator on the side the locale puts it, tagged as a clock
 * time when the label's time falls today and as a date otherwise. */
- (NSString *)accessibilityLabel {
    id cache = [self safeValueForKey:@"_dateLabelCache"];
    BOOL use24HourTime = [[cache safeValueForKey:@"use24HourTime"] boolValue];
    BOOL designatorFirst = [[cache safeValueForKey:@"timeDesignatorAppearsBeforeTime"] boolValue];
    double timeInterval = [[self safeValueForKey:@"timeInterval"] doubleValue];
    id text = [self safeValueForKey:@"text"];
    id designator = [self safeValueForKey:@"timeDesignator"];
    NSString *label;
    if (!use24HourTime) {
        if (designatorFirst) {
            label = [NSString stringWithFormat:@"%@ %@", designator, text];
        } else {
            label = [NSString stringWithFormat:@"%@ %@", text, designator];
        }
    } else {
        label = [self safeValueForKey:@"text"];
    }

    const void *timeZone = CFTimeZoneCopySystem();
    UIKAXGregorianDate date = CFAbsoluteTimeGetGregorianDate(CFAbsoluteTimeGetCurrent(), timeZone);
    date.hour = 0;
    date.minute = 0;
    date.second = 0.0;
    CFAbsoluteTime startOfToday = CFGregorianDateGetAbsoluteTime(date, timeZone);
    date.day = (int8_t)(date.day + 1);
    date.hour = 0;
    CFAbsoluteTime startOfTomorrow = CFGregorianDateGetAbsoluteTime(date, timeZone);
    CFRelease(timeZone);

    AXAttributedString *spoken = [AXAttributedString axAttributedStringWithString:label];
    if (timeInterval < startOfToday || !(timeInterval < startOfTomorrow)) {
        [spoken setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate];
    } else {
        [spoken setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenClockTime];
    }
    return spoken;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* NSObject (UIDateTableCellAccessibilityPrivate): a do-nothing default so UIDateTableCell's
 * accessibility code (Milestone 6) can send -_elementForColumn: to any object. */
@implementation NSObject (UIDateTableCellAccessibilityPrivate)

- (unsigned int)_elementForColumn:(int)column {
    (void)column;
    return 0;
}

@end

/* ---- UIModalView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIModalViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIModalViewAccessibility, @"UIModalView")

@implementation UIModalViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitSummaryElement;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
}

/* After the sheet pops up, announce title, subtitle, body and tagline as one alert. */
- (void)_performPopup:(BOOL)animated {
    [super _performPopup:animated];
    id title = [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
    id subtitle = [[self safeValueForKey:@"_subtitleLabel"] accessibilityLabel];
    id body = [[self safeValueForKey:@"_bodyTextLabel"] accessibilityLabel];
    id tagline = [[self safeValueForKey:@"_taglineTextLabel"] accessibilityLabel];
    NSMutableString *announcement = [NSMutableString string];
    if ([title length] != 0) {
        [announcement appendFormat:@"%@, ", title];
    }
    if ([subtitle length] != 0) {
        [announcement appendFormat:@"%@, ", subtitle];
    }
    if ([body length] != 0) {
        [announcement appendFormat:@"%@, ", body];
    }
    if ([tagline length] != 0) {
        [announcement appendFormat:@"%@, ", tagline];
    }
    UIAccessibilityPostNotification(UIAccessibilityAlertNotification, announcement);
}

- (void)_setTextFieldsHidden:(BOOL)hidden {
    [super _setTextFieldsHidden:hidden];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)_presentSheetStartingFromYCoordinate:(double)y {
    [super _presentSheetStartingFromYCoordinate:y];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)dismissWithClickedButtonIndex:(int)index animated:(BOOL)animated {
    [super dismissWithClickedButtonIndex:index animated:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- UIActionSheet ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIActionSheetAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIActionSheetAccessibility, @"UIActionSheet")

@implementation UIActionSheetAccessibility (SafeCategory)

- (void)_slideSheetOut:(BOOL)animated {
    [super _slideSheetOut:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_presentSheetStartingFromYCoordinate:(double)y {
    [super _presentSheetStartingFromYCoordinate:y];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- UIAlertView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIAlertViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIAlertViewAccessibility, @"UIAlertView")

@implementation UIAlertViewAccessibility (SafeCategory)

- (void)_performPopoutAnimationAnimated:(BOOL)animated {
    [super _performPopoutAnimationAnimated:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_performPopup:(BOOL)animated {
    [super _performPopup:animated];
    [(id)self _accessibilitySendAlert];
}

/* The 3GS announces before calling the original here (and after it in -_performPopup:). */
- (void)_performPopup:(BOOL)animated animationType:(int)type {
    [(id)self _accessibilitySendAlert];
    [super _performPopup:animated animationType:type];
}

/* Announce "<title>. <message>. " as an alert. */
- (void)_accessibilitySendAlert {
    id title = [self safeValueForKey:@"title"];
    id message = [self safeValueForKey:@"message"];
    NSMutableString *announcement = [NSMutableString string];
    if ([title length] != 0) {
        [announcement appendFormat:@"%@. ", title];
    }
    if ([message length] != 0) {
        [announcement appendFormat:@"%@. ", message];
    }
    UIAccessibilityPostNotification(UIAccessibilityAlertNotification, announcement);
}

- (void)_slideSheetOut:(BOOL)animated {
    [super _slideSheetOut:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- UIImageView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIImageViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIImageViewAccessibility, @"UIImageView")

@implementation UIImageViewAccessibility (SafeCategory)

/* A label set by the app, else the name the image was loaded under, else nil. */
- (NSString *)accessibilityLabel {
    id label = [self accessibilityUserDefinedLabel];
    if ([label length] == 0) {
        label = [self accessibilityIdentification];
        if ([label length] == 0) {
            label = nil;
        }
    }
    return label;
}

- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] == nil) {
        return [super accessibilityTraits] | UIAccessibilityTraitImage;
    }
    return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
}

/* The view inherits the image's identification (its file name) and accessibility label. */
- (id)initWithImage:(id)image {
    id view = [super initWithImage:image];
    [view accessibilitySetIdentification:[image accessibilityIdentification]];
    id label = [image accessibilityLabel];
    if (label != nil) {
        [view setAccessibilityLabel:label];
    }
    return view;
}

@end

/* ---- UIImage: every way of loading an image by name records that name ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIImageAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIImageAccessibility, @"UIImage")

@implementation UIImageAccessibility (SafeCategory)

+ (id)kitImageNamed:(NSString *)name {
    id image = [super kitImageNamed:name];
    [image accessibilitySetIdentification:name];
    return image;
}

+ (id)imageNamed:(NSString *)name inBundle:(NSBundle *)bundle {
    id image = [super imageNamed:name inBundle:bundle];
    [image accessibilitySetIdentification:name];
    return image;
}

+ (id)imageNamed:(NSString *)name {
    id image = [super imageNamed:name];
    [image accessibilitySetIdentification:name];
    return image;
}

+ (id)imageWithContentsOfFile:(NSString *)path {
    id image = [super imageWithContentsOfFile:path];
    [image accessibilitySetIdentification:path];
    return image;
}

- (id)initWithContentsOfFile:(NSString *)path {
    id image = [super initWithContentsOfFile:path];
    [image accessibilitySetIdentification:path];
    return image;
}

@end

/* ---- UIImageNibPlaceholder: images unarchived from nibs keep their resource name ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIImageNibPlaceholderAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIImageNibPlaceholderAccessibility, @"UIImageNibPlaceholder")

@implementation UIImageNibPlaceholderAccessibility (SafeCategory)

- (id)initWithCoder:(id)coder {
    id image = [super initWithCoder:coder];
    [image accessibilitySetIdentification:[coder decodeObjectForKey:@"UIResourceName"]];
    return image;
}

- (id)initWithData:(id)data andRuntimeResourceName:(NSString *)name {
    id image = [super initWithData:data andRuntimeResourceName:name];
    [image accessibilitySetIdentification:name];
    return image;
}

@end
