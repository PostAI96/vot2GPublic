#ifndef STKAX_INTERNAL_H
#define STKAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/Stocks.axbundle/Stocks
 * (analysis/headers_3gs/Stocks_axbundle.h, analysis/ghidra/axbundles_tierB/Stocks.c).
 *
 * Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem). Every other symbol (libobjc, Foundation,
 * UIAccessibility, AXRuntime and the host's own classes) is a flat-namespace lookup that dyld
 * resolves inside the host process (Stocks.app). The bundle therefore declares what it needs itself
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
#define STKAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define STKAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gSTKAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int STKAXTraceCheck(void);
#define STKAXTraceEnabled() (gSTKAXTraceState > 0 || (gSTKAXTraceState < 0 && STKAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void STKAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

#define STKAX_TRACE(...) do { if (STKAXTraceEnabled()) STKAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define STKAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        STKAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSString (STKAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

/* UIAccessibility's NSObject additions and the AX selectors the categories send or override. */
@interface NSObject (STKAXMessages)
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (NSString *)accessibilityLabel;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a category. */
#define STKAX_SAFE_CATEGORY_INTERFACE(Name) \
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

@interface NSObject (STKAXTierBMessages)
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
extern "C" {
#endif
CGPoint GSEventGetLocationInWindow(GSEventRef event);
extern CFStringRef UIAccessibilityTokenNumber;
/* WebKit's localizer (flat lookup, as on the 3GS): the WebKit-bundle string for an English key. */
extern NSString *WebLocalizedString(void *bundle, const char *key);
/* T __textForStockValue: "<date or time>, <value>" for one graph sample (a 24-byte record: double
 * time, double value, ...), the time shifted by -secondsFromGMT; "h:mm a" for the one-day interval,
 * "MMMM d, YY" otherwise. */
extern NSString *_textForStockValue(const void *value, int interval, int secondsFromGMT);
extern id AXStocksGlueSharedStocksController(void);
#ifdef __cplusplus
}
#endif

@interface AXAttributedString : NSString
+ (id)axAttributedStringWithString:(NSString *)string;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
@end
@interface UILabel : NSObject
@end
@interface NSDateFormatter : NSObject
- (void)setDateFormat:(NSString *)format;
- (NSString *)stringFromDate:(id)date;
@end
@interface NSDate (STKAXFoundation)
+ (id)dateWithTimeIntervalSince1970:(double)seconds;
@end
@interface NSCharacterSet (STKAXFoundation)
+ (id)decimalDigitCharacterSet;
@end
@interface NSObject (STKAXStocksMessages)
- (int)orientation;
- (const void *)stockValues;
- (NSInteger)secondsFromGMT;
- (id)allTouches;
- (CGPoint)locationInView:(id)view;
- (id)text;
- (BOOL)isHidden;
- (NSRange)rangeOfCharacterFromSet:(id)set;
- (NSString *)stringByAppendingString:(NSString *)string;
- (NSString *)stringByAppendingFormat:(NSString *)format, ...;
- (id)_accessibilityChildren;
- (id)_accessibilityButtonForDetailView:(BOOL)next;
- (void)clearData;
- (void)layoutSubviews;
- (void)didRotateToInterfaceOrientation:(int)orientation;
- (void)_setShowingLoadingStatus:(BOOL)showing;
- (void)switchPagesLeft:(BOOL)left;
- (void)_hideStockPickerAnimationDidStop:(id)animation;
- (void)_showStockPickerAnimationDidStop:(id)animation;
- (void)animationDidStop:(id)animation finished:(BOOL)finished;
- (void)touchesMoved:(id)touches withEvent:(id)event;
- (id)formattedChangePercent:(BOOL)percent;
+ (id)formattedStringForString:(id)string fractionDigits:(unsigned int)digits percentStyle:(BOOL)percentStyle;
@end

#endif /* __OBJC__ */

#endif /* STKAX_INTERNAL_H */
