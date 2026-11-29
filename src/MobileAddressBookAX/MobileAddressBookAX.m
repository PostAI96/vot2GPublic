#include "MobileAddressBookAXInternal.h"

/* The armv6 rewrite of MobileAddressBook.axbundle (3GS __text 0xd38-0xe5c), the whole bundle: one glue
 * class and one category.
 *
 * - AXMobileAddressBookGlue is the NSPrincipalClass. UIAccessibilityLoader sends it
 *   +accessibilityInitializeBundle when it loads the bundle into the Contacts app, then loads the
 *   accessibility bundles of the frameworks +accessibilityBundles names (AddressBookUI, PhotoLibrary)
 *   instead of those of every loaded framework.
 * - UIApplication (MailAccessibilityCategory) (the 3GS category name, copied from the Mail bundle)
 *   answers the application element's label (the name vot speaks when the app comes up) from
 *   Accessibility.strings, key "app.name" ("Contacts" in English), instead of UIKit.axbundle's generic
 *   CFBundleDisplayName / CFBundleName / bundle-identifier answer. It is a plain category: the runtime
 *   attaches it when this bundle loads, after UIKit.axbundle has installed its UIApplication safe
 *   category, so this method is the one found. */

#pragma mark - AXMobileAddressBookGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXMobileAddressBookGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileAddressBookGlue

/* Once per process: makes the glue instance. The 3GS bundle installs no safe category and registers
 * no failover; _Failover only marks the bundle initialised. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXMobileAddressBookGlue allocWithZone:NULL] init];
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXMobileAddressBookGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

/* The frameworks whose accessibility bundles the loader loads next. As on the 3GS the list ends at
 * the first framework that is not loaded (bundleWithIdentifier: returns nil, which terminates the
 * +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.PhotoLibrary"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 2 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileAddressBook.axbundle"];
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

/* "Contacts" (English Accessibility.strings, key app.name). VOT2G: the first answer per process is
 * traced (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"app.name"));
}

@end
