#ifndef MOBILEMUSICPLAYERAX_INTERNAL_H
#define MOBILEMUSICPLAYERAX_INTERNAL_H

/* Private header of the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/MobileMusicPlayer.axbundle/MobileMusicPlayer (analysis/headers_3gs/MobileMusicPlayer_axbundle.h,
 * analysis/ghidra/axbundles_tierA/MobileMusicPlayer.c). UIAccessibilityLoader loads it into the iPod app
 * (MobileMusicPlayer.app -> MobileMusicPlayer.axbundle).
 *
 * Like the 3GS bundle (otool -L: libgcc_s and libSystem only) everything else (libobjc, Foundation,
 * UIKit, UIAccessibility) is an undefined symbol that dyld resolves by flat lookup inside the app.
 * The shared headers are used for declarations only; nothing here links against them. */

#include "UIAccessibility.h"
#include "vo2g_system.h"

#define APPAX_HIDDEN __attribute__((visibility("hidden")))
#define APPAX_BUNDLE_NAME "MobileMusicPlayer.axbundle"

#ifdef __cplusplus
extern "C" {
#endif

/* POSIX calls used by the VOT2G debug trace (libSystem, two-level). */
#define APPAX_O_WRONLY 0x0001
#define APPAX_O_APPEND 0x0008
#define APPAX_O_CREAT 0x0200
extern int open(const char *path, int flags, ...);
extern long write(int fd, const void *buf, size_t nbyte); /* ssize_t */
extern int fchmod(int fd, mode_t mode);
extern const char *getprogname(void);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif

/* ---- The 3 non-ObjC exports of the 3GS bundle (nm -gU) ---- */

/* D __Failover: the AXMobileMusicPlayerGlue instance made once by +accessibilityInitializeBundle (it also
 * guards that method against running twice). Initialised data on the 3GS. */
extern id _Failover;

/* T AXMobileMusicPlayerGlueCopyProgressStringForSeconds: the iPod app's own
 * CopyProgressStringForSeconds(seconds, 0) (looked up once with UIAccessibilitySymbolWithName), or an
 * empty autoreleased string when the app lacks it. Despite "Copy", the fallback is autoreleased (3GS). */
extern NSString *AXMobileMusicPlayerGlueCopyProgressStringForSeconds(unsigned int seconds);

/* T accessibilityLocalizedString: key -> string from this bundle's Accessibility.strings
 * (identifier com.apple.MobileMusicPlayer.axbundle), or nil when the bundle cannot be found. */
extern NSString *accessibilityLocalizedString(NSString *key);

/* ---- VOT2G debug trace (not in the 3GS bundle; exports nothing) ----
 * While /var/tmp/vot2g-m5-debug exists (checked on every call, as UIKit.axbundle does), AppAXTrace
 * appends one line to /var/tmp/vot2g-m5-debug.log:
 *   <CFAbsoluteTime> <process name>[<pid>] VOT2G: <message>
 * opened O_APPEND (created 0666, so mobile apps and root daemons share it) and written with one
 * write(). Every format string passed in MUST begin with "VOT2G: " so the check script can tell
 * these CFStrings from the 3GS ones. */
#define APPAX_DEBUG_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define APPAX_DEBUG_LOG_PATH "/var/tmp/vot2g-m5-debug.log"
APPAX_HIDDEN extern BOOL AppAXDebugEnabled(void);
APPAX_HIDDEN extern void AppAXTrace(NSString *format, ...);
/* Builds the message only while the flag exists, so a trace point costs one access() otherwise. */
#define APPAX_TRACE(...) do { if (AppAXDebugEnabled()) AppAXTrace(__VA_ARGS__); } while (0)
/* VOT2G: the app label's first answer in a process is traced once (one access() per process, made
 * on that first call), so the log shows what vot was told without a line per query. */
APPAX_HIDDEN extern NSString *AppAXTraceFirstAppLabel(NSString *label);

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list of +accessibilityInitializeBundle is kept whole and in order, but each name is
 * installed only when its class exists in the process: a category not (yet) in this build is
 * skipped (and traced) instead of raising inside the app, as UIKit.axbundle did in Milestone 5. */
APPAX_HIDDEN extern void AppAXInstallSafeCategory(NSString *categoryName);

/* Body of every +[<Target>Accessibility _initializeSafeCategory]: the 3GS sends
 * [self installCategoryOnClassNamed:@"<Target>"]; VOT2G adds a trace line (installed / target class
 * missing in this process) while the debug flag exists. */
APPAX_HIDDEN extern void AppAXInstallCategoryOnClassNamed(Class category, NSString *targetClassName);

#ifdef __cplusplus
}
#endif

