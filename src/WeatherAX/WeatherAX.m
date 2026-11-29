#include "WXAXInternal.h"

/* The armv6 rewrite of Weather.axbundle, loaded by UIAccessibilityLoader into Weather.app. This file
 * holds the app-level safe category on the app's Application class (3GS __text 0x1524-0x1554), the
 * bundle's localized-string helper (0x28a8), the glue, the principal class AXWeatherGlue
 * (0x2ac8-0x2bf4) with its Preferences accessor (0x2bf4) and the exported _AXMaxIconIndex constant.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("Weather" in English) instead of UIKit.axbundle's generic bundle-id fallback. */

@interface NSObject (WXAXAppMessages)
+ (id)sharedPreferences;
@end

WXAX_SAFE_CATEGORY_INTERFACE(ApplicationAccessibility)

/* Exported constant (nm: S in __TEXT,__const, value 0x2f), as on the 3GS. */
const int _AXMaxIconIndex = 47;

#pragma mark - Application (the app's UIApplication subclass)

@implementation ApplicationAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"Application");
}

@end

@implementation ApplicationAccessibility_super
@end

@implementation ApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    WXAX_TRACE(@"VOT2G: -[Application accessibilityLabel] (Weather.axbundle) -> %@", label);
    return label;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.Weather.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXWeatherGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _WXAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        WXAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of City, DayForecast, CityView,
 * TabController and Preferences: a selector one of them lacks answers with the glue's zero/nil
 * defaults below instead of raising. */
@interface AXWeatherGlue : NSObject
+ (id)sharedPreferences;
- (id)_temperatureInUserUnits:(id)temperature isCelsius:(BOOL)isCelsius;
- (void)setActiveCity:(id)city reflowViews:(BOOL)reflow;
- (void)_setScrollPointToActiveCity;
- (id)_weekdayNameForDayOfWeek:(unsigned int)day;
- (CGRect)frame;
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXWeatherGlue

+ (id)sharedPreferences {
    return nil;
}

- (id)_temperatureInUserUnits:(id)temperature isCelsius:(BOOL)isCelsius {
    (void)temperature;
    (void)isCelsius;
    return nil;
}

- (void)setActiveCity:(id)city reflowViews:(BOOL)reflow {
    (void)city;
    (void)reflow;
}

- (void)_setScrollPointToActiveCity {
}

- (id)_weekdayNameForDayOfWeek:(unsigned int)day {
    (void)day;
    return nil;
}

- (CGRect)frame {
    return CGRectZero;
}

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

/* Unlike the other bundles, the 3GS installs the categories first and creates the failover after. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        WXAX_TRACE(@"VOT2G: +[AXWeatherGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _WXAXInstallSafeCategory(@"ApplicationAccessibility");
        _WXAXInstallSafeCategory(@"CityViewAccessibility");
        _WXAXInstallSafeCategory(@"WeatherWindowAccessibility");
        _WXAXInstallSafeCategory(@"WeatherUISegmentAccessibility");
        _WXAXInstallSafeCategory(@"WeatherUIButtonAccessibility");
        _WXAXInstallSafeCategory(@"TabControllerAccessibility");
        _Failover = [[AXWeatherGlue allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"City"];
        [_Failover handleFailoversForClassNamed:@"DayForecast"];
        [_Failover handleFailoversForClassNamed:@"CityView"];
        [_Failover handleFailoversForClassNamed:@"TabController"];
        [_Failover handleFailoversForClassNamed:@"Preferences"];
        WXAX_TRACE(@"VOT2G: Weather.axbundle initialised: failover %p, app label %@", _Failover,
                   accessibilityLocalizedString(@"application.name"));
    }
}

@end

/* Exported (symbol _AXAXWeatherGlueSharedPreferences, the 3GS spelling): +[Preferences
 * sharedPreferences], looked up once and cached. */
id AXAXWeatherGlueSharedPreferences(void) {
    static id object = nil;
    if (object == nil) {
        object = [NSClassFromString(@"Preferences") sharedPreferences];
    }
    return object;
}
