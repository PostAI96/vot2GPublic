#include "MCALAXInternal.h"

/* The armv6 rewrite of MobileCal.axbundle (the Calendar app's accessibility bundle), loaded by
 * UIAccessibilityLoader into MobileCal.app. This file holds the app-level safe category on
 * UIApplication (3GS __text 0x11fc-0x122c), the bundle's localized-string helper (0x122c) and the
 * glue, the principal class AXMobileCalGlue (0x128c-0x13f4).
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("Calendar" in English) instead of UIKit.axbundle's generic fallback
 * ("MobileCal"). */

MCALAX_SAFE_CATEGORY_INTERFACE(MobileCalUIApplicationAccessibility)

#pragma mark - UIApplication (MobileCalUIApplicationAccessibility)

@implementation MobileCalUIApplicationAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation MobileCalUIApplicationAccessibility_super
@end

@implementation MobileCalUIApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    MCALAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (MobileCal.axbundle) -> %@", label);
    return label;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileCal.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXMobileCalGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _MCALAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MCALAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: AddressBookUI's, CalendarUI's and
 * Preferences.framework's .axbundles as well (the array stops at the first framework that is not
 * loaded). */
@interface AXMobileCalGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMobileCalGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.calendarui"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.preferences-framework"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MCALAX_TRACE(@"VOT2G: +[AXMobileCalGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[AXMobileCalGlue allocWithZone:NULL] init];
        _MCALAXInstallSafeCategory(@"CalendarMonthDayTileAccessibility");
        _MCALAXInstallSafeCategory(@"MobileCalUIToolbarButtonAccessibility");
        _MCALAXInstallSafeCategory(@"PreferencesTableDoubleCellAccessibility");
        _MCALAXInstallSafeCategory(@"PreferencesTwoPartValueCellAccessibility");
        _MCALAXInstallSafeCategory(@"TwoPartTextLabelAccessibility");
        _MCALAXInstallSafeCategory(@"MobileCalUIApplicationAccessibility");
        _MCALAXInstallSafeCategory(@"PreferencesMultiLineCellAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarMonthNameViewAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarContentViewAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarMonthControlAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarArrowButtonAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarListViewAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarEventDateEditItemAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarListHeaderCellAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarMonthViewAccessibility");
        _MCALAXInstallSafeCategory(@"CalendarListControllerAccessibility");
        MCALAX_TRACE(@"VOT2G: MobileCal.axbundle initialised: failover %p, app label %@", _Failover,
                     accessibilityLocalizedString(@"application.name"));
    }
}

@end
