#include "WMSAXInternal.h"

/* The armv6 rewrite of WirelessModemSettings.axbundle (3GS __text 0xab4-0xd80, the whole bundle:
 * 5 classes, 1 category): the Internet Tethering pane of Settings
 * (/System/Library/PreferenceBundles/WirelessModemSettings.bundle, present on the 2G). Its setup
 * cell speaks its title and every setup step as one element. */

@interface NSObject (WMSAXAppMessages)
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id *)stackbuf count:(NSUInteger)len;
@end

WMSAX_SAFE_CATEGORY_INTERFACE(TetheringSetupTableCellAccessibility)

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. The bundle's one
 * class is in this build, so the guard never fires; it stays as protection inside Settings. */
static void _WMSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        WMSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@interface AXWirelessModemSettingsGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.WirelessModemSettings.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

@implementation AXWirelessModemSettingsGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        WMSAX_TRACE(@"VOT2G: +[AXWirelessModemSettingsGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _WMSAXInstallSafeCategory(@"TetheringSetupTableCellAccessibility");
    }
}

@end

@implementation TetheringSetupTableCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<title>, <step label>, <step label>, ..." over the cell's _setupSteps (an array of arrays of
 * labels), each part only when non-empty. */
- (NSString *)accessibilityLabel {
    id title = [[self safeValueForKey:@"_title"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([title length] != 0) {
        [label appendFormat:@"%@, ", title];
    }
    for (id step in [self safeValueForKey:@"_setupSteps"]) {
        for (id part in step) {
            id text = [part accessibilityLabel];
            if ([text length] != 0) {
                [label appendFormat:@"%@, ", text];
            }
        }
    }
    return label;
}

@end

@implementation TetheringSetupTableCellAccessibility

+ (void)_initializeSafeCategory {
    WMSAX_INSTALL_ON(@"TetheringSetupTableCell");
}

@end

@implementation TetheringSetupTableCellAccessibility_super
@end
