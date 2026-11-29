#ifndef MPFAX_INTERNAL_H
#define MPFAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/MediaPlayerFramework.axbundle/MediaPlayerFramework
 * (analysis/headers_3gs/MediaPlayerFramework_axbundle.h, analysis/ghidra/axbundles_tierB/MediaPlayerFramework.c).
 *
 * Linking follows the 3GS bundle (otool -L: UIKit, GraphicsServices, libgcc_s, libSystem). Every other symbol (libobjc, Foundation,
 * UIAccessibility, AXRuntime and the host's own classes) is a flat-namespace lookup that dyld
 * resolves inside the host process (any process that loaded MediaPlayer.framework: the iPod app, Videos, YouTube, the iTunes Store, Voice Memos). The bundle therefore declares what it needs itself
 * instead of including the shared UIKit headers. */

#include "vo2g_objc.h"
#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef uint64_t UIAccessibilityTraits;

extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *stream);

/* VOT2G: flag-gated debug trace (not in the 3GS bundle). While /var/tmp/vot2g-m5-debug exists when
 * the host process first traces, each event appends one line to /var/tmp/vot2g-m5-debug.log; the
 * flag is read once per process, so create it before launching the app. Otherwise it costs one
 * cached test. Every format string starts with "VOT2G: " (the check script whitelists those
 * CFStrings); the functions are hidden, so the bundle's exports stay exactly the 3GS set. */
#define MPFAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define MPFAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gMPFAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int MPFAXTraceCheck(void);
#define MPFAXTraceEnabled() (gMPFAXTraceState > 0 || (gMPFAXTraceState < 0 && MPFAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void MPFAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

#define MPFAX_TRACE(...) do { if (MPFAXTraceEnabled()) MPFAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define MPFAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        MPFAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSString (MPFAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

/* UIAccessibility's NSObject additions and the AX selectors the categories send or override. */
@interface NSObject (MPFAXMessages)
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (NSString *)accessibilityLabel;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a category. */
#define MPFAX_SAFE_CATEGORY_INTERFACE(Name) \
    @interface Name##_super : UIAccessibilitySafeCategory @end \
    @interface Name : Name##_super + (void)_initializeSafeCategory; @end

#endif /* __OBJC__ */

#endif /* MPFAX_INTERNAL_H */
