#ifndef ASAX_INTERNAL_H
#define ASAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/AppStore.axbundle/AppStore
 * (analysis/headers_3gs/AppStore_axbundle.h, analysis/ghidra/axbundles_tierB/AppStore.c).
 *
 * Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem). Every other symbol (libobjc, Foundation,
 * UIAccessibility, AXRuntime and the host's own classes) is a flat-namespace lookup that dyld
 * resolves inside the host process (AppStore.app). The bundle therefore declares what it needs itself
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
#define ASAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define ASAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gASAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int ASAXTraceCheck(void);
#define ASAXTraceEnabled() (gASAXTraceState > 0 || (gASAXTraceState < 0 && ASAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void ASAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

#define ASAX_TRACE(...) do { if (ASAXTraceEnabled()) ASAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define ASAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        ASAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSString (ASAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

/* UIAccessibility's NSObject additions and the AX selectors the categories send or override. */
@interface NSObject (ASAXMessages)
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (NSString *)accessibilityLabel;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a category. */
#define ASAX_SAFE_CATEGORY_INTERFACE(Name) \
    @interface Name##_super : UIAccessibilitySafeCategory @end \
    @interface Name : Name##_super + (void)_initializeSafeCategory; @end


/* ---- Tier B completion (second worker): declarations the full bundle's categories use ---- */
#ifdef __cplusplus
extern "C" {
#endif
extern UIAccessibilityTraits UIAccessibilityTraitNone;
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitLink;
extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern UIAccessibilityTraits UIAccessibilityTraitPlaysSound;
extern UIAccessibilityTraits UIAccessibilityTraitStaticText;
extern UIAccessibilityTraits UIAccessibilityTraitSummaryElement;
extern UIAccessibilityTraits UIAccessibilityTraitNotEnabled;
extern UIAccessibilityTraits UIAccessibilityTraitUpdatesFrequently;
extern UIAccessibilityTraits UIAccessibilityTraitAdjustable;
extern UIAccessibilityTraits UIAccessibilityTraitHeader;
extern uint32_t UIAccessibilityScreenChangedNotification;
extern uint32_t UIAccessibilityLayoutChangedNotification;
extern uint32_t UIAccessibilityAnnouncementNotification;
extern uint32_t UIAccessibilityElementScrolledByPageNotification;
extern uint32_t UIAccessibilityValueChangedNotification;
extern void UIAccessibilityPostNotification(uint32_t notification, void *argument);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern id UIApp;
extern const CGPoint CGPointZero;
extern const CGRect CGRectZero;
extern CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy);
extern bool CGRectContainsPoint(CGRect rect, CGPoint point);
extern float rintf(float x);
#ifdef __cplusplus
}
#endif

@interface UIAccessibilityElement : NSObject
- (id)initWithAccessibilityContainer:(id)container;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityHint:(id)hint;
- (void)setAccessibilityValue:(id)value;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLanguage:(id)language;
- (void)setAccessibilityCenterPoint:(CGPoint)point;
@end

@interface NSObject (ASAXTierBMessages)
- (BOOL)isAccessibilityElement;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (CGPoint)accessibilityCenterPoint;
- (id)accessibilityValue;
- (id)accessibilityHint;
- (id)accessibilityLanguage;
- (id)accessibilityIdentification;
- (void)accessibilitySetIdentification:(id)identification;
- (void)setIsAccessibilityElement:(BOOL)flag;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityHint:(id)hint;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLanguage:(id)language;
- (id)_accessibilityInternalData;
- (void)_accessibilityReloadMediaStrings;
- (const void *)bytes;
- (NSInteger)integerValue;
- (NSUInteger)unsignedIntegerValue;
- (double)doubleValue;
- (NSUInteger)indexOfObject:(id)object;
- (id)initWithCapacity:(NSUInteger)capacity;
- (id)reverseObjectEnumerator;
- (id)allObjects;
- (id)componentsJoinedByString:(NSString *)separator;
- (id)_gsEvent;
- (id)subviews;
- (id)superview;
- (id)window;
- (BOOL)hasSuffix:(NSString *)suffix;
- (BOOL)hasPrefix:(NSString *)prefix;
@end

typedef struct __GSEvent *GSEventRef;
#ifdef __cplusplus
extern "C"
#endif
CGPoint GSEventGetLocationInWindow(GSEventRef event);

#endif /* __OBJC__ */

#endif /* ASAX_INTERNAL_H */
