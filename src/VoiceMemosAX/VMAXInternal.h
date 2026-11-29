#ifndef VMAX_INTERNAL_H
#define VMAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/VoiceMemos.axbundle/VoiceMemos
 * (analysis/headers_3gs/VoiceMemos_axbundle.h, analysis/ghidra/axbundles_tierB/VoiceMemos.c).
 *
 * Linking follows the 3GS bundle (otool -L: libgcc_s, libSystem). Every other symbol (libobjc, Foundation,
 * UIAccessibility, AXRuntime and the host's own classes) is a flat-namespace lookup that dyld
 * resolves inside the host process (VoiceMemos.app). The bundle therefore declares what it needs itself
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
#define VMAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define VMAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gVMAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int VMAXTraceCheck(void);
#define VMAXTraceEnabled() (gVMAXTraceState > 0 || (gVMAXTraceState < 0 && VMAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void VMAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

#define VMAX_TRACE(...) do { if (VMAXTraceEnabled()) VMAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this process. */
#define VMAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        VMAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

@interface NSString (VMAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

/* UIAccessibility's NSObject additions and the AX selectors the categories send or override. */
@interface NSObject (VMAXMessages)
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (id)safeValueForKey:(NSString *)key;
- (void)handleFailoversForClassNamed:(NSString *)className;
- (NSString *)accessibilityLabel;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a category. */
#define VMAX_SAFE_CATEGORY_INTERFACE(Name) \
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

/* UIKit's class is 8 bytes on 3.1.3 (2G dump: _storage at 0x4); declaring the ivar puts this
 * bundle's RCUIAccessibilityMockSlider ivars at 0x8 / 0xc (instanceSize 16), as on the 3GS. Build-only;
 * _storage is never touched. */
@interface UIAccessibilityElement : NSObject {
    id _storage;
}
- (id)accessibilityContainer;
- (id)initWithAccessibilityContainer:(id)container;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityHint:(id)hint;
- (void)setAccessibilityValue:(id)value;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLanguage:(id)language;
- (void)setAccessibilityCenterPoint:(CGPoint)point;
@end

@interface NSObject (VMAXTierBMessages)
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

#ifdef __cplusplus
extern "C" {
#endif
extern UIAccessibilityTraits UIAccessibilityTraitHighlighted;
extern UIAccessibilityTraits UIAccessibilityTraitIncremental;
extern uint32_t UIAccessibilityElementMovedNotification;
extern CFStringRef UIAccessibilityTokenDate;
extern CFStringRef UIAccessibilityTokenDurationTimeMMSS;
extern bool CGRectIsEmpty(CGRect rect);
extern double floor(double x);
#ifdef __cplusplus
}
#endif

@class UIView;

@interface AXAttributedString : NSString
+ (id)axAttributedStringWithString:(NSString *)string;
- (id)initWithString:(NSString *)string;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
@end
@interface NSMutableDictionary (VMAXFoundation)
+ (id)dictionary;
@end
@interface NSObject (VMAXMemosMessages)
- (id)contentView;
- (id)viewWithTag:(NSInteger)tag;
- (id)image;
- (id)subviews;
- (CGRect)frame;
- (CGRect)convertRect:(CGRect)rect toView:(id)view;
- (float)_widthForTotalDuration;
- (void)setIsAccessibilityElement:(BOOL)flag;
- (void)setIsAccessibilityWindow:(BOOL)flag;
- (void)setAccessibilityContainer:(id)container;
- (void)setAccessibilityHint:(id)hint;
- (id)_accessibilityChildren;
- (void)_accessibilityAdjustMockSlider:(id)slider withDelta:(double)delta;
- (void)_accessibilityDecrementMockSlider:(id)slider;
- (void)_accessibilityIncrementMockSlider:(id)slider;
- (void)trimControl:(id)control didScrubToTimeInterval:(double)interval;
- (void)setPlayingTimeInterval:(double)interval animated:(BOOL)animated;
- (void)setStartTimeInterval:(double)interval;
- (void)setEndTimeInterval:(double)interval;
- (void)setShowsScrubberKnob:(BOOL)shows animated:(BOOL)animated;
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event;
- (id)initWithFrame:(CGRect)frame;
- (void)setRecordingState:(int)state;
- (void)setAverageAudioLevel:(float)average peakAudioLevel:(float)peak force:(BOOL)force;
- (void)layoutSubviews;
- (void)tableView:(id)tableView willDisplayCell:(id)cell forRowAtIndexPath:(id)indexPath;
- (void)_updateSpeakerItemForCurrentRoutes;
- (void)audioDeviceControllerAudioRoutesChanged:(id)notification;
- (void)presentInWindow:(id)window;
- (id)_view;
- (void)_dismissAnimationDidStop;
- (void)_endPreview;
- (void)_beginPreview;
@end

#endif /* __OBJC__ */

#endif /* VMAX_INTERNAL_H */
