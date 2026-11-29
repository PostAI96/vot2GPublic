#include "SBAXInternal.h"

/* Alerts, the lock screen's media controls and item list, the now-playing sheet, the incoming
 * call display, more status bar items, and the screen curtain view (3GS __text 0x8d20-0x9840). */

SBAX_SAFE_CATEGORY_INTERFACE(SBSlidingAlertDisplayAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAlertItemsControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAwayMediaControlsViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBUIPushButtonAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBNowPlayingAlertItemAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBNowPlayingAlertSheetAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBCallAlertDisplayAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarBluetoothBatteryViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarCallForwardingViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarVPNViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarWirelessModemViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarInWorkOutViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAwayItemsViewAccessibility)

@interface NSObject (SBAXAlertsAndAwayMessages)
- (id)initWithFrame:(CGRect)frame;
+ (id)createBottomLockBarForDisplay:(id)display;
- (void)deviceUnlockFailed;
- (void)_animateToHidingOrShowingDeviceLockFinished;
- (void)deactivateAlertItem:(id)item;
- (void)activateAlertItem:(id)item;
- (id)_createButtonWithImage:(id)image action:(SEL)action tag:(int)tag;
- (void)setVolumeSlider:(id)slider;
- (void)setRouteButton:(id)button;
- (void)ignore;
- (NSString *)_labelForAwayItem:(id)item count:(int)count;
- (void)_accessibilityRepostAlert;
@end

@interface UIApplication (ExtraAXMethods)
- (void)_accessibilityRepostAlert;
@end

@interface NSObject (SBAwayAXPrivate)
- (NSString *)_labelForAwayItem:(id)item count:(int)count;
@end

/* ---- Passcode alert: a wrong passcode re-announces the alert half a second later ---- */

@implementation SBSlidingAlertDisplayAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBSlidingAlertDisplay");
}

@end

@implementation SBSlidingAlertDisplayAccessibility_super
@end

@implementation UIApplication (ExtraAXMethods)

- (void)_accessibilityRepostAlert {
    UIAccessibilityPostNotification(UIAccessibilityAlertNotification, NULL);
}

@end

@implementation SBSlidingAlertDisplayAccessibility (SafeCategory)

- (void)deviceUnlockFailed {
    [super deviceUnlockFailed];
    [UIApp performSelector:@selector(_accessibilityRepostAlert) withObject:nil afterDelay:0.5];
}

/* The passcode keypad slid in or out. */
- (void)_animateToHidingOrShowingDeviceLockFinished {
    [super _animateToHidingOrShowingDeviceLockFinished];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- Alert items (UIAlertView-style sheets SpringBoard shows): announce the text ---- */

@implementation SBAlertItemsControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAlertItemsController");
}

@end

@implementation SBAlertItemsControllerAccessibility_super
@end

@implementation SBAlertItemsControllerAccessibility (SafeCategory)

- (void)deactivateAlertItem:(id)item {
    [super deactivateAlertItem:item];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)activateAlertItem:(id)item {
    [super activateAlertItem:item];
    id sheet = [item safeValueForKey:@"_alertSheet"];
    if ([sheet superview] != nil) {
        UIAccessibilityPostNotification(UIAccessibilityAlertNotification, [sheet accessibilityLabel]);
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* ---- Lock screen iPod controls ---- */

@implementation SBAwayMediaControlsViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAwayMediaControlsView");
}

@end

@implementation SBAwayMediaControlsViewAccessibility_super
@end

@implementation SBAwayMediaControlsViewAccessibility (SafeCategory)

- (id)initWithFrame:(CGRect)frame {
    id view = [super initWithFrame:frame];
    [[view safeValueForKey:@"_routeButton"] setAccessibilityLabel:accessibilityLocalizedString(@"routes.button")];
    [[view safeValueForKey:@"_nextButton"] setAccessibilityLabel:accessibilityLocalizedString(@"next.track.button")];
    [[view safeValueForKey:@"_prevButton"] setAccessibilityLabel:accessibilityLocalizedString(@"previous.track.button")];
    [[view safeValueForKey:@"_slider"] setAccessibilityLabel:accessibilityLocalizedString(@"volume.slider")];
    [[view safeValueForKey:@"_playPauseButton"] accessibilitySetIdentification:@"play.pause.button"];
    return view;
}

@end

/* ---- The play/pause push button says "Play" or "Pause" from the media controller ---- */

@implementation SBUIPushButtonAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"UIPushButton");
}

@end

@implementation SBUIPushButtonAccessibility_super
@end

@implementation SBUIPushButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"play.pause.button"]) {
        BOOL playing = [[[NSClassFromString(@"SBMediaController") safeValueForKey:@"sharedInstance"] safeValueForKey:@"isPlaying"]
                         boolValue];
        return accessibilityLocalizedString(playing ? @"pause.button" : @"play.button");
    }
    return [super accessibilityLabel];
}

@end

/* ---- Now-playing alert (double-click Home while music plays) ---- */

@implementation SBNowPlayingAlertItemAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBNowPlayingAlertItem");
}

@end

@implementation SBNowPlayingAlertItemAccessibility_super
@end

@implementation SBNowPlayingAlertSheetAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBNowPlayingAlertSheet");
}

@end

@implementation SBNowPlayingAlertSheetAccessibility_super
@end

@implementation SBNowPlayingAlertItemAccessibility (SafeCategory)

