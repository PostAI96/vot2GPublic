#include "UIAInternal.h"

/* UIAccessibilityLoader finds and loads the .axbundle that matches each loaded bundle
 * (SpringBoard.app -> /System/Library/AccessibilityBundles/SpringBoard.axbundle,
 * Foo.framework -> FooFramework.axbundle), then starts the in-process AX server. UIKit calls
 * +_accessibilityStartServer / +_accessibilityStopServer when application accessibility is
 * switched on or off. Method order follows the 3GS method lists. */

static NSSet *sBlacklistedBundles = nil;

@implementation UIAccessibilityLoader

+ (void)_accessibilityStopServer {
    /* VOT2G: -accessibilityDisable is provided by UIKit.axbundle / SpringBoard.axbundle, which are
     * not on the 2G yet (Milestone 5); the 3GS code sent it unconditionally. */
    if ([UIApp respondsToSelector:@selector(accessibilityDisable)]) {
        [UIApp accessibilityDisable];
    }
}

+ (void)_accessibilityStartServer {
    NSBundle *mainBundle = [NSBundle mainBundle];
    NSLog(@"********** Loading AX for: %@ ************", [mainBundle bundleIdentifier]);

    BOOL didLoad = NO;
    NSBundle *axBundle = [self _loadAXBundleForBundle:mainBundle didLoad:&didLoad];
    for (NSBundle *bundle in [self _accessibilityBundlesForBundle:axBundle]) {
        [self _loadAXBundleForBundle:bundle didLoad:&didLoad];
    }
    (void)CFAbsoluteTimeGetCurrent(); /* 3GS timing probe; its result was never used */

    _UIAccessibilityStart([UIApp _accessibilityIsSystemWideServer] ? true : false);
    /* VOT2G: -_accessibilityInitialize comes from UIKit.axbundle (Milestone 5); without that bundle
     * the unguarded 3GS call would raise an unrecognized-selector exception in every app. */
    if ([UIApp respondsToSelector:@selector(_accessibilityInitialize)]) {
        [UIApp _accessibilityInitialize];
    }
    UIAccessibilityInstallSafeCategory(@"NSBundleAccessibility");
}

+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad {
    return [self _loadAXBundleForBundle:bundle didLoad:didLoad forceLoad:NO];
}

+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad forceLoad:(BOOL)forceLoad {
    if (didLoad != NULL) {
        *didLoad = NO;
    }
    if ([sBlacklistedBundles containsObject:[[bundle bundlePath] lastPathComponent]]) {
        return nil;
    }
    if (![bundle isLoaded] && !forceLoad) {
        return nil;
    }
    NSBundle *axBundle = [self _axBundleForBundle:bundle];
    if (axBundle != nil && ![axBundle isLoaded]) {
        Class principal = [axBundle principalClass];
        if (principal != Nil) {
            [principal accessibilityInitializeBundle];
        }
        if (![axBundle load]) {
            NSLog(@"ERROR: unable to load AX Bundle: %@", [axBundle bundlePath]);
        } else if (didLoad != NULL) {
            *didLoad = YES;
        }
    }
    return axBundle;
}

+ (NSBundle *)_axBundleForBundle:(NSBundle *)bundle {
    if (![bundle isLoaded]) {
        return nil;
    }
    NSString *path = [bundle bundlePath];
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    NSString *axName = [[path pathExtension] isEqualToString:@"framework"]
        ? [name stringByAppendingString:@"Framework"]
        : name;
    NSString *axPath = [(NSString *)_UIAccessibilityBundlesFolder()
        stringByAppendingPathComponent:[axName stringByAppendingPathExtension:(NSString *)kUIAccessibilityBundleExtension]];
    NSBundle *axBundle = [NSBundle bundleWithPath:axPath];
    if (axBundle == nil) {
        NSString *embedded = [bundle pathForResource:name ofType:(NSString *)kUIAccessibilityBundleExtension];
        if (embedded != nil) {
            axBundle = [NSBundle bundleWithPath:embedded];
        }
    }
    return axBundle;
}

+ (NSArray *)_accessibilityBundlesForBundle:(NSBundle *)bundle {
    NSArray *bundles = [[bundle principalClass] accessibilityBundles];
    if (bundles == nil) {
        NSArray *frameworks = [NSBundle allFrameworks];
        NSArray *loaded = [NSBundle allBundles];
        NSMutableArray *all = [NSMutableArray array];
        if (loaded != nil) {
            [all addObjectsFromArray:loaded];
        }
        if (frameworks != nil) {
            [all addObjectsFromArray:frameworks];
        }
        [all removeObject:[NSBundle mainBundle]];
        [all removeObject:[NSBundle bundleForClass:[UIApplication class]]];
        bundles = all;
    }
    return bundles;
}

+ (void)initialize {
    if (sBlacklistedBundles == nil) {
        NSString *path = [[NSBundle bundleWithIdentifier:@"com.apple.UIAccessibility"] pathForResource:@"BlacklistedBundles" ofType:@"plist"];
        sBlacklistedBundles = [[NSSet setWithArray:[NSArray arrayWithContentsOfFile:path]] retain];
    }
}

@end

/* Safe category on NSBundle: after any bundle loads, load its accessibility bundle too.
 * installCategoryOnClassNamed: copies this method onto NSBundle and parks NSBundle's original
 * -loadAndReturnError: on NSBundleAccessibility_super, which is what [super ...] reaches. */
@implementation NSBundleAccessibility

+ (void)_initializeSafeCategory {
    [self installCategoryOnClassNamed:@"NSBundle"];
}

@end

@implementation NSBundleAccessibility_super
@end

@implementation NSBundleAccessibility (SafeCategory)

- (BOOL)loadAndReturnError:(NSError **)error {
    BOOL loaded = [super loadAndReturnError:error];
    NSString *path = [self safeValueForKey:@"bundlePath"];
    if (path == nil || [path rangeOfString:(NSString *)kUIAccessibilityBundleExtension].location == NSNotFound) {
        BOOL didLoad = NO;
        NSBundle *axBundle = [UIAccessibilityLoader _loadAXBundleForBundle:(NSBundle *)self didLoad:&didLoad];
        if (axBundle == nil || didLoad) {
            for (NSBundle *bundle in [UIAccessibilityLoader _accessibilityBundlesForBundle:axBundle]) {
                [UIAccessibilityLoader _loadAXBundleForBundle:bundle didLoad:&didLoad];
            }
        }
    }
    return loaded;
}

@end
