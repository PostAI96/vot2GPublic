#include "MSTOREAXInternal.h"

/* The armv6 rewrite of MobileStore.axbundle (the iTunes Store app's accessibility bundle), loaded by
 * UIAccessibilityLoader into MobileStore.app. This file holds the app-level safe category on
 * UIApplication (3GS __text 0x93c-0x9e4), the bundle's localized-string helper (0x9e4), the
 * NSObject (AXPrivate) category (0xb50) and the glue, the principal class AXMobileStoreGlue
 * (0xb68-0xc6c).
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("iTunes Store" in English) instead of UIKit.axbundle's generic fallback
 * ("MobileStore"). */

@interface NSObject (MSTOREAXAppMessages)
- (void)accessibilityStartStopToggle;
- (void)reloadStrings;
- (void)_accessibilityReloadMediaStrings;
@end

MSTOREAX_SAFE_CATEGORY_INTERFACE(UIMobileStoreApplicationAccessibility)

#pragma mark - UIApplication (UIMobileStoreApplicationAccessibility)

@implementation UIMobileStoreApplicationAccessibility (SafeCategory)

/* The two-finger double tap (3GS 0x93c): with a movie on screen, pause it when its playbackState is
 * 1 (playing), else play it (both sent to the movie view through KVC). */
- (void)accessibilityStartStopToggle {
    id movieView = [[[self safeValueForKey:@"_activeMediaPlayer"] safeValueForKey:@"_movieController"]
        safeValueForKey:@"movieView"];
    if (movieView != nil) {
        int state = [[movieView safeValueForKey:@"playbackState"] intValue];
        MSTOREAX_TRACE(@"VOT2G: iTunes Store start/stop toggle: movie playbackState %d", state);
        [movieView safeValueForKey:(state == 1 ? @"pause" : @"play")];
    }
}

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    MSTOREAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (MobileStore.axbundle) -> %@", label);
    return label;
}

@end

@implementation UIMobileStoreApplicationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation UIMobileStoreApplicationAccessibility_super
@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileStore.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - NSObject (AXPrivate)

/* -reloadStrings is an empty default on NSObject; -_accessibilityReloadMediaStrings (sent by the
 * table-cell categories) re-runs the receiver's own -reloadStrings. */
@implementation NSObject (AXPrivate)

- (void)_accessibilityReloadMediaStrings {
    [self reloadStrings];
}

- (void)reloadStrings {
}

@end

#pragma mark - AXMobileStoreGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _MSTOREAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MSTOREAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: MediaPlayer's and iTunesStoreUI's .axbundles
 * as well (the array stops at the first framework that is not loaded). */
@interface AXMobileStoreGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileStoreGlue

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MSTOREAX_TRACE(@"VOT2G: +[AXMobileStoreGlue accessibilityInitializeBundle] in %@",
                       [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[AXMobileStoreGlue allocWithZone:NULL] init];
        _MSTOREAXInstallSafeCategory(@"UIMobileStoreApplicationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSAlbumCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSCollectionCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSTwoLineTrackCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSLoadMoreCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSTrackListCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSTrackListHeaderViewAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSDownloadCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSDownloadCellAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSItemCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSThreeLineTrackCellConfigurationAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSTrackListCopyrightFooterViewAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSDownloadProgressScrubberAccessibility");
        _MSTOREAXInstallSafeCategory(@"MSTrackListLinkCellConfigurationAccessibility");
        MSTOREAX_TRACE(@"VOT2G: MobileStore.axbundle initialised: failover %p, app label %@", _Failover,
                       accessibilityLocalizedString(@"application.name"));
    }
}


+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.iTunesStoreUI"], nil];
}
@end
