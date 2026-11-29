#ifndef SBAX_INTERNAL_H
#define SBAX_INTERNAL_H

/* Private declarations for the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard
 * (analysis/headers_3gs/SpringBoard_axbundle.h, analysis/ghidra/core/SpringBoard_axbundle.c).
 *
 * The 3GS bundle links only GraphicsServices, libgcc_s and libSystem; everything else (libobjc,
 * Foundation, UIKit, QuartzCore, CoreGraphics, UIAccessibility, AXRuntime, libAccessibility) is a
 * flat-namespace lookup resolved inside SpringBoard. This header therefore declares what it needs
 * itself instead of including vo2g_uikit.h / UIAccessibility.h: the bundle subclasses UIWindow
 * (88 bytes on 3.1.3) and UITextView (380 bytes), whose sizes those shared headers do not carry.
 * Instance sizes are the 2G's (build/m5 dump of the 2G UIKit; identical to the 3GS). */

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
typedef uint32_t UIAccessibilityNotifications;
typedef int boolean_t;                          /* <mach/arm/boolean.h> */
typedef natural_t mach_msg_type_number_t;       /* <mach/message.h> */

/* ---- GraphicsServices (two-level bound, as on the 3GS) ---- */
typedef struct __GSEvent *GSEventRef;
typedef struct __GSWindow *GSWindowRef;

/* 0x34-byte GSEventRecord header (same layout on the 2G and the 3GS, M5 groundwork finding). */
typedef struct {
    int32_t type;                 /* +0x00 */
    int32_t subtype;              /* +0x04 */
    CGPoint location;             /* +0x08 */
    CGPoint windowLocation;       /* +0x10 */
    int32_t windowContextId;      /* +0x18 */
    uint64_t timestamp;           /* +0x1c (4-byte aligned on ARM) */
    GSWindowRef window;           /* +0x24 */
    uint32_t flags;               /* +0x28 */
    uint32_t senderPID;           /* +0x2c */
    uint32_t infoSize;            /* +0x30 */
} __attribute__((packed, aligned(4))) SBAXGSEventRecord;
_Static_assert(sizeof(SBAXGSEventRecord) == 0x34, "GSEventRecord header is 0x34 bytes");
#define SBAX_GS_OFFSET(f) __builtin_offsetof(SBAXGSEventRecord, f)
_Static_assert(SBAX_GS_OFFSET(windowLocation) == 0x10 && SBAX_GS_OFFSET(timestamp) == 0x1c, "GSEvent layout");
_Static_assert(SBAX_GS_OFFSET(flags) == 0x28 && SBAX_GS_OFFSET(infoSize) == 0x30, "GSEvent layout");

/* GSHandInfo as returned by value from GSEventGetHandInfo (36 bytes; the hand info that follows a
 * hand event's record header starts with the same fields). */
typedef struct {
    int32_t type;                 /* +0x00: 1 down, 2 dragged, 5 ..., 6 up */
    int16_t deltaX, deltaY;       /* +0x04 */
    float _0x08, _0x0c, width, _0x14, height, _0x1c;
    uint8_t _0x20;
    uint8_t pathInfosCount;       /* +0x21 */
    uint8_t _0x22[2];
} SBAXGSHandInfo;
_Static_assert(sizeof(SBAXGSHandInfo) == 36, "GSHandInfo is 36 bytes");

enum {
    kSBAXGSEventDeviceOrientationChanged = 50,
    kSBAXGSEventMenuButtonDown = 1000,
    kSBAXGSEventMenuButtonUp = 1001,
    kSBAXGSEventLockButtonDown = 1010,
    kSBAXGSEventLockButtonUp = 1011,
    kSBAXGSEventHand = 3001,
};

/* GSEventRecord flag set on events that should still reach SpringBoard's own handling. */
#define kSBAXGSEventFlagFallThrough 0x1000000U

