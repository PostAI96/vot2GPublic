#include "P2MMAXInternal.h"

/* The armv6 rewrite of PublishToMobileMe.axbundle (3GS __text 0xce4-0xde0, the whole bundle: 5
 * classes, 1 category): the MobileMe gallery publishing sheet Photos loads
 * (/System/Library/PublishingBundles/PublishToMobileMe.bundle, code in the 2G dyld shared cache).
 * Its header row (PosterCell) becomes an element named "MobileMe". Strings come from this bundle's
 * PublishToMobileMeAccessibility.strings table. */

P2MMAX_SAFE_CATEGORY_INTERFACE(PosterCellAccessibility)

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. The bundle's one
 * class is in this build, so the guard never fires; it stays as protection inside Photos. */
static void _P2MMAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        P2MMAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's glue. The 3GS Info.plist names the principal class AXPublishToMobileMe, which is no
 * class of this bundle; what -[NSBundle principalClass] returns then was not verified offline. */
@interface AXPublishToMobileMeGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXPublishToMobileMeGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        P2MMAX_TRACE(@"VOT2G: +[AXPublishToMobileMeGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _P2MMAXInstallSafeCategory(@"PosterCellAccessibility");
    }
}

@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the PublishToMobileMeAccessibility table. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.PublishToMobileMe.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"PublishToMobileMeAccessibility"];
}

@implementation PosterCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"mobile.me.header");
}

@end

@implementation PosterCellAccessibility

+ (void)_initializeSafeCategory {
    P2MMAX_INSTALL_ON(@"PosterCell");
}

@end

@implementation PosterCellAccessibility_super
@end
