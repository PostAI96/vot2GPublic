#include "SBAXInternal.h"

/* Home-screen icons and the status bar items (3GS __text 0x4040-0x5388): labels, traits and
 * frames VoiceOver reads for app icons, the status bar's signal, carrier, Wi-Fi/data, battery,
 * Bluetooth and clock, and a few images SpringBoard shows (lock icon, wallpaper, alarm, TTY). */

SBAX_SAFE_CATEGORY_INTERFACE(SBUIImageViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBUIApplicationAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBApplicationIconAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBIconAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarAirPortViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarBatteryViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarOperatorNameViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarCarrierViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarNoServiceViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarBluetoothViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAwayDateViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBBatteryChargingViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarTimeViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarSignalViewAccessibility)

@interface NSObject (SBAXIconsAndStatusBarMessages)
- (void)setIsShowingCloseBox:(BOOL)showing;
- (id)_accessibilityScrollAncestor;
- (void)setShowsAirPortBars:(BOOL)shows;
- (id)_accessibilityInternalData;
- (void)setIsShowingControls:(BOOL)showing;
- (id)sharedTelephonyManager;
@end

/* ---- UIImageView (SpringBoard's own images) ---- */

@implementation SBUIImageViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"UIImageView");
}

@end

@implementation SBUIImageViewAccessibility_super
@end

@implementation SBUIImageViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"LockIcon"]) {
        key = @"lock.icon.text";
    } else if ([identification isEqualToString:@"wallpaperView"]) {
        key = @"wallpaper.text";
    } else if ([identification isEqualToString:@"AlarmClock"]) {
        key = @"statusbar.alarmclock.icon";
    } else if ([identification isEqualToString:@"TTY"]) {
        key = @"statusbar.tty.icon";
    } else if ([identification isEqualToString:@"Play"]) {
        key = @"statusbar.play.icon";
    } else if ([identification isEqualToString:@"Plus"]) {
        key = @"statusbar.plus.icon";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

/* An element when it carries one of the known identifications, or SpringBoard's tag 1337. */
- (BOOL)isAccessibilityElement {
    static NSSet *validAXIDSet = nil;
    if (validAXIDSet == nil) {
        validAXIDSet = [[NSSet allocWithZone:NULL] initWithObjects:@"LockIcon", @"wallpaperView", @"AlarmClock", @"TTY",
                                                                   @"Play", @"Plus", nil];
    }
    BOOL known = [validAXIDSet containsObject:[self accessibilityIdentification]];
    if ([[self safeValueForKey:@"tag"] integerValue] == 1337 || known) {
        return YES;
    }
    return [super isAccessibilityElement] ? YES : NO;
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    NSString *identification = [self accessibilityIdentification];
    if ([identification isEqualToString:@"LockIcon"] || [identification isEqualToString:@"AlarmClock"] ||
        [identification isEqualToString:@"TTY"] || [identification isEqualToString:@"Play"] ||
        [identification isEqualToString:@"Plus"]) {
        traits |= UIAccessibilityTraitStatusBarElement;
    }
    return traits;
}

@end

/* ---- UIApplication (the application element is called "SpringBoard"'s localized name) ---- */

@implementation SBUIApplicationAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation SBUIApplicationAccessibility_super
@end

@implementation SBUIApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"application.name");
}

@end

/* ---- SBApplicationIcon: "Mail, 3 new items" / "Delete Mail" while jiggling ---- */

@implementation SBApplicationIconAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBApplicationIcon");
}

@end

@implementation SBApplicationIconAccessibility_super
@end

@implementation SBApplicationIconAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    id badge = [[self safeValueForKey:@"_badge"] safeValueForKey:@"_badge"];
    NSMutableString *label = [[[self safeValueForKey:@"displayName"] mutableCopy] autorelease];
    if ([[self safeValueForKey:@"isShowingCloseBox"] boolValue]) {
        return [NSMutableString stringWithFormat:accessibilityLocalizedString(@"delete.icon"), label];
    }
    if (badge != nil) {
        [label appendString:@", "];
        NSString *format = accessibilityLocalizedString([badge intValue] == 1 ? @"badge.format.singular" : @"badge.format.plural");
        [label appendFormat:format, badge];
    }
    return label;
}

@end

/* ---- SBIcon ---- */

@implementation SBIconAccessibility (SafeCategory)

- (void)accessibilityScrollToVisible {
}

/* The icon plus its label (9 points above when there is no badge, 6 points more in the dock),
 * or the union with the badge. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    float height = frame.size.height;
    if ([[self safeValueForKey:@"isInDock"] boolValue]) {
        height += 6.0f;
    }
    id badge = [self safeValueForKey:@"_badge"];
    if (badge != nil) {
        CGRect badgeFrame = [badge accessibilityFrame];
        frame.size.height = height;
        frame = CGRectUnion(frame, badgeFrame);
        height = frame.size.height;
    } else {
        frame.origin.y -= 9.0f;
        height += 9.0f;
    }
    frame.size.height = height;
    return frame;
}

/* While jiggling, the close box is where a double tap must land. */
- (CGPoint)accessibilityCenterPoint {
    if ([[self safeValueForKey:@"isShowingCloseBox"] boolValue]) {
        return [[self safeValueForKey:@"_closeBox"] accessibilityCenterPoint];
    }
    return [super accessibilityCenterPoint];
}