extern GSEventRef GSEventCreateWithEventRecord(const void *record);
extern SBAXGSHandInfo GSEventGetHandInfo(GSEventRef event);
extern CGPoint GSEventGetLocationInWindow(GSEventRef event);
extern GSWindowRef GSEventGetWindow(GSEventRef event);
extern uint64_t GSCurrentEventTimestamp(void);
extern mach_port_t GSGetPurpleSystemEventPort(void);
extern mach_port_t GSCopyPurpleNamedPort(const char *name);
extern void GSSendEvent(const void *record, mach_port_t port);
extern float GSStatusBarHeight(void);
extern Boolean GSSystemHasTelephonyCapability(void);
extern const CFStringRef kGSTelephonyCapability;

/* ---- CoreGraphics (beyond vo2g_cg.h) ---- */
typedef struct CGAffineTransform {
    CGFloat a, b, c, d, tx, ty;
} CGAffineTransform;
extern const CGSize CGSizeZero;
extern const CGAffineTransform CGAffineTransformIdentity;
extern CGAffineTransform CGAffineTransformMakeRotation(CGFloat angle);
extern CGFloat CGRectGetMinX(CGRect rect);
extern CGFloat CGRectGetMinY(CGRect rect);
extern CGFloat CGRectGetMaxX(CGRect rect);
extern CGFloat CGRectGetMaxY(CGRect rect);
extern CGRect CGRectIntegral(CGRect rect);

/* ---- CoreFoundation (beyond vo2g_cf.h) ---- */
extern const CFStringRef kCFPreferencesCurrentApplication;
extern CFIndex CFPreferencesGetAppIntegerValue(CFStringRef key, CFStringRef applicationID, Boolean *keyExistsAndHasValidFormat);

/* ---- libSystem (beyond vo2g_system.h / vo2g_objc.h) ---- */
extern int puts(const char *s);
extern double floor(double x);
extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *stream);
extern int vfprintf(FILE *stream, const char *format, va_list ap);

/* ---- UIKit globals ---- */
extern const float UIHUDWindowLevel;

/* ---- UIAccessibility.framework (M3; flat lookups) ---- */
extern UIAccessibilityTraits UIAccessibilityTraitNone;
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitLink;
extern UIAccessibilityTraits UIAccessibilityTraitSearchField;
extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern UIAccessibilityTraits UIAccessibilityTraitPlaysSound;
extern UIAccessibilityTraits UIAccessibilityTraitKeyboardKey;
extern UIAccessibilityTraits UIAccessibilityTraitStaticText;
extern UIAccessibilityTraits UIAccessibilityTraitSummaryElement;
extern UIAccessibilityTraits UIAccessibilityTraitNotEnabled;
extern UIAccessibilityTraits UIAccessibilityTraitUpdatesFrequently;
extern UIAccessibilityTraits UIAccessibilityTraitIncremental;
extern UIAccessibilityTraits UIAccessibilityTraitLaunchIcon;
extern UIAccessibilityTraits UIAccessibilityTraitStatusBarElement;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityGSEventReceivedNotification;
extern UIAccessibilityNotifications UIAccessibilityScreenLockedNotification;
extern UIAccessibilityNotifications UIAccessibilityAlertNotification;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern UIAccessibilityNotifications UIAccessibilityElementScrolledByPageNotification;
extern UIAccessibilityNotifications UIAccessibilitySpringBoardReturnNotification;

extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern Boolean _UIAccessibilityIsEnabled(void);
extern void UIAccessibilitySetObjectIvarForKey(CFTypeRef value, const void *key);
extern void *accessibilityCreateRawFingerEvent(int handEventType, CGPoint location, uint32_t flags, void *eventRecord);

/* ---- this bundle's exported C API (27 non-ObjC exports, as on the 3GS) ---- */
typedef int (*SBAXEventTapCallback)(SBAXGSEventRecord *record);

