#include "WXAXInternal.h"

/* Tier B completion (second worker): Weather.axbundle's window, °F/°C switch, buttons and page
 * switcher (3GS __text 0x2c2c-0x3068). Method order inside each category follows the 3GS method
 * lists. WeatherWindowAccessibility (SafeCategory) has no methods on the 3GS: its empty category is
 * written by hand in WeatherAXEmptyCategories.c (clang drops an empty category). */

@interface NSObject (WXAXControlMessages)
- (void)setActiveCity:(id)city reflowViews:(BOOL)reflow;
@end

WXAX_SAFE_CATEGORY_INTERFACE(WeatherWindowAccessibility)
@implementation WeatherWindowAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"WeatherWindow");
}

@end

@implementation WeatherWindowAccessibility_super
@end

#pragma mark - UISegment (the °F / °C switch on the back of the widget)

WXAX_SAFE_CATEGORY_INTERFACE(WeatherUISegmentAccessibility)
@implementation WeatherUISegmentAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"UISegment");
}

@end

@implementation WeatherUISegmentAccessibility_super
@end

@implementation WeatherUISegmentAccessibility (WeatherUISegmentAccessibilityCategory)

/* "°F" / "°C" segments read "Fahrenheit" / "Celsius". */
- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    if ([label hasSuffix:@"F"]) {
        return accessibilityLocalizedString(@"fahrenheit.text");
    }
    if ([label hasSuffix:@"C"]) {
        return accessibilityLocalizedString(@"celsius.text");
    }
    return label;
}

@end

#pragma mark - UIButton (Yahoo, info and logo buttons)

WXAX_SAFE_CATEGORY_INTERFACE(WeatherUIButtonAccessibility)
@implementation WeatherUIButtonAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"UIButton");
}

@end

@implementation WeatherUIButtonAccessibility_super
@end

@implementation WeatherUIButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"YahooButton"]) {
        key = @"yahoo.button";
    } else if ([identification isEqualToString:@"InfoButton"]) {
        key = @"info.button";
    } else if ([identification isEqualToString:@"LogoButton"]) {
        key = @"logo.view.button";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

/* The small "i" button gets a frame 10 points larger on every side. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if ([[self accessibilityIdentification] isEqualToString:@"InfoButton"]) {
        frame = CGRectInset(frame, -10.0f, -10.0f);
    }
    return frame;
}

/* ... and an activation point 5 points lower. */
- (CGPoint)accessibilityCenterPoint {
    CGPoint center = [super accessibilityCenterPoint];
    if ([[self accessibilityIdentification] isEqualToString:@"InfoButton"]) {
        center.y = center.y + 5.0f;
    }
    return center;
}

/* The Yahoo button is a link. */
- (UIAccessibilityTraits)accessibilityTraits {
    if ([[self accessibilityIdentification] isEqualToString:@"YahooButton"]) {
        return UIAccessibilityTraitLink;
    }
    return [super accessibilityTraits];
}

@end

#pragma mark - TabController (the page switcher)

WXAX_SAFE_CATEGORY_INTERFACE(TabControllerAccessibility)
@implementation TabControllerAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"TabController");
}

@end

@implementation TabControllerAccessibility_super
@end

@implementation TabControllerAccessibility (SafeAccessibilityCategory)

/* A new active city is a new screen. */
- (void)setActiveCity:(id)city reflowViews:(BOOL)reflow {
    if ([self safeValueForKey:@"_activeCity"] == city) {
        [super setActiveCity:city reflowViews:reflow];
    } else {
        [super setActiveCity:city reflowViews:reflow];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

/* Back from the settings side: every city page rebuilds its elements. */
- (void)_widgetSwitchedToBack:(BOOL)back {
    [super _widgetSwitchedToBack:back];
    for (id cityView in [self safeValueForKey:@"_cityViews"]) {
        UIAccessibilitySetObjectIvarForKey(nil, cityView);
    }
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
