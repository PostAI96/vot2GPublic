#ifndef WXAX_INTERNAL_H
#define WXAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/Weather.axbundle/Weather
 * (analysis/headers_3gs/Weather_axbundle.h, analysis/ghidra/axbundles_tierB/Weather.c).
 *
 * Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem). Every other symbol (libobjc, Foundation,
 * UIAccessibility, AXRuntime and the host's own classes) is a flat-namespace lookup that dyld
 * resolves inside the host process (Weather.app). The bundle therefore declares what it needs itself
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
#define WXAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define WXAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gWXAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int WXAXTraceCheck(void);
#define WXAXTraceEnabled() (gWXAXTraceState > 0 || (gWXAXTraceState < 0 && WXAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void WXAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

#define WXAX_TRACE(...) do { if (WXAXTraceEnabled()) WXAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define WXAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        WXAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSString (WXAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

/* UIAccessibility's NSObject additions and the AX selectors the categories send or override. */
@interface NSObject (WXAXMessages)
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (NSString *)accessibilityLabel;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a category. */
#define WXAX_SAFE_CATEGORY_INTERFACE(Name) \
    @interface Name##_super : UIAccessibilitySafeCategory @end \
    @interface Name : Name##_super + (void)_initializeSafeCategory; @end


/* ---- Tier B completion (second worker): what the full bundle's categories use ---- */
#ifdef __cplusplus
extern "C" {
#endif
extern UIAccessibilityTraits UIAccessibilityTraitNone;
extern UIAccessibilityTraits UIAccessibilityTraitLink;
extern UIAccessibilityTraits UIAccessibilityTraitSummaryElement;
extern uint32_t UIAccessibilityScreenChangedNotification;
extern uint32_t UIAccessibilityLayoutChangedNotification;
extern uint32_t UIAccessibilityElementScrolledByPageNotification;
extern void UIAccessibilityPostNotification(uint32_t notification, void *argument);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern CFStringRef UIAccessibilityTokenDate;
extern id UIApp;
extern const CGPoint CGPointZero;
extern CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy);
extern CFStringRef CFDateFormatterCreateStringWithDate(CFAllocatorRef allocator, CFDateFormatterRef formatter, CFTypeRef date);
/* T _accessibilityWeatherStateForKey: an icon key ("sun", "rain&snow", ...) -> its localized
 * description, or "" when the key is unknown. */
extern NSString *accessibilityWeatherStateForKey(NSString *key);
extern const int _AXMaxIconIndex;
#ifdef __cplusplus
}
#endif

@interface UIAccessibilityElement : NSObject
- (id)initWithAccessibilityContainer:(id)container;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityCenterPoint:(CGPoint)point;
@end

@interface AXAttributedString : NSString
+ (id)axAttributedStringWithString:(NSString *)string;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
@end

@interface NSObject (WXAXCategoryMessages)
- (BOOL)isAccessibilityElement;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (CGPoint)accessibilityCenterPoint;
- (id)accessibilityIdentification;
- (id)_accessibilityChildren;
- (BOOL)_accessibilityIsHidden;
- (id)_accessibilityScrollStatus;
- (id)_accessibilityLabelForCityViewId:(int)viewId;
- (CGRect)_accessibilityFrameForCityViewId:(int)viewId;
- (UIAccessibilityTraits)_accessibilityTraitsForCityViewId:(int)viewId;
- (CGPoint)_accessibilityCenterPointForCityViewId:(int)viewId;
- (id)_accessibilityDayText:(int)viewId;
- (id)_formatTemperature:(id)temperature celsius:(BOOL)celsius;
- (void)_updateWeatherDisplayForCity:(id)city;
- (void)_widgetSwitchedToBack:(BOOL)back;
- (CGPoint)offset;
- (BOOL)isEqual:(id)object;
- (const void *)bytes;
- (BOOL)hasSuffix:(NSString *)suffix;
@end

@interface NSDate (WXAXFoundation)
+ (id)date;
@end

#endif /* __OBJC__ */

#endif /* WXAX_INTERNAL_H */
