#include "UIAInternal.h"

/* UIAccessibilityLoader finds and loads the .axbundle that matches each loaded bundle
 * (SpringBoard.app -> /System/Library/AccessibilityBundles/SpringBoard.axbundle,
 * Foo.framework -> FooFramework.axbundle), then starts the in-process AX server. UIKit calls
 * +_accessibilityStartServer / +_accessibilityStopServer when application accessibility is
 * switched on or off. Method order follows the 3GS method lists. */

static NSSet *sBlacklistedBundles = nil;

/* VOT2G: the OpenGLES bundle fix (not in the 3GS framework; the Voice Control SpringBoard crash on the
 * iPhone 3G, December 2026; docs/voicecontrol-313.md, "The OpenGLES bundle fix").
 *
 * On the MBX-graphics devices (iPhone 2G and 3G, iPod touch 1st and 2nd generation) Apple's OpenGLES runs
 * _eagl_init_once once per process, when the first GL context is made, and it does
 *     b = CFBundleGetBundleWithIdentifier("com.apple.opengles");
 *     CFBundleCopyResourceURL(b, "MBXGLEngine", "bundle", NULL);
 *     CFRelease(b);
 * on a bundle that Get did not retain: one over-release (iPhone 3G 3.1.3 shared cache, 0x32354314; the same
 * in the iPod touch caches and in 4.2.1). On a stock phone nothing else holds that CFBundle, so nothing
 * breaks. But the loader's walk below calls -bundlePath on every framework, and NSBundle then makes
 * OpenGLES.framework's CFBundle with CFBundleCreate and holds its only reference. When SpringBoard later
 * draws its first GL frame (Voice Control's waveform on the 3G), Apple's release frees the CFBundle under
 * NSBundle, and the next walk crashes on it.
 *
 * The fix takes one reference to that CFBundle, once per process, before the first walk, and never gives
 * it back, so Apple's one-time release takes ours instead of NSBundle's. CFBundleCreate is the call
 * NSBundle itself makes (-[NSBundle _cfBundle]); CoreFoundation keeps one CFBundle per bundle folder
 * (CFBundleCreate looks the folder up in its URL table and returns the existing one, retained), and
 * CFBundleGetBundleWithIdentifier returns that same object from its identifier table, in either order.
 * So the reference CFBundleCreate hands us is a reference on the very object NSBundle holds and Apple
 * releases. It is taken on every device: the four VOT2G devices are all MBX, and elsewhere it would only
 * keep one framework bundle (which is never unloaded) alive. The graphics stack is not touched.
 * -DUIA_OGL_FIX=0 builds without it (scripts/build_m3.sh --uia-only <file> --no-ogl-fix: the UIAccessibility
 * from before the fix, which scripts/vot2g/test_ogl_fix.py checks has none of it). */
#ifndef UIA_OGL_FIX
#define UIA_OGL_FIX 1
#endif

#if UIA_OGL_FIX
extern bool OSAtomicCompareAndSwap32Barrier(int32_t oldValue, int32_t newValue, volatile int32_t *theValue);
extern CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef allocator, const unsigned char *buffer,
                                                        CFIndex bufLen, Boolean isDirectory);

static volatile int32_t sOpenGLESBundleTaken = 0;
UIA_HIDDEN CFBundleRef UIAOpenGLESBundle = NULL; /* our reference, never released (kept here for a debugger) */

__attribute__((noinline)) static void UIATakeOpenGLESBundleReference(void) {
    if (!OSAtomicCompareAndSwap32Barrier(0, 1, &sOpenGLESBundleTaken)) {
        return; /* once per process: the server can be started again after a stop */
    }
    static const char path[] = "/System/Library/Frameworks/OpenGLES.framework";
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const unsigned char *)path, (CFIndex)(sizeof(path) - 1), true);
    CFBundleRef bundle = NULL;
    if (url != NULL) {
        bundle = CFBundleCreate(NULL, url); /* +1: the existing CFBundle, retained, or a new one */
        CFRelease(url);
    }
    UIAOpenGLESBundle = bundle;
}
#define UIA_OGL_FIX_RUN() UIATakeOpenGLESBundleReference()
#else
#define UIA_OGL_FIX_RUN() ((void)0)
#endif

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
    UIA_OGL_FIX_RUN(); /* VOT2G: before the first walk below, and before the hook (installed at the end) can walk */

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
