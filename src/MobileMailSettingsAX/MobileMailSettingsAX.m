#include "MMSAXInternal.h"

/* The armv6 rewrite of MobileMailSettings.axbundle (3GS __text 0xcd8-0xdc0, the whole bundle: 5
 * classes, 1 category): the Mail account settings pane (on the 2G
 * /System/Library/PreferenceBundles/AccountSettings/MobileMailSettings.bundle, code in the dyld
 * shared cache). The pane's link rows ("Advanced", ...) become link elements named after their
 * button's title. The 3GS bundle has no accessibilityLocalizedString. */

extern UIAccessibilityTraits UIAccessibilityTraitLink;

@interface NSObject (MMSAXAppMessages)
- (id)titleForState:(unsigned int)state;
- (CGRect)accessibilityFrame;
@end

MMSAX_SAFE_CATEGORY_INTERFACE(AccountLinkCellAccessibility)

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. The bundle's one
 * class is in this build, so the guard never fires; it stays as protection inside Settings. */
static void _MMSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MMSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@interface AXMobileMailSettingsGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMobileMailSettingsGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MMSAX_TRACE(@"VOT2G: +[AXMobileMailSettingsGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MMSAXInstallSafeCategory(@"AccountLinkCellAccessibility");
    }
}

@end

@implementation AccountLinkCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitLink;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_linkButton"] titleForState:0];
}

/* The row's frame is its link button's. */
- (CGRect)accessibilityFrame {
    return [[self safeValueForKey:@"_linkButton"] accessibilityFrame];
}

@end

@implementation AccountLinkCellAccessibility

+ (void)_initializeSafeCategory {
    MMSAX_INSTALL_ON(@"AccountLinkCell");
}

@end

@implementation AccountLinkCellAccessibility_super
@end