@interface NSString (MobileMusicPlayerAXFoundation)
+ (id)string;
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end


/* ---- Safe-category scaffolding ----
 * APPAX_DECLARE_SAFE_CATEGORY(FooAccessibility) declares the class pair; after it, write
 *   APPAX_DEFINE_SAFE_CATEGORY(FooAccessibility, @"Foo")
 *   @implementation FooAccessibility (SafeCategory) ... @end
 * which reproduces the 3GS metadata exactly: FooAccessibility (+_initializeSafeCategory only),
 * FooAccessibility_super (no methods; defined second, as in the 3GS __objc_classlist) and the category
 * holding the real methods. The check script reads
 * the target class names from the APPAX_DEFINE_SAFE_CATEGORY lines. */
#define APPAX_DECLARE_SAFE_CATEGORY(Name)                     \
    @interface Name##_super : UIAccessibilitySafeCategory    \
    @end                                                      \
    @interface Name : Name##_super                            \
    + (void)_initializeSafeCategory;                          \
    @end

#define APPAX_DEFINE_SAFE_CATEGORY(Name, TargetLiteral)       \
    @implementation Name                                      \
    + (void)_initializeSafeCategory {                         \
        AppAXInstallCategoryOnClassNamed(self, TargetLiteral); \
    }                                                         \
    @end                                                      \
    @implementation Name##_super                              \
    @end


/* ---- CoreGraphics / UIKit functions the 3GS bundle calls (flat lookups) ---- */
extern CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy);
extern NSString *UISystemRootDirectory(void);

/* ---- Selectors the categories send to the iPod app's classes, UIKit and Foundation (checked against
 * the 2G MobileMusicPlayer process by scripts/m6/check_mobilemusicplayer_ax.sh) ---- */
@interface NSObject (MobileMusicPlayerAXMessages)
- (const void *)bytes;
- (NSInteger)integerValue;
- (unsigned long long)unsignedValueForProperty:(unsigned int)property ofEntityAtIndex:(unsigned int)index;
- (int)unplayedIndicatorStyleForQuery:(id)query entityIndex:(unsigned int)index;
- (id)image;
- (void)selectCoverAtIndex:(NSInteger)index;
- (id)initWithFrame:(CGRect)frame delegate:(id)delegate;
- (void)setIsAccessibilityElement:(BOOL)flag;
- (void)setAccessibilityHint:(NSString *)hint;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLabel:(NSString *)label;
- (void)layoutSubviews;
- (void)loadView;
- (id)_overlayView;
- (void)_removeOverlayView;
- (void)_handleSingleTap;
- (void)animationDidStop:(id)animation finished:(BOOL)finished;
- (void)controlsOverlay:(id)overlay didClickMailPodcastLinkButtonForItem:(id)item;
@end

@interface UIColor : NSObject
+ (id)clearColor;
@end

/* MusicLibrary.framework's query class (flat class reference, as on the 3GS). */
@interface MLQuery : NSObject
@end

/* NSObject (AXPrivate), defined in MobileMusicPlayerAX.m: -_accessibilityReloadMediaStrings sends
 * -reloadStrings, which the cell configurations implement and NSObject answers with nothing. */
@interface NSObject (AXPrivate)
- (void)_accessibilityReloadMediaStrings;
- (void)reloadStrings;
@end

#endif /* __OBJC__ */

#endif /* MOBILEMUSICPLAYERAX_INTERNAL_H */
