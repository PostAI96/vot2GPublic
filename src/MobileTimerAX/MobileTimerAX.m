#include "MTAXInternal.h"

/* The armv6 rewrite of MobileTimer.axbundle (the Clock app's accessibility bundle), loaded by
 * UIAccessibilityLoader into MobileTimer.app. This file holds the glue (the bundle's principal
 * class AXMobileTimerGlue, 3GS __text 0x19e8-0x1ac8), the app-level category on UIApplication
 * (0x1638-0x174c) and the bundle's localized-string helper (0x174c); MobileTimerAXViews.m holds
 * the rest.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up
 * (-[VOTElementManager _updateApplicationAndSpeak:] reads the application element's label): with
 * this bundle loaded it is the bundle's "app.name" string ("Clock" in English), not UIKit.axbundle's
 * generic CFBundleDisplayName/CFBundleName/bundle-id fallback ("MobileTimer"). */

@interface UIResponder : NSObject
@end

@interface UIApplication : UIResponder
@end

@interface NSObject (MTAXAppMessages)
- (void)accessibilityStartStopToggle;
- (void)pauseLapTimer:(id)sender;
- (void)startLapTimer:(id)sender;
- (void)resumeLapTimer:(id)sender;
@end

#pragma mark - NSObject (MobileTimerAppPrivateAX)

/* Empty methods on NSObject (3GS 0x162c-0x1638). They only declare the StopWatchViewController
 * actions the start/stop toggle sends; the app's own implementations override them. */
@implementation NSObject (MobileTimerAppPrivateAX)

- (void)pauseLapTimer:(id)sender {
    (void)sender;
}

- (void)startLapTimer:(id)sender {
    (void)sender;
}

- (void)resumeLapTimer:(id)sender {
    (void)sender;
}

@end

#pragma mark - UIApplication (MobileTimerUIApplicationAccessibility)

/* A plain ObjC category (not a safe category): the runtime attaches it to UIApplication when the
 * bundle loads, after UIKit.axbundle has installed its own UIApplicationAccessibility methods, so
 * this -accessibilityLabel is the one UIApplication answers with. */
@implementation UIApplication (MobileTimerUIApplicationAccessibility)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    MTAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (MobileTimer.axbundle) -> %@", label);
    return label;
}

/* The two-finger double tap: on the Stopwatch tab (index 2 of the tab bar's view controllers,
 * when there are more than 2) it presses the lap control's start/stop action for its current mode:
 * mode 2 -> pauseLapTimer:, 1 -> startLapTimer:, 3 -> resumeLapTimer: (3GS 0x164c, unsigned
 * count > 2, intValue compares). */
- (void)accessibilityStartStopToggle {
    id tabBarController = [self safeValueForKey:@"_tabBarController"];
    id viewControllers = [tabBarController safeValueForKey:@"viewControllers"];
    if ([viewControllers count] <= 2) {
        return;
    }
    if ([[tabBarController safeValueForKey:@"selectedIndex"] intValue] != 2) {
        return;
    }
    id stopwatch = [viewControllers objectAtIndex:2];
    if (![stopwatch isKindOfClass:NSClassFromString(@"StopWatchViewController")]) {
        return;
    }
    int mode = [[[stopwatch safeValueForKey:@"_lapControl"] safeValueForKey:@"mode"] intValue];
    MTAX_TRACE(@"VOT2G: Clock start/stop toggle, lap control mode %d", mode);
    if (mode == 2) {
        [stopwatch pauseLapTimer:nil];
    } else if (mode == 1) {
        [stopwatch startLapTimer:nil];
    } else if (mode == 3) {
        [stopwatch resumeLapTimer:nil];
    }
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the bundle's own
 * Accessibility.strings, found by bundle identifier. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileTimer.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXMobileTimerGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _MTAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MTAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. UIAccessibilityLoader sends +accessibilityInitializeBundle once
 * (guarded by _Failover) and +accessibilityBundles (an empty array: no framework bundles to load
 * besides the app's own). */
@interface AXMobileTimerGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileTimerGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MTAX_TRACE(@"VOT2G: +[AXMobileTimerGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MTAXInstallSafeCategory(@"WorldClockCellAccessibility");
        _MTAXInstallSafeCategory(@"LapTableCellAccessibility");
        _MTAXInstallSafeCategory(@"AlarmCellAccessibility");
        _MTAXInstallSafeCategory(@"TimeViewAccessibility");
        _MTAXInstallSafeCategory(@"DigitalClockLabelAccessibility");
        _MTAXInstallSafeCategory(@"StopwatchTimeViewAccessibility");
        _MTAXInstallSafeCategory(@"MobileTimerUILabelAccessiblity");
        _MTAXInstallSafeCategory(@"TimerTimeViewAccessibility");
        _MTAXInstallSafeCategory(@"TableViewControllerAccessibility");
        _MTAXInstallSafeCategory(@"LapControlAccessibility");
        _MTAXInstallSafeCategory(@"TimerViewControllerAccessibility");
        MTAX_TRACE(@"VOT2G: MobileTimer.axbundle initialised: failover %p, app label %@", _Failover,
                   accessibilityLocalizedString(@"app.name"));
    }
}

@end