extern void setCaptureEvents(BOOL enabled);
extern void setEventLocationOffset(CGPoint offset);
extern void setCaptureMode(int mode);
extern void AXSpringBoardSetScreenCurtainEnabled(BOOL enabled);
extern void AXSpringBoardPostAXEvent(SBAXGSEventRecord *record, BOOL fallThrough);
extern void AXSBPhoneCallEnded(void);
extern void AXSBSendEventUntapped(const void *record, mach_port_t port);
extern BOOL accessibilityIsPositionInStatusBar(CGPoint point);
extern void AXSpringBoardSendPressFingerEvent(BOOL down, CGPoint point, uint32_t flags, void *record);
extern void AXSpringBoardSendRawFingerEvent(int handEventType, CGPoint point, uint32_t flags, void *record);
extern void AXSpringBoardSendDeviceChangeEvent(int orientation);
extern CGPoint AXSpringBoardConvertPointForContext(CGPoint point);

/* MIG server (SBVOTMIGSBVOTDefs, ids 6738134-6738135) */
#define kSBVOTMIGRegisterID 6738134   /* 0x66d0d6 */
#define kSBVOTMIGPostDataID 6738135   /* 0x66d0d7 */
extern kern_return_t _SERVER_SBVOTMIGPostSpringBoardVoiceOverData(mach_port_t server, int type, const void *inlineData,
                                                                  mach_msg_type_number_t inlineCount, vm_address_t oolData,
                                                                  mach_msg_type_number_t oolCount);
extern kern_return_t _SERVER_SBVOTMIGRegisterSpringBoardVoiceOver(mach_port_t server, mach_port_t *outPort);
extern boolean_t SBVOTDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP);
extern mig_routine_t SBVOTDefs_server_routine(mach_msg_header_t *InHeadP);

/* The Mach service and the messages vot posts (src/VoiceOverTouch/VOTSpringBoardConnection.m). */
#define kSBAXVOTServiceName "com.apple.SpringBoard.VOT"
enum {
    kSBAXVOTRepostEvent          = 0x5dd,
    kSBAXVOTEventLocationOffset  = 0x5de,
    kSBAXVOTCursorFrame          = 0x5df,
    kSBAXVOTCaptureMode          = 0x5e0,
    kSBAXVOTSimpleTap            = 0x5e1,
    kSBAXVOTDeviceOrientation    = 0x5e2,
    kSBAXVOTAXInspectorInfo      = 0x5e3,
    kSBAXVOTFingerTouch          = 0x5e4,
    kSBAXVOTFingerDrag           = 0x5e5,
    kSBAXVOTFingerLift           = 0x5e6,
    kSBAXVOTConfirmation         = 0x5e7,
    kSBAXVOTScreenCurtain        = 0x5e8,
    kSBAXVOTToggleCallState      = 0x5e9,
    kSBAXVOTUserEventOccurred    = 0x5ea,
};

/* VOT2G: flag-gated debug trace (not in the 3GS bundle). While /var/tmp/vot2g-m5-debug exists
 * when SpringBoard first traces, each event appends one line to /var/tmp/vot2g-m5-debug.log; the
 * flag is read once per process, so create it before the respring. Otherwise it costs one cached
 * test. Every format string starts with "VOT2G: " (scripts/m5/check_springboard_ax.sh whitelists
 * those CFStrings); the functions are hidden, so the 27 exports stay exact. */
#define SBAX_TRACE_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define SBAX_TRACE_LOG_PATH  "/var/tmp/vot2g-m5-debug.log"
__attribute__((visibility("hidden"))) extern int gSBAXTraceState;   /* -1 unknown, 0 off, 1 on */
__attribute__((visibility("hidden"))) extern int SBAXTraceCheck(void);
#define SBAXTraceEnabled() (gSBAXTraceState > 0 || (gSBAXTraceState < 0 && SBAXTraceCheck()))

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
__attribute__((visibility("hidden"))) extern void SBAXTraceLog(NSString *format, ...);
extern NSString *accessibilityLocalizedString(NSString *key);
extern NSBundle *accessibilityBundle(void);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilityPostNotificationForObservedElement(id element, id observedElement, uint32_t notification, CFTypeRef data);
extern NSString *NSStringFromCGRect(CGRect rect);
extern CGRect CGRectFromString(NSString *string);
extern CGRect NSRectFromString(NSString *string);
extern Class AXSpringBoardGlueSBPowerDownController(void);
extern Class AXSpringBoardGlueSBPlatformController(void);
extern Class AXSpringBoardGlueSBAwayControllerClass(void);
extern Class AXSpringBoardGlueSBIconControllerClass(void);
extern Class AXSpringBoardGlueSBUIControllerClass(void);
extern Class AXSpringBoardGlueSBTelephonyManagerClass(void);
extern id AXSpringBoardGlueSharedStatusBarController(void);
extern id _Failover;
extern id UIApp;                                /* UIKit's UIApplication instance (SpringBoard) */
#ifdef __cplusplus
}
#endif