/* Tags 100 previous, 101 play/pause (identified, labelled by SBUIPushButton), 102 next. */
- (id)_createButtonWithImage:(id)image action:(SEL)action tag:(int)tag {
    id button = [super _createButtonWithImage:image action:action tag:tag];
    switch (tag) {
    case 100:
        [button setAccessibilityLabel:accessibilityLocalizedString(@"previous.track.button")];
        break;
    case 101:
        [button accessibilitySetIdentification:@"play.pause.button"];
        break;
    case 102:
        [button setAccessibilityLabel:accessibilityLocalizedString(@"next.track.button")];
        break;
    default:
        break;
    }
    return button;
}

@end

@implementation SBNowPlayingAlertSheetAccessibility (SafeCategory)

- (void)setVolumeSlider:(id)slider {
    [super setVolumeSlider:slider];
    [slider setAccessibilityLabel:accessibilityLocalizedString(@"volume.slider")];
}

- (void)setRouteButton:(id)button {
    [super setRouteButton:button];
    [button setAccessibilityLabel:accessibilityLocalizedString(@"routes.button")];
}

@end

/* ---- Incoming call ---- */

@implementation SBCallAlertDisplayAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBCallAlertDisplay");
}

@end

@implementation SBCallAlertDisplayAccessibility_super
@end

@implementation SBCallAlertDisplayAccessibility (SafeCategory)

+ (id)createBottomLockBarForDisplay:(id)display {
    id bar = [super createBottomLockBarForDisplay:display];
    [bar setAccessibilityLabel:accessibilityLocalizedString(@"slide.to.answer")];
    return bar;
}

/* Declining a call counts as the end of a call for the start/stop gesture's 6-second guard. */
- (void)ignore {
    [super ignore];
    AXSBPhoneCallEnded();
}

@end

/* ---- Status bar: headset battery, call forwarding, VPN, tethering, Nike+ workout ---- */

@implementation SBStatusBarBluetoothBatteryViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    float level = [[[NSClassFromString(@"SBBluetoothController") safeValueForKey:@"sharedInstance"] safeValueForKey:@"batteryLevel"]
                    floatValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"bluetooth.battery"), (double)level];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarBluetoothBatteryViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarBluetoothBatteryView");
}

@end

@implementation SBStatusBarBluetoothBatteryViewAccessibility_super
@end

@implementation SBStatusBarCallForwardingViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"call.forwarding.status.bar");
}

- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"showsIndicator"] boolValue] ? YES : NO;
}

@end

@implementation SBStatusBarCallForwardingViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarCallForwardingView");
}

@end

@implementation SBStatusBarCallForwardingViewAccessibility_super
@end

@implementation SBStatusBarVPNViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"vpn.status.bar");
}

- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"showsIndicator"] boolValue] ? YES : NO;
}

@end

@implementation SBStatusBarVPNViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarVPNView");
}

@end

@implementation SBStatusBarVPNViewAccessibility_super
@end

@implementation SBStatusBarWirelessModemViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"doubleHeightStatusText"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarWirelessModemViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarWirelessModemView");
}

@end

@implementation SBStatusBarWirelessModemViewAccessibility_super
@end

@implementation SBStatusBarInWorkOutViewAccessibility (SafeCategory)

/* "<preamble>, <status text>", the status text marked as an MM:SS duration when it has a colon. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    NSString *preamble = [self safeValueForKey:@"_durationPreamble"];
    if ([preamble length] != 0) {
        [label appendString:preamble];
    }
    NSString *text = [AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"doubleHeightStatusText"];
    NSUInteger textLength;
    NSUInteger location;
    if ([text length] == 0) {
        textLength = 0;
        location = 0;
    } else {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        location = [label length];
        textLength = [text length];
        [label appendString:text];
    }
    if (text != nil && [text rangeOfString:@":"].location != NSNotFound) {
        label = (NSMutableString *)[AXAttributedString axAttributedStringWithString:label];
        [(AXAttributedString *)label setAttribute:(id)kCFBooleanTrue
                                           forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
                                        withRange:NSMakeRange(location, textLength)];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarInWorkOutViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarInWorkOutView");
}

@end

@implementation SBStatusBarInWorkOutViewAccessibility_super
@end

/* ---- Lock screen item list (missed calls, messages, ...) ---- */

@implementation SBAwayItemsViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSArray *items = [self safeValueForKey:@"_displayedItems"];
    int count = (int)[items count];
    NSMutableString *label = [NSMutableString string];
    for (id item in items) {
        NSString *part = [self _labelForAwayItem:item count:count];
        if ([part length] != 0) {
            [label appendFormat:@"%@, ", part];
        }
        part = [item safeValueForKey:(count == 1 ? @"singletonTitle" : @"title")];
        if ([part length] != 0) {
            [label appendFormat:@"%@, ", part];
        }
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* The default for -[SBAwayItemsView _labelForAwayItem:count:] (nothing). */
@implementation NSObject (SBAwayAXPrivate)

- (NSString *)_labelForAwayItem:(id)item count:(int)count {
    (void)item; (void)count;
    return nil;
}

@end

@implementation SBAwayItemsViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAwayItemsView");
}

@end

@implementation SBAwayItemsViewAccessibility_super
@end

/* ---- The screen curtain view (made by SBVoiceOverTouchConnection) ---- */

@implementation SBVoiceOverTouchScreenCurtain

- (BOOL)ignoresMouseEvents {
    return YES;
}

@end
