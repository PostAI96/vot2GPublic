#include "P2YTAXInternal.h"

/* The armv6 rewrite of PublishToYouTube.axbundle (3GS __text 0xa1c-0xcb0, the whole bundle: 5
 * classes, 2 categories): the YouTube publishing sheet Photos loads
 * (/System/Library/PublishingBundles/PublishToYouTube.bundle, code in the 2G dyld shared cache).
 * Category rows speak "<category>, <detail>, " and the YouTube logo image becomes a header element.
 * Strings come from the PublishToYouTubeAccessibility.strings table. */

@interface NSObject (P2YTAXAppMessages)
- (id)accessibilityIdentification;
- (BOOL)isAccessibilityElement;
@end

P2YTAX_SAFE_CATEGORY_INTERFACE(CategoryCellAccessibility)
P2YTAX_SAFE_CATEGORY_INTERFACE(UIImagePublishToYouTubeAccessibility)

/* Unlike most bundles, __Failover here is a private zero-fill static (nm: b), not an export. */
static id _Failover = nil;

#pragma mark - CategoryCell

@implementation CategoryCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<text>, <detail>, " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id detail = [[self safeValueForKey:@"detailTextLabel"] accessibilityLabel];
    id text = [[self safeValueForKey:@"textLabel"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([text length] != 0) {
        [label appendFormat:@"%@, ", text];
    }
    if ([detail length] != 0) {
        [label appendFormat:@"%@, ", detail];
    }
    return label;
}

@end

@implementation CategoryCellAccessibility

+ (void)_initializeSafeCategory {
    P2YTAX_INSTALL_ON(@"CategoryCell");
}

@end

@implementation CategoryCellAccessibility_super
@end

#pragma mark - AXPublishToYouTubeGlue

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside Photos. */
static void _P2YTAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        P2YTAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@interface AXPublishToYouTubeGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the PublishToYouTubeAccessibility table. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.PublishToYouTube.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"PublishToYouTubeAccessibility"];
}

@implementation AXPublishToYouTubeGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        P2YTAX_TRACE(@"VOT2G: +[AXPublishToYouTubeGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _P2YTAXInstallSafeCategory(@"CategoryCellAccessibility");
        _P2YTAXInstallSafeCategory(@"UIImagePublishToYouTubeAccessibility");
    }
}

@end

#pragma mark - UIImageView (the YouTube logo)

@implementation UIImagePublishToYouTubeAccessibility

+ (void)_initializeSafeCategory {
    P2YTAX_INSTALL_ON(@"UIImageView");
}

@end

@implementation UIImagePublishToYouTubeAccessibility_super
@end

@implementation UIImagePublishToYouTubeAccessibility (SafeCategory)

/* An image view whose identification names YouTube.png is an element. */
- (BOOL)isAccessibilityElement {
    id identification = [self accessibilityIdentification];
    if (identification != nil && [identification rangeOfString:@"YouTube.png"].location != NSNotFound) {
        return YES;
    }
    return [super isAccessibilityElement];
}

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    if (identification != nil && [identification rangeOfString:@"YouTube.png"].location != NSNotFound) {
        return accessibilityLocalizedString(@"youtube.header.image");
    }
    return [super accessibilityLabel];
}

@end