#define SBAX_TRACE(...) do { if (SBAXTraceEnabled()) SBAXTraceLog(__VA_ARGS__); } while (0)

/* +[X _initializeSafeCategory] body: installs the category, and (VOT2G, trace only) records whether
 * the target class exists in this SpringBoard. */
#define SBAX_INSTALL_ON(targetName) do { \
        [self installCategoryOnClassNamed:(targetName)]; \
        SBAX_TRACE(@"VOT2G: safe category %@ -> %@ (%s)", NSStringFromClass(self), (targetName), \
                   NSClassFromString(targetName) != Nil ? "installed" : "TARGET CLASS MISSING"); \
    } while (0)

/* ---- Foundation (beyond vo2g_objc.h) ---- */
@interface NSObject (SBAXFoundation)
- (id)mutableCopy;
- (id)copy;
- (BOOL)isKindOfClass:(Class)aClass;
@end

@interface NSString (SBAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
- (NSInteger)integerValue;
@end

@interface NSNumber (SBAXFoundation)
+ (NSNumber *)numberWithInteger:(NSInteger)value;
- (id)initWithInt:(int)value;
- (NSInteger)integerValue;
@end

@interface NSData (SBAXFoundation)
- (id)initWithBytes:(const void *)bytes length:(NSUInteger)length;
@end

@interface NSNotification (SBAXFoundation)
+ (id)notificationWithName:(NSString *)aName object:(id)anObject;
@end

@interface NSNotificationCenter (SBAXFoundation)
- (void)postNotification:(NSNotification *)notification;
- (void)postNotificationName:(NSString *)aName object:(id)anObject;
- (void)removeObserver:(id)observer name:(NSString *)aName object:(id)anObject;
@end

@interface NSSet (SBAXFoundation)
- (id)initWithObjects:(id)firstObj, ...;
@end

@interface NSMutableDictionary (SBAXFoundation)
- (id)init;
@end

@interface NSMachPort : NSObject
@end

/* ---- UIKit classes (instance sizes as on 3.1.3) ---- */
@interface UIResponder : NSObject
- (BOOL)canBecomeFirstResponder;
- (void)touchesBegan:(NSSet *)touches withEvent:(id)event;
- (void)touchesMoved:(NSSet *)touches withEvent:(id)event;
- (void)touchesEnded:(NSSet *)touches withEvent:(id)event;
- (void)touchesCancelled:(NSSet *)touches withEvent:(id)event;
@end

@interface UIView : UIResponder {
@package
    uint8_t _vo2g_UIView_ivars[33 - 4];            /* UIView: 33 bytes */
}
+ (void)beginAnimations:(NSString *)animationID context:(void *)context;
+ (void)commitAnimations;
+ (void)setAnimationDuration:(double)duration;
+ (void)setAnimationCurve:(int)curve;
+ (void)setAnimationDelegate:(id)delegate;
+ (void)setAnimationDidStopSelector:(SEL)selector;
- (id)initWithFrame:(CGRect)frame;
- (CGRect)frame;
- (void)setFrame:(CGRect)frame;
- (CGRect)bounds;
- (CGPoint)center;
- (UIView *)superview;
- (NSArray *)subviews;
- (id)window;
- (void)addSubview:(UIView *)view;
- (void)removeFromSuperview;
- (void)bringSubviewToFront:(UIView *)view;
- (void)setNeedsDisplay;
- (void)setBackgroundColor:(id)color;
- (void)setAlpha:(float)alpha;
- (float)alpha;
- (void)setOpaque:(BOOL)opaque;
- (void)setUserInteractionEnabled:(BOOL)enabled;
- (void)setEnabled:(BOOL)enabled;
- (void)setSize:(CGSize)size;
- (void)setOrigin:(CGPoint)origin;
- (void)setHidden:(BOOL)hidden;
- (BOOL)isHidden;
- (void)setTag:(int)tag;
- (int)tag;
- (void)setTransform:(CGAffineTransform)transform;
- (CGPoint)convertPoint:(CGPoint)point fromView:(UIView *)view;
- (CGPoint)convertPoint:(CGPoint)point toView:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect fromView:(UIView *)view;
- (BOOL)pointInside:(CGPoint)point withEvent:(id)event;
- (BOOL)ignoresMouseEvents;
- (void)drawRect:(CGRect)rect;
@end

@interface UIWindow : UIView {
@package
    uint8_t _vo2g_UIWindow_ivars[88 - 33];          /* UIWindow: 88 bytes */
}
- (id)initWithContentRect:(CGRect)rect;
- (void)setLevel:(float)level;
- (void)setBecomeKeyOnOrderFront:(BOOL)flag;
- (void)orderFront:(id)sender;
- (void)orderOut:(id)sender;
- (void)setContentView:(UIView *)view;
- (id)contentView;
- (void)makeKeyAndVisible;
- (BOOL)acceptsGlobalPoint:(CGPoint)point;
- (BOOL)_ignoresHitTest;
@end

@interface UIScrollView : UIView {
@package
    uint8_t _vo2g_UIScrollView_ivars[304 - 33];     /* UIScrollView: 304 bytes */
}
@end

@interface UITextView : UIScrollView {
@package
    uint8_t _vo2g_UITextView_ivars[380 - 304];      /* UITextView: 380 bytes */
}
@end

@interface UIColor : NSObject
+ (id)clearColor;
+ (id)whiteColor;
+ (id)blackColor;
+ (id)colorWithRed:(float)red green:(float)green blue:(float)blue alpha:(float)alpha;
+ (id)colorWithWhite:(float)white alpha:(float)alpha;
- (void)set;
@end

@interface UIBezierPath : NSObject
+ (id)roundedRectBezierPath:(CGRect)rect withRoundedCorners:(int)corners withCornerRadius:(float)radius;
- (void)fill;
- (void)stroke;
- (void)setLineWidth:(float)width;
@end

@interface UIHardware : NSObject
+ (CGSize)mainScreenSize;
@end

@interface UIAlertView : UIView
- (void)setTitle:(NSString *)title;
- (void)setMessage:(NSString *)message;
- (NSInteger)addButtonWithTitle:(NSString *)title;
- (void)setDelegate:(id)delegate;
- (void)show;
- (void)dismiss;
@end

@interface UIApplication : UIResponder
- (id)keyWindow;
- (BOOL)isSuspended;
- (int)statusBarOrientation;
@end

@interface UIKeyboard : UIView
+ (id)activeKeyboard;
@end

/* ---- QuartzCore (encodings from the 2G cache, same as the 3GS) ---- */
@interface CAWindowServer : NSObject
+ (id)serverIfRunning;
- (NSArray *)displays;
@end

@interface CAWindowServerDisplay : NSObject
- (unsigned int)clientPortAtPosition:(CGPoint)position;
- (unsigned int)contextIdAtPosition:(CGPoint)position;
- (CGPoint)convertPoint:(CGPoint)point toContextId:(unsigned int)contextId;
@end

/* ---- UIAccessibility.framework ---- */
@interface UIAccessibilitySafeCategory : NSObject
+ (void)installCategoryOnClassNamed:(NSString *)className;
@end

@interface NSObject (SBAXUIAccessibility)
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
- (BOOL)isAccessibilityElement;
- (NSString *)accessibilityLabel;
- (NSString *)accessibilityHint;
- (NSString *)accessibilityValue;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (CGPoint)accessibilityCenterPoint;
- (id)accessibilityIdentification;
- (void)setIsAccessibilityElement:(BOOL)isElement;
- (void)setAccessibilityLabel:(NSString *)label;
- (void)setAccessibilityHint:(NSString *)hint;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)accessibilitySetIdentification:(id)identification;
- (id)accessibilityAttributeValue:(int)attribute;
- (id)accessibilityAttributeValue:(int)attribute forParameter:(id)parameter;
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event;
- (id)accessibilityHitTest:(CGPoint)point withEvent:(id)event;
- (BOOL)_accessibilityIsFrameOutOfBounds;
- (BOOL)_accessibilityIgnoresMouseEvents;
- (BOOL)ignoresMouseEvents;
- (void)accessibilityScrollToVisible;
- (void)accessibilityIncrement;
- (void)accessibilityDecrement;
- (void)accessibilityScrollRightPage;
- (void)accessibilityScrollLeftPage;
- (void)accessibilityScrollUpPage;
- (void)accessibilityScrollDownPage;
- (id)safeValueForKey:(NSString *)key;
- (id)safeValueForKeyPath:(NSString *)keyPath;
- (void)handleFailoversForClassNamed:(NSString *)className;
@end