- (UIAccessibilityTraits)accessibilityTraits {
    if ([[self safeValueForKey:@"isShowingCloseBox"] boolValue]) {
        return 0;
    }
    return UIAccessibilityTraitLaunchIcon;
}

/* Dock icons always; others only on the visible page (and not hidden by the keyboard on the
 * search page). */
- (BOOL)isAccessibilityElement {
    id keyboard = [UIKeyboard activeKeyboard];
    int listIndex = [[[[self _accessibilityScrollAncestor] safeValueForKey:@"delegate"] safeValueForKey:@"_currentIconListIndex"] intValue];
    BOOL inDock = [[self safeValueForKey:@"isInDock"] boolValue];
    if (keyboard != nil) {
        BOOL outOfBounds = [keyboard _accessibilityIsFrameOutOfBounds];
        if (!outOfBounds && listIndex == -1 && inDock) {
            return outOfBounds;
        }
    }
    if (inDock) {
        return YES;
    }
    return [[[(id)AXSpringBoardGlueSBIconControllerClass() sharedInstance] safeValueForKey:@"currentIconList"] containsIcon:self];
}

- (id)_accessibilityScrollAncestor {
    return [[(id)AXSpringBoardGlueSBIconControllerClass() safeValueForKey:@"sharedInstance"] safeValueForKey:@"_scrollView"];
}

- (void)setIsShowingCloseBox:(BOOL)showing {
    [super setIsShowingCloseBox:showing];
    [[self safeValueForKey:@"_closeBox"] setIsAccessibilityElement:NO];
}

@end

@implementation SBIconAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBIcon");
}

@end

@implementation SBIconAccessibility_super
@end

/* ---- Status bar: Wi-Fi / data ---- */

@implementation SBStatusBarAirPortViewAccessibility (SafeCategory)

- (void)setShowsAirPortBars:(BOOL)shows {
    [super setShowsAirPortBars:shows];
    [[self _accessibilityInternalData] setObject:[NSNumber numberWithBool:shows] forKey:@"showsAirPortBars"];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

/* "Wi-Fi, 67 %" (or the raw RSSI with SBShowRSSI), else the data connection: GPRS, EDGE, 3G. */
- (NSString *)accessibilityLabel {
    static int showRSSI = -1;
    static int fakeBars = 0x7fffffff;
    BOOL showsAirPortBars = [[[self _accessibilityInternalData] objectForKey:@"showsAirPortBars"] boolValue];
    if (showRSSI == -1) {
        showRSSI = CFPreferencesGetAppBooleanValue(CFSTR("SBShowRSSI"), kCFPreferencesCurrentApplication, NULL);
    }
    if (showsAirPortBars) {
        int strength = [[self safeValueForKeyPath:@"signalStrength"] intValue];
        return [NSString stringWithFormat:accessibilityLocalizedString(@"status.wifi.strength"),
                                          (double)((float)strength / 3.0f * 100.0f)];
    }
    if (showRSSI != 0) {
        int strength = [[self safeValueForKeyPath:@"signalStrength"] intValue];
        return [NSString stringWithFormat:accessibilityLocalizedString(@"status.wifi.rssi.strength"), strength];
    }
    if (![[(id)AXSpringBoardGlueSBPlatformController() sharedInstance] hasCapability:(id)kGSTelephonyCapability]) {
        return nil;
    }
    if (fakeBars == 0x7fffffff) {
        fakeBars = (int)CFPreferencesGetAppIntegerValue(CFSTR("SBFakeBars"), kCFPreferencesCurrentApplication, NULL);
    }
    NSString *key;
    if (fakeBars == 2) {
        key = @"status.airport.umts";
    } else {
        if (![[AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"telephonyControllerCheckedIn"] boolValue]) {
            return nil;
        }
        switch ([[[(id)AXSpringBoardGlueSBTelephonyManagerClass() sharedTelephonyManager] safeValueForKey:@"dataConnectionType"]
                 integerValue]) {
        case 1:
            key = @"status.airport.gprs";
            break;
        case 2:
            key = @"status.airport.edge";
            break;
        case 3:
        case 4:
            key = @"status.airport.umts";
            break;
        default:
            return nil;
        }
    }
    return accessibilityLocalizedString(key);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Per-view storage for -setShowsAirPortBars: (keyed by the view, released in -dealloc). */
- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[NSMutableDictionary allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

@end

@implementation SBStatusBarAirPortViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarAirPortView");
}

@end

@implementation SBStatusBarAirPortViewAccessibility_super
@end

/* ---- Status bar: battery ---- */

@implementation SBStatusBarBatteryViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    int percent = [[[NSClassFromString(@"SBUIController") safeValueForKey:@"sharedInstance"]
                     safeValueForKey:@"curvedBatteryCapacityAsPercentage"] integerValue];
    NSMutableString *label = [NSMutableString stringWithFormat:accessibilityLocalizedString(@"status.battery.capacity"), percent];
    if ([[self safeValueForKey:@"batteryCharging"] boolValue]) {
        [label appendFormat:@". %@", accessibilityLocalizedString(@"status.battery.charging")];
    }
    if ([[self safeValueForKey:@"isOnAC"] boolValue]) {
        [label appendFormat:@". %@", accessibilityLocalizedString(@"status.battery.onAC")];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarBatteryViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarBatteryView");
}

@end

@implementation SBStatusBarBatteryViewAccessibility_super
@end

/* ---- Status bar: operator name (read through the carrier view instead) and carrier ---- */

@implementation SBStatusBarOperatorNameViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

@implementation SBStatusBarOperatorNameViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarOperatorNameView");
}

@end

@implementation SBStatusBarOperatorNameViewAccessibility_super
@end

@implementation SBStatusBarCarrierViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    id name = [[(id)AXSpringBoardGlueSBTelephonyManagerClass() sharedTelephonyManager] safeValueForKey:@"operatorName"];
    if (GSSystemHasTelephonyCapability() && name != nil) {
        name = [NSString stringWithFormat:accessibilityLocalizedString(@"network.name"), name];
    }
    return name;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarCarrierViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarCarrierView");
}

