#include "PreferencesAXInternal.h"

/* The armv6 rewrite of Preferences.axbundle (3GS __text 0x1320-0x22b4): accessibility for the
 * Settings app (Preferences.app), loaded into it by UIAccessibilityLoader.
 *
 * - AXPreferencesGlue is the NSPrincipalClass. +accessibilityInitializeBundle installs the bundle's
 *   12 safe categories once; +accessibilityBundles makes the loader load the accessibility bundles of
 *   AddressBookUI, TelephonyUI and Preferences.framework next, instead of those of every loaded
 *   framework.
 * - UIApplication (PreferencesAccessibilityCategory) answers the application element's label (the
 *   name vot speaks when the app comes up) from Accessibility.strings, key "app.name" ("Settings" in
 *   English), instead of UIKit.axbundle's generic answer (Preferences.app has no CFBundleDisplayName or
 *   CFBundleName, so that answer is its bundle identifier "com.apple.Preferences"). It is a plain
 *   category: the runtime attaches it when this bundle loads, after UIKit.axbundle has installed its
 *   UIApplication safe category, so this method is the one found. */

#pragma mark - AXPreferencesGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXPreferencesGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXPreferencesGlue

/* Method order follows the 3GS method list (+accessibilityInitializeBundle first; the 3GS __text has
 * +accessibilityBundles first).
 *
 * Once per process: makes the glue instance and installs the safe categories, in the 3GS order. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXPreferencesGlue allocWithZone:NULL] init];
        AppAXInstallSafeCategory(@"PINViewAccessibility");
        AppAXInstallSafeCategory(@"FailureBarViewAccessibility");
        AppAXInstallSafeCategory(@"InternationalLanguageControllerAccessibility");
        AppAXInstallSafeCategory(@"PINKeypadAccessibility");
        AppAXInstallSafeCategory(@"KeyboardControllerAccessibility");
        AppAXInstallSafeCategory(@"PSPrefTableCellAccessibility");
        AppAXInstallSafeCategory(@"RegulatoryPaneAccessibility");
        AppAXInstallSafeCategory(@"PSCarrierRejectCodePaneAccessibility");
        AppAXInstallSafeCategory(@"LegalMessagePaneAccessibility");
        AppAXInstallSafeCategory(@"SearchResultsControllerAccessibility");
        AppAXInstallSafeCategory(@"DevicePINPaneAccessibility");
        AppAXInstallSafeCategory(@"InternationalLanguageSetupControllerAccessibility");
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXPreferencesGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

/* The frameworks whose accessibility bundles the loader loads next. As on the 3GS the list ends at
 * the first framework that is not loaded (bundleWithIdentifier: returns nil, which terminates the
 * +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.TelephonyUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.preferences-framework"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 3 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end

#pragma mark - Bundle strings

/* Exported (symbol _accessibilityBundle), as on the 3GS: looked up again on every call until found.
 * noinline: the two string functions below call it, as on the 3GS, instead of inlining the look-up. */
__attribute__((noinline)) NSBundle *accessibilityBundle(void) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.Preferences.axbundle"];
    }
    return axBundle;
}

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    NSBundle *bundle = accessibilityBundle();
    if (bundle == nil) {
        return nil;
    }
    return [bundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

/* Exported (symbol _accessibilityNonLocalizedStringForKey), as on the 3GS: the regulatory texts in
 * NonLocalizedStrings.strings, read from disk on every call. */
id accessibilityNonLocalizedStringForKey(NSString *key) {
    NSBundle *bundle = accessibilityBundle();
    if (bundle == nil || key == nil) {
        return nil;
    }
    NSString *path = [bundle pathForResource:@"NonLocalizedStrings" ofType:@"strings"];
    NSDictionary *strings = [NSDictionary dictionaryWithContentsOfFile:path];
    return [strings objectForKey:key];
}

#pragma mark - UIApplication (PreferencesAccessibilityCategory)

@interface UIApplication (PreferencesAccessibilityCategory)
- (NSString *)accessibilityLabel;
@end

@implementation UIApplication (PreferencesAccessibilityCategory)

/* "Settings" (English Accessibility.strings, key app.name). VOT2G: the first answer per process is
 * traced (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"app.name"));
}

@end