/* ---- SpringBoard and UIKit selectors the categories send (checked against the stock 2G
 * SpringBoard and the 2G UIKit; see analysis/m5_notes_springboard_ax.md) ---- */
@interface NSObject (SBAXSpringBoardMessages)
/* SpringBoard / UIApplication */
- (void)userEventOccurred:(id)event;
- (void)sendUserEventToSpringBoard;
- (void)setBacklightFactor:(float)factor;
- (void)animateBacklightToFactor:(float)factor duration:(double)duration didFinishTarget:(id)target selector:(SEL)selector;
- (int)alertOrientation;
- (void)lockButtonWasHeld;
- (void)_accessibilityStatusChanged:(id)notification;
- (void)_accessibilityDeactivationAnimationWillBegin;
- (void)powerDown;
- (void)reboot;
- (void)noteUIOrientationChanged:(int)orientation display:(id)display;
- (NSArray *)_accessibilityRunningApplications;
- (void *)_accessibilityEventTapCallback;
- (void)_accessibilitySetEventTapCallback:(void *)callback;
- (int)_accessibilityApplicationOrientation;
- (BOOL)_accessibilityIsVoiceControlRunning;
- (int)_accessibilityCurrentCallState;
- (int)_accessibilityApplicationForPosition:(CGPoint)point;
- (unsigned int)_machPortForPoint:(CGPoint)point;
- (void)_registerForBroadcastNotifications;
- (void)accessibilityInitialize;
- (void)accessibilityDisable;
/* SBAwayController, SBIconController, SBTelephonyManager, TripleHomeController */
+ (id)sharedAwayController;
+ (id)sharedInstance;
+ (id)sharedStatusBarController;
- (BOOL)isLocked;
- (BOOL)isDimmed;
- (BOOL)containsIcon:(id)icon;
- (BOOL)isTripleHomeEnabled;
- (BOOL)captureTripleHome:(void *)eventRecord;
- (BOOL)hasCapability:(id)capability;
/* Inspector */
- (BOOL)isInspectorEnabled;
- (BOOL)isPointInInspectorBar:(CGPoint)point;
- (void)setAccessibilityInfo:(id)info;
@end

