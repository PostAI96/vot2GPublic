#include "WSAXInternal.h"

/* The armv6 rewrite of WebSheet.axbundle (3GS __text 0xad0-0xcd8): accessibility for WebSheet.app,
 * the sheet SpringBoard opens to log in to a Wi-Fi hot spot. The whole 3GS bundle: 5 classes,
 * 2 categories.
 *
 * The app-level -accessibilityLabel is what vot speaks when the sheet comes up: Accessibility.strings
 * app.name ("WiFi Hot Spot Authentication" in English) instead of UIKit.axbundle's generic
 * CFBundleDisplayName fallback ("WebSheet"). */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);

@interface UIImage : NSObject
@end

@interface NSObject (WSAXAppMessages)
- (id)accessibilityIdentification;
- (void)terminateWithSuccess;
@end

WSAX_SAFE_CATEGORY_INTERFACE(UIWebSheetSegmentAccessibility)
WSAX_SAFE_CATEGORY_INTERFACE(UIWebSheetApplicationAccessibility)

#pragma mark - AXWebSheetGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _WSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        WSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles returns nil, so the loader falls back to
 * every loaded bundle and framework (UIAccessibilityLoader +_accessibilityBundlesForBundle:). */
@interface AXWebSheetGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXWebSheetGlue

+ (NSArray *)accessibilityBundles {
    return nil;
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        WSAX_TRACE(@"VOT2G: +[AXWebSheetGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _WSAXInstallSafeCategory(@"UIWebSheetSegmentAccessibility");
        _WSAXInstallSafeCategory(@"UIWebSheetApplicationAccessibility");
        WSAX_TRACE(@"VOT2G: WebSheet.axbundle initialised: failover %p", _Failover);
    }
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.WebSheet.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - UISegment (the back / forward segments)

@implementation UIWebSheetSegmentAccessibility

+ (void)_initializeSafeCategory {
    WSAX_INSTALL_ON(@"UISegment");
}

@end

@implementation UIWebSheetSegmentAccessibility_super
@end

@implementation UIWebSheetSegmentAccessibility (SafeCategory)

/* A segment showing the ArrowBack.png / ArrowForward.png image is the back / forward button. */
- (NSString *)accessibilityLabel {
    id info = [self safeValueForKey:@"info"];
    if ([info isKindOfClass:[UIImage class]]) {
        id identification = [info accessibilityIdentification];
        if ([identification isEqualToString:@"ArrowBack.png"]) {
            return accessibilityLocalizedString(@"back.button");
        }
        if ([identification isEqualToString:@"ArrowForward.png"]) {
            return accessibilityLocalizedString(@"forward.button");
        }
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - UIApplication

@implementation UIWebSheetApplicationAccessibility

+ (void)_initializeSafeCategory {
    WSAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation UIWebSheetApplicationAccessibility_super
@end

@implementation UIWebSheetApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    WSAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (WebSheet.axbundle) -> %@", label);
    return label;
}

/* When the sheet closes, tell vot the screen changed (focus returns to SpringBoard). */
- (void)terminateWithSuccess {
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    [super terminateWithSuccess];
}

@end
