#include "SBAXInternal.h"

/* AXSpringBoardGlue, the bundle's NSPrincipalClass, and the status window category
 * (3GS __text 0x3a10-0x4040). UIAccessibilityLoader sends +accessibilityInitializeBundle before it
 * loads the bundle's code into SpringBoard; that registers a glue instance as the failover target
 * for ten SpringBoard classes (so a selector one of them lacks answers nil/0 instead of raising)
 * and installs all 56 safe categories. */

static BOOL _OverrideIgnoresMouseEvents = NO;

@implementation SBStatusWindowAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusWindow");
}

@end

@implementation SBStatusWindowAccessibility_super
@end

@implementation SBStatusWindowAccessibility (SafeCategory)

/* While VoiceOver hit-tests, the status window takes part even though it ignores touches. */
- (BOOL)ignoresMouseEvents {
    if (_AXSVoiceOverTouchEnabled() && _OverrideIgnoresMouseEvents) {
        return NO;
    }
    return [super ignoresMouseEvents];
}

- (id)accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    _OverrideIgnoresMouseEvents = YES;
    id result = [super _accessibilityHitTest:point withEvent:event];
    _OverrideIgnoresMouseEvents = NO;
    return result;
}

@end

id _Failover = nil;

@implementation AXSpringBoardGlue

+ (id)sharedAwayController {
    return nil;
}

+ (id)sharedInstance {
    return nil;
}

+ (id)sharedTelephonyManager {
    return nil;
}

+ (id)sharedStatusBarController {
    return nil;
}

+ (void)accessibilityInitializeBundle {
    if (_Failover != nil) {
        return;
    }
    SBAX_TRACE(@"VOT2G: +[AXSpringBoardGlue accessibilityInitializeBundle] in %@ (UIAccessibility enabled %d, VoiceOver %d)",
               [[NSBundle mainBundle] bundleIdentifier], (int)_UIAccessibilityIsEnabled(), (int)_AXSVoiceOverTouchEnabled());
    _Failover = [[self allocWithZone:NULL] init];
    [_Failover handleFailoversForClassNamed:@"SpringBoard"];
    [_Failover handleFailoversForClassNamed:@"SBStatusBarController"];
    [_Failover handleFailoversForClassNamed:@"TPLCDTextView"];
    [_Failover handleFailoversForClassNamed:@"SBUIController"];
    [_Failover handleFailoversForClassNamed:@"SBStatusBarSignalView"];
    [_Failover handleFailoversForClassNamed:@"SBAwayController"];
    [_Failover handleFailoversForClassNamed:@"SBIconController"];
    [_Failover handleFailoversForClassNamed:@"SBIconList"];
    [_Failover handleFailoversForClassNamed:@"SBPlatformController"];
    [_Failover handleFailoversForClassNamed:@"SBPowerDownController"];
    UIAccessibilityInstallSafeCategory(@"SBTPTopLockBarAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarAirPortViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarBatteryViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarBluetoothViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarCarrierViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarNoServiceViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarTimeViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarSignalViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBIconAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBApplicationIconAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAppContextHostViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SpringBoardAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusWindowAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBUIApplicationAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBUIImageViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAwayDateViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBBatteryChargingViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarProgressViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBSearchTableViewCellAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBSearchControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAlertAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBIconScrollViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarInCallViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarInWorkOutViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarWirelessModemViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBTextDisplayViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBSlidingAlertDisplayAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAlertItemsControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAwayMediaControlsViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBUIPushButtonAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBNowPlayingAlertSheetAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBNowPlayingAlertItemAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBCallAlertDisplayAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarCallForwardingViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarVPNViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBStatusBarBluetoothBatteryViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAwayItemsViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBIconListPageControlAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBDownloadingIconAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAppRatingsStarControlAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBBookmarkIconAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBTPLCDTextViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAwayViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAwayControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBPowerDownControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBIconControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBCompassRecalibrationControllerAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBCompassRecalibrationControllerWindowAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBUserNotificationAlertAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBActivationViewAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBDeviceLockKeypadAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBAlertWindowAccessibility");
    UIAccessibilityInstallSafeCategory(@"SBTelephonyManagerAccessibility");
    SBAX_TRACE(@"VOT2G: bundle initialised: failover %p, 56 safe categories installed", _Failover);
}

/* Frameworks whose own .axbundles UIAccessibilityLoader should load next. */
+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.TelephonyUI"], nil];
}

/* Failover answers (selectors a SpringBoard class might lack). */
- (BOOL)hasCapability:(id)capability {
    (void)capability;
    return NO;
}

- (void)scrollToIconListAtIndex:(int)index animate:(BOOL)animate {
    (void)index; (void)animate;
}

- (void *)_accessibilityEventTapCallback {
    return NULL;
}

- (void)_accessibilitySetEventTapCallback:(void *)callback {
    (void)callback;
}

- (NSArray *)_accessibilityRunningApplications {
    return nil;
}

- (BOOL)isOrderedFront {
    return NO;
}

- (BOOL)isLocked {
    return NO;
}

- (BOOL)isDimmed {
    return NO;
}

- (BOOL)containsIcon:(id)icon {
    (void)icon;
    return NO;
}

- (void)scrollToIconListContainingIcon:(id)icon animate:(BOOL)animate {
    (void)icon; (void)animate;
}

- (int)barsForRawDBM:(float)dbm {
    (void)dbm;
    return 0;
}

- (id)text {
    return nil;
}

- (int)headsetBatteryCapacity {
    return 0;
}

- (int)batteryCapacity {
    return 0;
}

- (id)statusBarWindow {
    return nil;
}

- (int)statusBarMode {
    return 0;
}

@end

Class AXSpringBoardGlueSBPowerDownController(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBPowerDownController");
    }
    return class;
}

Class AXSpringBoardGlueSBPlatformController(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBPlatformController");
    }
    return class;
}

Class AXSpringBoardGlueSBAwayControllerClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBAwayController");
    }
    return class;
}

Class AXSpringBoardGlueSBIconControllerClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBIconController");
    }
    return class;
}

Class AXSpringBoardGlueSBUIControllerClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBUIController");
    }
    return class;
}

Class AXSpringBoardGlueSBTelephonyManagerClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"SBTelephonyManager");
    }
    return class;
}

id AXSpringBoardGlueSharedStatusBarController(void) {
    static id object = nil;
    if (object == nil) {
        object = [NSClassFromString(@"SBStatusBarController") sharedStatusBarController];
    }
    return object;
}
