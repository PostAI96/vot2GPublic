#include "MobileSafariAXInternal.h"

/* The armv6 rewrite of MobileSafari.axbundle (3GS __text 0xc70-0x209c): accessibility for Safari
 * (MobileSafari.app), loaded into it by UIAccessibilityLoader.
 *
 * - AXMobileSafariGlue is the NSPrincipalClass. +accessibilityInitializeBundle installs the bundle's
 *   13 safe categories once; +accessibilityBundles makes the loader load the accessibility bundles of
 *   AddressBookUI, MessageUI and Preferences.framework next, instead of those of every loaded
 *   framework.
 * - Unlike the other Tier A app bundles, Safari answers the application element's label (the name vot
 *   speaks when the app comes up) with a SAFE category on UIApplication,
 *   SafariUIApplicationAccessibility: Accessibility.strings key "application.name" ("Safari" in
 *   English). installCategoryOnClassNamed: replaces the implementation UIKit.axbundle installed (its
 *   generic CFBundleDisplayName / CFBundleName / bundle-identifier answer) and parks that one on
 *   SafariUIApplicationAccessibility_super. */

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileSafari.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - SafariUIApplicationAccessibility (on UIApplication)

APPAX_DECLARE_SAFE_CATEGORY(SafariUIApplicationAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(SafariUIApplicationAccessibility, @"UIApplication")

@implementation SafariUIApplicationAccessibility (SafeCategory)

/* "Safari" (English Accessibility.strings, key application.name). VOT2G: the first answer per process
 * is traced (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"application.name"));
}

@end

#pragma mark - AXMobileSafariGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXMobileSafariGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileSafariGlue

/* Method order follows the 3GS method list (+accessibilityInitializeBundle first; the 3GS __text has
 * +accessibilityBundles first).
 *
 * Once per process: makes the glue instance and installs the safe categories, in the 3GS order. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXMobileSafariGlue allocWithZone:NULL] init];
        AppAXInstallSafeCategory(@"ThumbnailImageLayerAccessibility");
        AppAXInstallSafeCategory(@"TabLayerAccessibility");
        AppAXInstallSafeCategory(@"ReloadImageViewAccessibility");
        AppAXInstallSafeCategory(@"EllipsedTextViewAccessibility");
        AppAXInstallSafeCategory(@"AddressViewPushButtonAccessibility");
        AppAXInstallSafeCategory(@"UIToolbarButtonSafariAccessibility");
        AppAXInstallSafeCategory(@"OrientedLabelAccessibility");
        AppAXInstallSafeCategory(@"AddressViewAccessibility");
        AppAXInstallSafeCategory(@"MobileSafariUIViewAccessibility");
        AppAXInstallSafeCategory(@"SafariUIApplicationAccessibility");
        AppAXInstallSafeCategory(@"FadeViewAccessibility");
        AppAXInstallSafeCategory(@"TabDocumentAccessibility");
        AppAXInstallSafeCategory(@"BrowserControllerAccessibility");
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXMobileSafariGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

/* The frameworks whose accessibility bundles the loader loads next. As on the 3GS the list ends at
 * the first framework that is not loaded (bundleWithIdentifier: returns nil, which terminates the
 * +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.messageui"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.preferences-framework"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 3 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end