/* ---- this bundle's classes ---- */
@interface SBVoiceOverTouchCursorDisplay : UIView {
    CGRect _cursorFrame;                /* 0x24 */
@private   /* the 3GS exports _OBJC_IVAR_$_ only for _cursorFrame */
    BOOL _isHidden;                     /* 0x34 */
    UIColor *_bgColor;                  /* 0x38 */
    float _cachedAlpha;                 /* 0x3c */
}
- (void)drawRect:(CGRect)rect;
- (void)setCursorFrame:(CGRect)frame;
- (void)_orderIn;
- (void)_orderOut;
- (BOOL)isHidden;
- (void)setIsHidden:(BOOL)hidden;
- (BOOL)ignoresMouseEvents;
- (void)setBackgroundColor:(id)color;
@end

@interface SBVOTWindow : UIWindow
+ (id)createWindow;
- (void)makeWindowIgnorable;
- (BOOL)_ignoresHitTest;
- (BOOL)acceptsGlobalPoint:(CGPoint)point;
@end

@interface SBVoiceOverTouchContentView : UIView
- (BOOL)ignoresMouseEvents;
@end

@interface SBVoiceOverTouchScreenCurtain : UIView
- (BOOL)ignoresMouseEvents;
@end

@class SBAXInspectorWindow;

