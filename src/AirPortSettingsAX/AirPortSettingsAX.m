#include "APSAXInternal.h"

/* The armv6 rewrite of AirPortSettings.axbundle (3GS __text 0x8e0-0xc2c, the whole bundle: 5 classes,
 * 2 categories): accessibility for the Wi-Fi pane, /System/Library/PreferenceBundles/
 * AirPortSettings.bundle (on the 2G its code is in the dyld shared cache). NSBundleAccessibility
 * loads it into Settings when the pane's bundle loads.
 *
 * What it covers: the network rows (WFTableCell: one element per row, "<name>. secure network.
 * signal strength N percent", hint "select to join"; the "Other..." row keeps its plain title) and
 * a layout-change notification when the network table is enabled or disabled.
 *
 * Cost per AX query (for the Wi-Fi password lag investigation): -accessibilityTableViewCellText
 * does 4 KVC reads, 2 localized-string lookups and 2 -stringWithFormat: per row; -accessibilityHint
 * 2 KVC reads. Nothing here runs on a keystroke, walks subviews or builds an element list, and
 * neither category touches the password field. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitButton;

@interface NSObject (APSAXAppMessages)
- (NSInteger)integerValue;
- (BOOL)_accessibilityIsOtherCell;
- (UIAccessibilityTraits)accessibilityTraits;
- (void)_enableTable:(id)enable;
- (id)accessibilityTableViewCellText;
@end

APSAX_SAFE_CATEGORY_INTERFACE(WFTableCellAccessibility)
APSAX_SAFE_CATEGORY_INTERFACE(APNetworksControllerAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.AirPortSettings.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXAirportSettings (the glue)

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside Settings. */
static void _APSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        APSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass (the 3GS spells it AXAirportSettings). */
@interface AXAirportSettings : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXAirportSettings

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        APSAX_TRACE(@"VOT2G: +[AXAirportSettings accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _APSAXInstallSafeCategory(@"WFTableCellAccessibility");
        _APSAXInstallSafeCategory(@"APNetworksControllerAccessibility");
        APSAX_TRACE(@"VOT2G: AirPortSettings.axbundle initialised: failover %p, 2 safe categories", _Failover);
    }
}

@end

#pragma mark - WFTableCell (a network row)

@implementation WFTableCellAccessibility

+ (void)_initializeSafeCategory {
    APSAX_INSTALL_ON(@"WFTableCell");
}

@end

@implementation WFTableCellAccessibility_super
@end

@implementation WFTableCellAccessibility (SafeCategory)

/* The row itself is not an element; UIKit.axbundle's table-cell element speaks
 * -accessibilityTableViewCellText. */
- (BOOL)isAccessibilityElement {
    return NO;
}

/* The "Other..." row has no signal: its strength view's _bars is negative. */
- (BOOL)_accessibilityIsOtherCell {
    return [[[self safeValueForKey:@"_signalStrengthView"] safeValueForKey:@"_bars"] integerValue] < 0;
}

/* Network rows are not buttons. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ((traits & UIAccessibilityTraitButton) != 0) {
        traits ^= UIAccessibilityTraitButton;
    }
    return traits;
}

/* "<network>. <secure network | unsecure network>. <signal strength>", the strength being
 * bars * 100 / 3 (integer division, 3GS 0xb10) formatted as a float through the wifi.strength
 * string. The "Other..." row keeps its plain title. */
- (id)accessibilityTableViewCellText {
    NSInteger bars = [[[self safeValueForKey:@"_signalStrengthView"] safeValueForKey:@"_bars"] integerValue];
    if ([self _accessibilityIsOtherCell]) {
        return [[self safeValueForKey:@"titleTextLabel"] accessibilityLabel];
    }
    id name = [[self safeValueForKey:@"titleTextLabel"] accessibilityLabel];
    BOOL secure = [[self safeValueForKey:@"_cellShowsLock"] boolValue];
    NSString *security = accessibilityLocalizedString(secure ? @"secure.network" : @"unsecure.network");
    float strength = (float)(bars * 100 / 3);
    NSString *signal = [NSString stringWithFormat:accessibilityLocalizedString(@"wifi.strength"), (double)strength];
    return [NSString stringWithFormat:@"%@. %@. %@", name, security, signal];
}

- (NSString *)accessibilityHint {
    if ([self _accessibilityIsOtherCell]) {
        return nil;
    }
    return accessibilityLocalizedString(@"select.to.join");
}

@end

#pragma mark - APNetworksController

@implementation APNetworksControllerAccessibility

+ (void)_initializeSafeCategory {
    APSAX_INSTALL_ON(@"APNetworksController");
}

@end

@implementation APNetworksControllerAccessibility_super
@end

@implementation APNetworksControllerAccessibility (SafeCategory)

/* The network list is enabled or disabled (Wi-Fi switched on or off): the layout changed. */
- (void)_enableTable:(id)enable {
    [super _enableTable:enable];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
