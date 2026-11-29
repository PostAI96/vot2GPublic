#include "MobileMusicPlayerAXInternal.h"

/* The armv6 rewrite of MobileMusicPlayer.axbundle (3GS __text 0x1638-0x34cc): accessibility for the
 * iPod app (MobileMusicPlayer.app), loaded into it by UIAccessibilityLoader.
 *
 * - AXMobileMusicPlayerGlue is the NSPrincipalClass. +accessibilityInitializeBundle installs the
 *   bundle's 31 safe categories once; +accessibilityBundles makes the loader load the accessibility
 *   bundles of MediaPlayer and Preferences.framework next, instead of those of every loaded framework.
 * - UIApplication (UIApplicationAccessibilityMobilePhone) (the 3GS category name, copied from the Phone
 *   bundle) answers the application element's label (the name vot speaks when the app comes up) from
 *   Accessibility.strings, key "application.name" ("iPod" in English), instead of UIKit.axbundle's
 *   generic CFBundleDisplayName / CFBundleName / bundle-identifier answer, and implements the
 *   application's start/stop toggle (play/pause through MPAVController). It is a plain category: the
 *   runtime attaches it when this bundle loads, after UIKit.axbundle has installed its UIApplication
 *   safe category, so these methods are the ones found. */

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS; noinline so callers call it, as there. */
__attribute__((noinline)) NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileMusicPlayer.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - UIApplication (UIApplicationAccessibilityMobilePhone)

@interface UIApplication (UIApplicationAccessibilityMobilePhone)
- (void)accessibilityStartStopToggle;
- (NSString *)accessibilityLabel;
@end

@implementation UIApplication (UIApplicationAccessibilityMobilePhone)

/* Method order follows the 3GS method list (the 3GS __text has -accessibilityLabel first). */

/* Play / pause (VoiceOver's two-finger double tap, action 2011 on the application element):
 * [[MPAVController sharedInstance] togglePlayback], both sent through -safeValueForKey: (the class is
 * looked up by name; nothing happens when it is missing). VOT2G: traced, so a phone test can see the
 * action arrive. */
- (void)accessibilityStartStopToggle {
    id controllerClass = NSClassFromString(@"MPAVController");
    id controller = [controllerClass safeValueForKey:@"sharedInstance"];
    APPAX_TRACE(@"VOT2G: %s: -[UIApplication accessibilityStartStopToggle] -> [MPAVController sharedInstance] %p, "
                @"sending togglePlayback", APPAX_BUNDLE_NAME, controller);
    [controller safeValueForKey:@"togglePlayback"];
}

/* "iPod" (English Accessibility.strings, key application.name). VOT2G: the first answer per process
 * is traced (AppAXTraceFirstAppLabel returns its argument). */
- (NSString *)accessibilityLabel {
    return AppAXTraceFirstAppLabel(accessibilityLocalizedString(@"application.name"));
}

@end

#pragma mark - AXMobileMusicPlayerGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

@interface AXMobileMusicPlayerGlue : NSObject {
    NSMutableDictionary *_queryIndices;
}
+ (void)accessibilityInitializeBundle;
+ (id)sharedGlue;
+ (NSArray *)accessibilityBundles;
@end

@implementation NSObject (AXPrivate)

/* Method order follows the 3GS method list (the 3GS __text has -reloadStrings first). */

- (void)_accessibilityReloadMediaStrings {
    [self reloadStrings];
}

/* Empty default, so -_accessibilityReloadMediaStrings is safe to send to any object. */
- (void)reloadStrings {
}

@end

@implementation AXMobileMusicPlayerGlue

/* Method order follows the 3GS method list (the 3GS __text has +sharedGlue, +accessibilityBundles,
 * +accessibilityInitializeBundle).
 *
 * Once per process: makes the glue instance and installs the safe categories, in the 3GS order. */
+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        _Failover = [[AXMobileMusicPlayerGlue allocWithZone:NULL] init];
        AppAXInstallSafeCategory(@"FlipperButtonAccessibility");
        AppAXInstallSafeCategory(@"MediaTableCellAccessibility");
        AppAXInstallSafeCategory(@"MusicCoverFlowPlayIndicatorAccessibility");
        AppAXInstallSafeCategory(@"BackOfAlbumCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"AudioBookCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"HyperlinkCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"PodcastCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"GroupCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"SongCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"SimpleCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"PlaylistCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"AlbumCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"TelevisionCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"UserMessageViewAccessibility");
        AppAXInstallSafeCategory(@"PlaybackTitlesViewAccessibility");
        AppAXInstallSafeCategory(@"MusicVideoCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"MediaActionButtonsCellAccessibility");
        AppAXInstallSafeCategory(@"TableViewControllerAccessibility");
        AppAXInstallSafeCategory(@"CellConfigurationCacheAccessibility");
        AppAXInstallSafeCategory(@"NowPlayingNavigationButtonAccessibility");
        AppAXInstallSafeCategory(@"UIIPodPushButtonAccessibility");
        AppAXInstallSafeCategory(@"MovieCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"MusicCoverFlowViewAccessibility");
        AppAXInstallSafeCategory(@"DetailedCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"MusicLibraryCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"DetailedSearchResultCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"NowPlayingPortraitInfoOverlayAccessibility");
        AppAXInstallSafeCategory(@"NowPlayingPortraitViewControllerAccessibility");
        AppAXInstallSafeCategory(@"NowPlayingAlbumFrontViewControllerAccessibility");
        AppAXInstallSafeCategory(@"SimpleGroupCellConfigurationAccessibility");
        AppAXInstallSafeCategory(@"GeniusGridViewAccessibility");
        APPAX_TRACE(@"VOT2G: %s loaded in %@: +[AXMobileMusicPlayerGlue accessibilityInitializeBundle] done",
                    APPAX_BUNDLE_NAME, [[NSBundle mainBundle] bundleIdentifier]);
    }
}

+ (id)sharedGlue {
    return _Failover;
}

/* The frameworks whose accessibility bundles the loader loads next. As on the 3GS the list ends at
 * the first framework that is not loaded (bundleWithIdentifier: returns nil, which terminates the
 * +arrayWithObjects: list). */
+ (NSArray *)accessibilityBundles {
    NSArray *bundles = [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"],
                                                 [NSBundle bundleWithIdentifier:@"com.apple.preferences-framework"], nil];
    APPAX_TRACE(@"VOT2G: %s +accessibilityBundles: %u of 2 framework bundles found", APPAX_BUNDLE_NAME,
                (unsigned)[bundles count]);
    return bundles;
}

@end

#pragma mark - AXMobileMusicPlayerGlueCopyProgressStringForSeconds

typedef NSString *(*AXMMPCopyProgressStringForSecondsFn)(unsigned int seconds, int flag);

/* Exported, as on the 3GS. The app's CopyProgressStringForSeconds is looked up once by name; the 3GS
 * passes 0 as its second argument. */
NSString *AXMobileMusicPlayerGlueCopyProgressStringForSeconds(unsigned int seconds) {
    static AXMMPCopyProgressStringForSecondsFn fp = NULL;
    if (fp == NULL) {
        fp = (AXMMPCopyProgressStringForSecondsFn)UIAccessibilitySymbolWithName((CFStringRef)@"CopyProgressStringForSeconds");
        if (fp == NULL) {
            return [NSString string];
        }
    }
    return fp(seconds, 0);
}