@interface UIImage : NSObject
+ (id)imageNamed:(NSString *)name;
- (id)initWithContentsOfFile:(NSString *)path;
- (CGSize)size;
@end

@interface UIImageView : UIView
- (id)initWithImage:(UIImage *)image;
@end

@interface UIControl : UIView
- (void)addTarget:(id)target action:(SEL)action forEvents:(int)events;
@end

@interface UIButton : UIControl
@end

@interface UITextContentView : UIView
@end

@interface UILabel : UIView
- (void)setText:(NSString *)text;
- (void)setShadowColor:(UIColor *)color;
- (void)setTextAlignment:(int)alignment;
- (void)setTextColor:(UIColor *)color;
- (void)setFont:(id)font;
@end

@interface UIFont : NSObject
+ (id)systemFontOfSize:(float)size;
@end

@interface CATransaction : NSObject
+ (void)begin;
+ (void)commit;
+ (void)flush;
+ (void)setDisableActions:(BOOL)flag;
+ (void)setAnimationDuration:(double)duration;
@end

@protocol UITextContentViewDelegate <NSObject>
@optional
- (void)textContentView:(id)view didChangeSize:(CGSize)size;
- (BOOL)textContentView:(id)view shouldChangeSizeForContentSize:(CGSize)size;
- (BOOL)textContentView:(id)view shouldScrollForPendingContentSize:(CGSize)size;
- (void)textContentViewDidChangeSelection:(id)view;
- (void)textContentViewDidChange:(id)view;
- (BOOL)textContentView:(id)view shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text;
- (void)textContentViewDidEndEditing:(id)view;
- (void)textContentViewDidBeginEditing:(id)view;
- (BOOL)textContentViewShouldEndEditing:(id)view;
- (BOOL)textContentViewShouldBeginEditing:(id)view;
@end

/* The Accessibility Inspector (Settings' developer aid): a floating panel that shows what vot
 * reports about the element under the cursor. */
@interface SBAXInspectorDisplay : UIView <UITextContentViewDelegate> {
    UITextContentView *_textLabel;      /* 0x24 (an SBAXTextContentView) */
    id _inspectorDelegate;              /* 0x28 */
    CGPoint _startDragPoint;            /* 0x2c */
    CGRect _highlightFrame;             /* 0x34 */
    UIButton *_closeButton;             /* 0x44 (a UIControl) */
    UIImageView *_fullBackground;       /* 0x48 */
    UIImageView *_miniBackground;       /* 0x4c */
}
@property (nonatomic, assign) id inspectorDelegate;
- (void)setAXInfo:(NSDictionary *)info;
- (NSString *)_traitStrings:(UIAccessibilityTraits)traits;
- (void)clear;
- (void)_stoppedToggleAnimation;
- (CGRect)_inspectorBarFrame;
- (CGRect)_textViewFrame;
- (BOOL)_accessibilityIgnoresMouseEvents;
- (void)setDisplayEnabled:(BOOL)enabled;
- (void)showDisplayView;
- (void)hideDisplayView;
- (BOOL)pointInsideInspectorBar:(CGPoint)point withEvent:(id)event;
@end

@interface SBAXTextContentView : UITextView
@end

