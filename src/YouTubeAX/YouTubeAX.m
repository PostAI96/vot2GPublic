#include "YTAXInternal.h"

/* The armv6 rewrite of YouTube.axbundle, loaded by UIAccessibilityLoader into YouTube.app. This file
 * holds the bundle's localized-string helper (3GS __text 0xd3c), the glue, the principal class
 * AXYouTubeGlue (0xd9c-0xee8), and the app-level safe category on UIApplication (0x1268-0x1310);
 * YouTubeAXViews.m holds the rest.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * app.name ("YouTube" in English) instead of UIKit.axbundle's generic bundle-id fallback. */

@interface NSObject (YTAXAppMessages)
- (void)accessibilityStartStopToggle;
@end

YTAX_SAFE_CATEGORY_INTERFACE(YTAXUIApplication)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.YouTube.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXYouTubeGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _YTAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        YTAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of YTVideo (a selector YTVideo lacks, such
 * as -accessibilityExtendedText, answers nil instead of raising). +accessibilityBundles:
 * AddressBookUI's, MessageUI's and MediaPlayer's .axbundles as well (the array stops at the first
 * framework that is not loaded). */
@interface AXYouTubeGlue : NSObject
- (id)accessibilityExtendedText;
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXYouTubeGlue

- (id)accessibilityExtendedText {
    return nil;
}

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.messageui"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        YTAX_TRACE(@"VOT2G: +[AXYouTubeGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"YTVideo"];
        _YTAXInstallSafeCategory(@"YTControllerAccessibility");
        _YTAXInstallSafeCategory(@"YTVideoTableViewCellAccessibility");
        _YTAXInstallSafeCategory(@"YTVideoCategoryViewAccessibility");
        _YTAXInstallSafeCategory(@"YTVideoInfoTableViewCellAccessibility");
        _YTAXInstallSafeCategory(@"YTVideoAccessibility");
        _YTAXInstallSafeCategory(@"YTLoadTableViewCellAccessibility");
        _YTAXInstallSafeCategory(@"ASRatingControlAccessibility");
        _YTAXInstallSafeCategory(@"YTAXUIApplication");
        _YTAXInstallSafeCategory(@"YTVideoRelatedViewAccessibility");
        YTAX_TRACE(@"VOT2G: YouTube.axbundle initialised: failover %p, app label %@", _Failover,
                   accessibilityLocalizedString(@"app.name"));
    }
}

@end

#pragma mark - UIApplication (YTAXUIApplication)

@implementation YTAXUIApplication

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation YTAXUIApplication_super
@end

@implementation YTAXUIApplication (SafeCategory)

/* The two-finger double tap (3GS 0x1284): pause the YTController's movie view when it is playing,
 * else play it (both sent through KVC). */
- (void)accessibilityStartStopToggle {
    id movieView = [[NSClassFromString(@"YTController") safeValueForKey:@"sharedController"]
        safeValueForKey:@"_movieView"];
    BOOL playing = [[movieView safeValueForKey:@"isPlaying"] boolValue];
    YTAX_TRACE(@"VOT2G: YouTube start/stop toggle: playing %d", (int)playing);
    [movieView safeValueForKey:(playing ? @"pause" : @"play")];
}

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    YTAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (YouTube.axbundle) -> %@", label);
    return label;
}

@end