@end

@implementation SBStatusBarCarrierViewAccessibility_super
@end

/* ---- Status bar: no service ---- */

@implementation SBStatusBarNoServiceViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"errorString"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarNoServiceViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarNoServiceView");
}

@end

@implementation SBStatusBarNoServiceViewAccessibility_super
@end

/* ---- Status bar: Bluetooth ---- */

@implementation SBStatusBarBluetoothViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    NSString *key;
    switch ([[self safeValueForKey:@"btStatus"] unsignedIntValue]) {
    case 0:
        key = @"status.bluetooth.off";
        break;
    case 1:
        key = @"status.bluetooth.on";
        break;
    case 2:
        key = @"status.bluetooth.active";
        break;
    default:
        return nil;
    }
    return accessibilityLocalizedString(key);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarBluetoothViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarBluetoothView");
}

@end

@implementation SBStatusBarBluetoothViewAccessibility_super
@end

/* ---- Lock screen date view: the media controls appearing changes the layout ---- */

@implementation SBAwayDateViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAwayDateView");
}

@end

@implementation SBAwayDateViewAccessibility_super
@end

@implementation SBAwayDateViewAccessibility (SafeCategory)

- (void)setIsShowingControls:(BOOL)showing {
    [super setIsShowingControls:showing];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* ---- Charging screen battery view: "Charging, 80 %" (device: of 100; headset: of 255) ---- */

@implementation SBBatteryChargingViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *format;
    int value;
    int maximum;
    switch ([[self safeValueForKey:@"type"] unsignedIntValue]) {
    case 0:
        format = accessibilityLocalizedString(@"charging.device.battery.text");
        value = [[[(id)AXSpringBoardGlueSBUIControllerClass() sharedInstance] safeValueForKey:@"batteryCapacityAsPercentage"] intValue];
        maximum = 100;
        break;
    case 1:
        format = accessibilityLocalizedString(@"charging.headset.battery.text");
        value = [[[(id)AXSpringBoardGlueSBUIControllerClass() sharedInstance] safeValueForKey:@"headsetBatteryCapacity"] intValue];
        maximum = 255;
        break;
    default:
        /* 3GS quirk kept: a nil format and 0 / 0. */
        format = nil;
        value = 0;
        maximum = 0;
        break;
    }
    return [NSString stringWithFormat:format, (double)((float)value / (float)maximum * 100.0f)];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBBatteryChargingViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBBatteryChargingView");
}

@end

@implementation SBBatteryChargingViewAccessibility_super
@end

/* ---- Status bar: clock ---- */

@implementation SBStatusBarTimeViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits extra = UIAccessibilityTraitStatusBarElement | UIAccessibilityTraitUpdatesFrequently;
    return [super accessibilityTraits] | extra;
}

/* The time as a clock-time token, so vot reads "10:30" as a time. */
- (NSString *)accessibilityLabel {
    AXAttributedString *label = [AXAttributedString axAttributedStringWithString:[self safeValueForKey:@"time"]];
    [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenClockTime];
    return label;
}

/* An 80-point-wide box around the clock's centre (80 points tall in landscape). */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if ([[AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"statusBarOrientation"] intValue] == -90 ||
        [[AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"statusBarOrientation"] intValue] == 90) {
        frame.origin.y = frame.size.height * 0.5f - 40.0f;
        frame.size.height = 80.0f;
    } else {
        frame.origin.x = frame.size.width * 0.5f - 40.0f;
        frame.size.width = 80.0f;
    }
    return frame;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarTimeViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarTimeView");
}

@end

@implementation SBStatusBarTimeViewAccessibility_super
@end

/* ---- Status bar: signal ---- */

@implementation SBStatusBarSignalViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    int bars = [[self safeValueForKey:@"bars"] intValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(bars == 1 ? @"status.signal.bar" : @"status.signal.bars"), bars];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarSignalViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarSignalView");
}

@end

@implementation SBStatusBarSignalViewAccessibility_super
@end
