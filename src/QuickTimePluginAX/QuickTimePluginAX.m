#include "QTPAXInternal.h"

/* The armv6 rewrite of "QuickTime Plugin.axbundle" (3GS __text 0xc60-0xd94, the whole bundle: 5
 * classes, 1 category): the QuickTime web plug-in (/System/Library/Internet Plug-Ins/QuickTime
 * Plugin.webplugin) that WebKit loads for embedded audio and video in Safari and Mail. Its view
 * becomes a "play" button. Strings come from the AccessibilityQuickTimePlugin.strings table. */

extern UIAccessibilityTraits UIAccessibilityTraitButton;

QTPAX_SAFE_CATEGORY_INTERFACE(FigPluginViewAccessibility)

/* Unlike most bundles, __Failover here is a private zero-fill static (nm: b), not an export. */
static id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. The bundle's one
 * class is in this build, so the guard never fires; it stays as protection inside the host. */
static void _QTPAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        QTPAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: MediaPlayer's .axbundle too. */
@interface AXQuicktimePluginGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the AccessibilityQuickTimePlugin table. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.QuickTime Plugin.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"AccessibilityQuickTimePlugin"];
}

@implementation AXQuicktimePluginGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        QTPAX_TRACE(@"VOT2G: +[AXQuicktimePluginGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _QTPAXInstallSafeCategory(@"FigPluginViewAccessibility");
    }
}

@end

@implementation FigPluginViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"quicktime.play.button");
}

@end

@implementation FigPluginViewAccessibility

+ (void)_initializeSafeCategory {
    QTPAX_INSTALL_ON(@"FigPluginView");
}

@end

@implementation FigPluginViewAccessibility_super
@end
