#include "ASAXInternal.h"

/* The armv6 rewrite of AppStore.axbundle, loaded by UIAccessibilityLoader into AppStore.app. This
 * file holds the app-level safe category on UIApplication (3GS __text 0x122c-0x125c), the bundle's
 * localized-string helper (0x125c), the NSObject (AXPrivate) category (0x12bc) and the glue, the
 * principal class AXAppStoreGlue (0x12d4-0x13e8).
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("App Store" in English) instead of UIKit.axbundle's generic fallback
 * ("AppStore"). */

@interface NSObject (ASAXAppMessages)
- (void)reloadStrings;
@end

ASAX_SAFE_CATEGORY_INTERFACE(ASUIApplicationAccessibility)

#pragma mark - UIApplication (ASUIApplicationAccessibility)

@implementation ASUIApplicationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation ASUIApplicationAccessibility_super
@end

@implementation ASUIApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    ASAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (AppStore.axbundle) -> %@", label);
    return label;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.AppStore.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - NSObject (AXPrivate)

/* -reloadStrings is an empty default on NSObject; -_accessibilityReloadMediaStrings (sent by the
 * cell-configuration categories) re-runs the receiver's own -reloadStrings. */
@implementation NSObject (AXPrivate)

- (void)reloadStrings {
}

- (void)_accessibilityReloadMediaStrings {
    [self reloadStrings];
}

@end

#pragma mark - AXAppStoreGlue

/* Unlike the other bundles, AppStore's __Failover is a private zero-fill static (nm: b), not an
 * export. */
static id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _ASAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        ASAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: iTunesStoreUI's .axbundle as well (an empty
 * array when iTunesStoreUI is not loaded). */
@interface AXAppStoreGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXAppStoreGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.iTunesStoreUI"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        ASAX_TRACE(@"VOT2G: +[AXAppStoreGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[AXAppStoreGlue allocWithZone:NULL] init];
        _ASAXInstallSafeCategory(@"ASUIApplicationAccessibility");
        _ASAXInstallSafeCategory(@"ASApplicationPageInfoListingViewAccessibility");
        _ASAXInstallSafeCategory(@"ASScreenshotsViewAccessibility");
        _ASAXInstallSafeCategory(@"ASApplicationPageHeaderViewAccessibility");
        _ASAXInstallSafeCategory(@"ASApplicationInfoListingViewItemAccessibility");
        _ASAXInstallSafeCategory(@"ASSoftwareCellConfigurationAccessibility");
        _ASAXInstallSafeCategory(@"ASCollectionCellConfigurationAccessibility");
        _ASAXInstallSafeCategory(@"ASBannerCellConfigurationAccessibility");
        _ASAXInstallSafeCategory(@"ASUpdatesViewControllerAccessibility");
        _ASAXInstallSafeCategory(@"ASButtonCellConfigurationAccessibility");
        _ASAXInstallSafeCategory(@"ASUpdateCellConfigurationAccessibility");
        _ASAXInstallSafeCategory(@"ASApplicationPageUserAgreementCellAccessibility");
        ASAX_TRACE(@"VOT2G: AppStore.axbundle initialised: failover %p, app label %@", _Failover,
                   accessibilityLocalizedString(@"application.name"));
    }
}

@end
