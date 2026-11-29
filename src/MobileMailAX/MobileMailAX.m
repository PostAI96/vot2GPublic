#include "MobileMailAXInternal.h"

/* The armv6 rewrite of MobileMail.axbundle (3GS __text 0x151c-0x2390): accessibility for the Mail
 * app (MobileMail.app), loaded into it by UIAccessibilityLoader.
 *
 * - AXMobileMailGlue is the NSPrincipalClass. +accessibilityInitializeBundle registers the glue as
 *   the failover target of MailboxUid and installs the bundle's 14 safe categories once;
 *   +accessibilityBundles makes the loader load the accessibility bundles of AddressBookUI,
 *   CalendarUI, Preferences.framework and MessageUI next, instead of those of every loaded framework.
 * - UIApplication (MailAccessibilityCategory) answers the application element's label (the name vot
 *   speaks when the app comes up) from Accessibility.strings, key "app.name" ("Mail" in English),
 *   instead of UIKit.axbundle's generic CFBundleDisplayName / CFBundleName / bundle-identifier answer.
 *   It is a plain category: the runtime attaches it when this bundle loads, after UIKit.axbundle has
 *   installed its UIApplication safe category, so this method is the one found. */

#pragma mark - AXMobileMailGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXMobileMailGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileMailGlue

/* Method order follows the 3GS method list (+accessibilityInitializeBundle first; the 3GS __text has
 * +accessibilityBundles first).
 *
 * Once per process: makes the glue instance, which answers the selectors a MailboxUid lacks (the glue
 * has no instance methods of its own, so UIAccessibility's failover forwarding finds nothing there),
 * and installs the safe categories, in the 3GS order. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXMobileMailGlue allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"MailboxUid"];
        AppAXInstallSafeCategory(@"UIMailToolbarButtonAccessibility");
        AppAXInstallSafeCategory(@"PSSpecifierMailAccessibility");
        AppAXInstallSafeCategory(@"MailboxContentViewCellAccessibiity");
        AppAXInstallSafeCategory(@"MailStatusBarViewAccessibility");
        AppAXInstallSafeCategory(@"MailStatusUpdateViewAccessibility");
        AppAXInstallSafeCategory(@"MailStatusProgressBarViewAccessibility");
        AppAXInstallSafeCategory(@"MailboxTableCellAccessibility");
        AppAXInstallSafeCategory(@"UIMailSegmentAccessibility");
        AppAXInstallSafeCategory(@"AddressAtomAccessibility");
        AppAXInstallSafeCategory(@"UIMailTextLabelAccessibility");
        AppAXInstallSafeCategory(@"MessageLoadButtonAccessibility");
        AppAXInstallSafeCategory(@"MailButtonCellAccessibility");
        AppAXInstallSafeCategory(@"MailToolbarButtonAccessibility");
        AppAXInstallSafeCategory(@"AccountTableCellAccessibility");
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXMobileMailGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

/* The frameworks whose accessibility bundles the loader loads next. As on the 3GS the list ends at
 * the first framework that is not loaded (bundleWithIdentifier: returns nil, which terminates the
 * +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.calendarui"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.preferences-framework"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.messageui"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 4 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileMail.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - UIApplication (MailAccessibilityCategory)

@interface UIApplication (MailAccessibilityCategory)
- (NSString *)accessibilityLabel;
@end

@implementation UIApplication (MailAccessibilityCategory)

/* "Mail" (English Accessibility.strings, key app.name). VOT2G: the first answer per process is traced
 * (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"app.name"));
}

@end