@interface SBAXInspector : NSObject {
    SBAXInspectorWindow *_inspectorWindow;          /* 0x04 */
    UIWindow *_cursorWindow;                        /* 0x08 */
    SBAXInspectorDisplay *_inspectorDisplay;        /* 0x0c */
    SBVoiceOverTouchCursorDisplay *_cursorDisplay;  /* 0x10 */
    BOOL _isInspectorOn;                            /* 0x14 */
}
- (void)setAccessibilityInfo:(NSDictionary *)info;
- (void)_createCursorDisplay;
- (void)toggleInspector;
- (void)setInspectorEnabled:(BOOL)enabled;
- (void)closeButtonPressed;
- (void)moveInspector:(CGPoint)delta;
- (void)_saveInspectorPosition:(CGRect)frame;
- (void)_writeInspectorFrame:(NSString *)frame;
- (BOOL)_storedInspectorEnabled;
- (CGRect)_storedInspectorFrame;
- (CGRect)inspectorFrame;
- (BOOL)isInspectorEnabled;
- (void)_handleDeviceOrientationChange:(NSNotification *)notification;
@end

@interface SBAXInspectorWindow : UIWindow {
    SBAXInspectorDisplay *_inspectorDisplay;        /* 0x58 */
    id _inspector;                                  /* 0x5c */
}
@property (nonatomic, assign) id inspector;
- (void)setInspectorDisplay:(SBAXInspectorDisplay *)display;
- (BOOL)isPointInInspectorBar:(CGPoint)point;
@end

@class SBAXInspector;

@interface SBVoiceOverTouchConnection : NSObject {
    CFMachPortRef _votMachPort;         /* 0x04 */
    SBVOTWindow *_votWindow;            /* 0x08 */
    UIView *_contentView;               /* 0x0c */
    SBVoiceOverTouchCursorDisplay *_cursorDisplay;   /* 0x10 */
    SBVoiceOverTouchScreenCurtain *_screenCurtain;   /* 0x14 */
    SBAXInspector *_inspector;          /* 0x18 */
    UIAlertView *_votConfirmAlertView;  /* 0x1c */
}
+ (id)defaultConnection;
- (void)_sendUserEventOccurred;
- (void)_setScreenCurtainEnabled:(BOOL)enabled;
- (void)_toggleCallState;
- (void)displayVoiceOverTouchCursor:(CGRect)frame;
- (void)repostEventForVoiceOverTouch:(NSData *)eventData;
- (void)simulatePressAtPoint:(CGPoint)point;
- (void)setDeviceOrientation:(int)orientation;
- (void)setAccessibilityInspectorInfo:(id)info;
- (void)dealloc;
- (void)tearDownVoiceOverTouchConnection;
- (void)_registerForMachConnection;
- (id)AXInspector;
- (void)_handleVOTConfirmation:(BOOL)show;
- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex;
- (void)_registerVOTConnectionWithPort:(unsigned int)port;
@end

@interface AXSpringBoardGlue : NSObject
+ (id)sharedAwayController;
+ (id)sharedInstance;
+ (id)sharedTelephonyManager;
+ (id)sharedStatusBarController;
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
- (BOOL)hasCapability:(id)capability;
- (void)scrollToIconListAtIndex:(int)index animate:(BOOL)animate;
- (void *)_accessibilityEventTapCallback;
- (void)_accessibilitySetEventTapCallback:(void *)callback;
- (NSArray *)_accessibilityRunningApplications;
- (BOOL)isOrderedFront;
- (BOOL)isLocked;
- (BOOL)isDimmed;
- (BOOL)containsIcon:(id)icon;
- (void)scrollToIconListContainingIcon:(id)icon animate:(BOOL)animate;
- (int)barsForRawDBM:(float)dbm;
- (id)text;
- (int)headsetBatteryCapacity;
- (int)batteryCapacity;
- (id)statusBarWindow;
- (int)statusBarMode;
@end

/* Every safe category is <Name>Accessibility : <Name>Accessibility_super : UIAccessibilitySafeCategory,
 * with +_initializeSafeCategory on the class and the methods in a (SafeCategory) category. */
#define SBAX_SAFE_CATEGORY_INTERFACE(Name) \
    @interface Name##_super : UIAccessibilitySafeCategory @end \
    @interface Name : Name##_super + (void)_initializeSafeCategory; @end

SBAX_SAFE_CATEGORY_INTERFACE(SpringBoardAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusWindowAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBTPTopLockBarAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAppContextHostViewAccessibility)

#endif /* __OBJC__ */

#endif /* SBAX_INTERNAL_H */
