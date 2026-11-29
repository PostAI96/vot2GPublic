#ifndef TPAX_INTERNAL_H
#define TPAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/TelephonyUIFramework.axbundle/TelephonyUIFramework
 * (analysis/headers_3gs/TelephonyUIFramework_axbundle.h, analysis/ghidra/axbundles_tierA/TelephonyUIFramework.c).
 *
 * Like the 3GS bundle (otool -L: libAccessibility, libgcc_s, libSystem only) everything else
 * (libobjc, Foundation, UIKit, CoreGraphics, UIAccessibility, AXRuntime) is a flat-namespace lookup
 * that dyld resolves inside the host process (SpringBoard, or any process that loaded
 * TelephonyUI.framework). The bundle therefore declares what it needs itself instead of including
 * the shared UIKit headers. */

#include "vo2g_objc.h"
#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"
#include "AXRuntime.h"
#include "libAccessibility.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef uint64_t UIAccessibilityTraits;

extern int puts(const char *s);
extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *stream);

/* ---- UIAccessibility.framework (flat lookups) ---- */
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitPlaysSound;
extern UIAccessibilityTraits UIAccessibilityTraitKeyboardKey;
extern UIAccessibilityTraits UIAccessibilityTraitStaticText;

/* VOT2G: flag-gated debug trace (not in the 3GS bundle). While /var/tmp/vot2g-m5-debug exists when
 * the host process first traces, each event appends one line to /var/tmp/vot2g-m5-debug.log; the
 * flag is read once per process, so create it before the respring. Otherwise it costs one cached
 * test. Every format string starts with "VOT2G: " (scripts/m5/check_telephonyui_ax.sh whitelists
 * those CFStrings); the functions are hidden, so the bundle's exports stay exactly the 3GS set. */
#define TPAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define TPAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gTPAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int TPAXTraceCheck(void);
#define TPAXTraceEnabled() (gTPAXTraceState > 0 || (gTPAXTraceState < 0 && TPAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void TPAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern id _Failover;
#ifdef __cplusplus
}
#endif

#define TPAX_TRACE(...) do { if (TPAXTraceEnabled()) TPAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define TPAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        TPAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSObject (TPAXFoundation)
- (BOOL)isKindOfClass:(Class)aClass;
@end

@interface NSValue (TPAXFoundation)
- (CGRect)rectValue;
- (CGSize)sizeValue;
@end

@interface NSString (TPAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

@interface UIAccessibilityElement : NSObject
- (id)initWithAccessibilityContainer:(id)container;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityHint:(id)hint;
- (void)setAccessibilityFrame:(CGRect)frame;
@end

/* Selectors the categories send to TelephonyUI views and to UIAccessibility's NSObject additions
 * (checked against the 2G's TelephonyUI.framework by scripts/m5/check_telephonyui_ax.sh). */
@interface NSObject (TPAXMessages)
+ (void)accessibilityInitializeBundle;
- (BOOL)isAccessibilityElement;
- (NSString *)accessibilityLabel;
- (NSString *)accessibilityHint;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (CGPoint)accessibilityCenterPoint;
- (id)accessibilityIdentification;
- (id)accessibilityUserDefinedLabel;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (void)touchesEnded:(id)touches withEvent:(id)event;
- (id)_accessibilityInternalChildren;
- (id)_buttonForKeyAtIndex:(int)index;
- (CGRect)_rectForKey:(int)key;
- (id)window;
- (CGPoint)convertPoint:(CGPoint)point toView:(id)view;
- (CGPoint)convertWindowToDevice:(CGPoint)point;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a (SafeCategory) category. */
#define TPAX_SAFE_CATEGORY_INTERFACE(Name) \
    @interface Name##_super : UIAccessibilitySafeCategory @end \
    @interface Name : Name##_super + (void)_initializeSafeCategory; @end

TPAX_SAFE_CATEGORY_INTERFACE(TPLockTextViewAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPLockKnobViewAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPPhonePadAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPBottomLockBarAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPLCDTextViewAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPPushButtonAccessibility)
TPAX_SAFE_CATEGORY_INTERFACE(TPCallWaitingButtonAccessibility)

#endif /* __OBJC__ */

#endif /* TPAX_INTERNAL_H */
