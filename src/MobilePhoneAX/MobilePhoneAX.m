#include "MobilePhoneAXInternal.h"

/* The armv6 rewrite of MobilePhone.axbundle (3GS __text 0xeb8-0x2988): accessibility for the Phone
 * app (MobilePhone.app), loaded into it by UIAccessibilityLoader.
 *
 * - AXMobilePhoneGlue is the NSPrincipalClass. +accessibilityInitializeBundle installs the bundle's
 *   21 safe categories once; +accessibilityBundles makes the loader load the accessibility bundles of
 *   AddressBookUI, TelephonyUI and PhotoLibrary next, instead of those of every loaded framework.
 * - UIApplication (UIApplicationAccessibilityMobilePhone) answers the application element's label (the
 *   name vot speaks when the app comes up) from Accessibility.strings, key "application.name"
 *   ("Phone" in English), instead of UIKit.axbundle's generic CFBundleDisplayName / CFBundleName /
 *   bundle-identifier answer. It is a plain category: the runtime attaches it when this bundle loads,
 *   after UIKit.axbundle has installed its UIApplication safe category, so this method is the one
 *   found. */

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobilePhone.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - UIApplication (UIApplicationAccessibilityMobilePhone)

@interface UIApplication (UIApplicationAccessibilityMobilePhone)
- (NSString *)accessibilityLabel;
@end

@implementation UIApplication (UIApplicationAccessibilityMobilePhone)

/* "Phone" (English Accessibility.strings, key application.name). VOT2G: the first answer per process
 * is traced (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"application.name"));
}

@end

#pragma mark - AXMobilePhoneGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXMobilePhoneGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobilePhoneGlue

/* Method order follows the 3GS method list (+accessibilityInitializeBundle first; the 3GS __text has
 * +accessibilityBundles first).
 *
 * Once per process: makes the glue instance and installs the safe categories, in the 3GS order. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXMobilePhoneGlue allocWithZone:NULL] init];
        AppAXInstallSafeCategory(@"CallSummaryHeaderViewAccessibility");
        AppAXInstallSafeCategory(@"UIPhoneThreePartButtonAccessibility");
        AppAXInstallSafeCategory(@"UITextLabelAccessibility");
        AppAXInstallSafeCategory(@"VoicemailReflectionButtonAccessibility");
        AppAXInstallSafeCategory(@"SpeedDialCellAccessibility");
        AppAXInstallSafeCategory(@"SixSquareButtonAccessibility");
        AppAXInstallSafeCategory(@"RecentCallCellAccessibility");
        AppAXInstallSafeCategory(@"InCallLCDViewAccessibility");
        AppAXInstallSafeCategory(@"DialerFieldViewAccessibility");
        AppAXInstallSafeCategory(@"DialerNameViewAccessibility");
        AppAXInstallSafeCategory(@"DialerButtonAccessibility");
        AppAXInstallSafeCategory(@"VoicemailCellAccessibility");
        AppAXInstallSafeCategory(@"VoicemailOfflineViewAccessibility");
        AppAXInstallSafeCategory(@"DialerControllerAccessibility");
        AppAXInstallSafeCategory(@"InCallControllerAccessibility");
        AppAXInstallSafeCategory(@"AudioDeviceViewAccessibility");
        AppAXInstallSafeCategory(@"PhoneApplicationAccesssibility");
        AppAXInstallSafeCategory(@"VoicemailMailboxControllerAccessibility");
        AppAXInstallSafeCategory(@"VoicemailGreetingViewAccessibility");
        AppAXInstallSafeCategory(@"VoicemailNavigationControllerAccessibility");
        AppAXInstallSafeCategory(@"AVControllerAccessibility");
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXMobilePhoneGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

/* The frameworks whose accessibility bundles the loader loads next (TelephonyUIFramework.axbundle among
 * them). As on the 3GS the list ends at the first framework that is not loaded (bundleWithIdentifier:
 * returns nil, which terminates the +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.TelephonyUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.PhotoLibrary"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 3 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end
