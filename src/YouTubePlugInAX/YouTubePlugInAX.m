#include "YTPIAXInternal.h"

/* The armv6 rewrite of YouTubePlugIn.axbundle (3GS __text 0xc84-0xda8, the whole bundle: 5 classes,
 * 1 category): the YouTube web plug-in (/System/Library/Internet Plug-Ins/YouTubePlugIn.webplugin)
 * that WebKit loads for embedded YouTube videos in Safari and Mail. Its view becomes a "play movie"
 * element. Strings come from the YouTubePluginAccessibility.strings table. */

YTPIAX_SAFE_CATEGORY_INTERFACE(YouTubePlugInViewAccessibility)

/* Unlike most bundles, __Failover here is a private zero-fill static (nm: b), not an export. */
static id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. The bundle's one
 * class is in this build, so the guard never fires; it stays as protection inside the host. */
static void _YTPIAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        YTPIAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: MediaPlayer's .axbundle too. */
@interface AXYouTubePluginGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the YouTubePluginAccessibility table. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.YouTubePlugIn.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"YouTubePluginAccessibility"];
}

@implementation AXYouTubePluginGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        YTPIAX_TRACE(@"VOT2G: +[AXYouTubePluginGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _YTPIAXInstallSafeCategory(@"YouTubePlugInViewAccessibility");
    }
}

@end

@implementation YouTubePlugInViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"youtube.play.movie.button");
}

@end

@implementation YouTubePlugInViewAccessibility

+ (void)_initializeSafeCategory {
    YTPIAX_INSTALL_ON(@"YouTubePlugInView");
}

@end

@implementation YouTubePlugInViewAccessibility_super
@end
