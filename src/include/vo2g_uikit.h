#ifndef VO2G_UIKIT_H
#define VO2G_UIKIT_H

/* Minimal iPhoneOS 3.1.3 UIKit / GraphicsServices / SpringBoardServices declarations for the
 * Milestone 3 ports (UIAccessibility, AccessibilitySettingsLoader, AccessibilitySettings).
 * Only what those components call is declared. Ivar padding below reproduces the 3.1.3 instance
 * sizes recorded in analysis/headers_3gs: UIView's ivars end at byte 33, so an ivar-less subclass
 * (VOGestureMat) is 33 bytes and a subclass's first pointer ivar lands at 0x24
 * (VoiceOverGestureHelpView). The real ivars are never touched directly. */

#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"

#ifdef __OBJC__
#include "vo2g_objc.h"
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef uint64_t UIAccessibilityTraits;
typedef uint32_t UIAccessibilityNotifications;

/* GraphicsServices */
typedef struct __GSEvent *GSEventRef;
typedef struct __GSWindow *GSWindowRef;

/* 0x34-byte GSEventRecord header (3.1.3 GraphicsServices). */
typedef struct {
    int32_t type;                 /* +0x00 */
    int32_t subtype;              /* +0x04 */
    CGPoint location;             /* +0x08 */
    CGPoint windowLocation;       /* +0x10 */
    int32_t windowContextId;      /* +0x18 */
    uint64_t timestamp;           /* +0x1c (4-byte aligned on armv6) */
    GSWindowRef window;           /* +0x24 */
    uint32_t flags;               /* +0x28 */
    uint32_t senderPID;           /* +0x2c */
    uint32_t infoSize;            /* +0x30 */
} __attribute__((packed, aligned(4))) VO2GGSEventRecord;

enum {
    kGSEventLeftMouseDown = 1,
    kGSEventMenuButtonDown = 1000,
    kGSEventMenuButtonUp = 1001,
    kGSEventLockButtonDown = 1010,
    kGSEventLockButtonUp = 1011,
    kGSEventHand = 3001
};

extern GSEventRef GSEventCreateWithEventRecord(const void *record);
extern CGPoint GSEventGetLocationInWindow(GSEventRef event);
extern GSWindowRef GSEventGetWindow(GSEventRef event);
extern const VO2GGSEventRecord *_GSEventGetGSEventRecord(GSEventRef event);
extern uint64_t GSCurrentEventTimestamp(void);
extern CGSize GSMainScreenSize(void);
extern mach_port_t GSGetPurpleSystemEventPort(void);
extern void GSSendEvent(const void *record, mach_port_t port);
extern Boolean GSSystemHasCapability(CFStringRef capability);
extern Boolean GSSystemHasTelephonyCapability(void);

/* SpringBoardServices (beyond vo2g_system.h) */
extern void SBGetRingerSwitchState(mach_port_t port, int *state);
extern void SBGetDisplayColorsInverted(mach_port_t port, Boolean *inverted);

/* CoreGraphics (beyond vo2g_cg.h) */
extern const CGSize CGSizeZero;
extern CGFloat CGRectGetMinX(CGRect rect);
extern CGFloat CGRectGetMinY(CGRect rect);
extern CGFloat CGRectGetMaxX(CGRect rect);
extern CGFloat CGRectGetMaxY(CGRect rect);
extern CGRect CGRectIntersection(CGRect r1, CGRect r2);

/* UIKit exported accessibility globals (public 3.0 API, written by UIAccessibility at start) */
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
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;

typedef void (*UIAccessibilityBroadcastCallback)(UIAccessibilityNotifications notification, void *argument);
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern void _UIAccessibilitySetBroadcastCallback(UIAccessibilityBroadcastCallback callback);
extern Boolean _UIAccessibilityIsEnabled(void);

extern void *UIKeyboardGetCurrentInputMode(void);
extern CFStringRef UIKeyboardInputModeGetLanguageWithRegion(void *inputMode);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
extern NSString *NSStringFromCGRect(CGRect rect);
extern NSString *UIKeyboardCandidateCorrectionDidChangeNotification;
#ifdef __cplusplus
}
#endif

@class UIWindow, UIEvent;

@interface UIResponder : NSObject
@end

@interface UIView : UIResponder {
@package
    uint8_t _vo2g_UIView_ivars[33 - 4];
}
- (id)initWithFrame:(CGRect)frame;
- (CGRect)frame;
- (void)setFrame:(CGRect)frame;
- (CGRect)bounds;
- (UIView *)superview;
- (NSArray *)subviews;
- (UIWindow *)window;
- (void)addSubview:(UIView *)view;
- (void)removeFromSuperview;
- (void)setNeedsDisplay;
- (void)setBackgroundColor:(id)color;
- (CGPoint)convertPoint:(CGPoint)point fromView:(UIView *)view;
- (CGPoint)convertPoint:(CGPoint)point toView:(UIView *)view;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
@end

@interface UIWindow : UIView
- (id)initWithContentRect:(CGRect)rect;
- (void)setDelegate:(id)delegate;
- (void)makeKeyAndVisible;
- (void)beginDisablingInterfaceAutorotation;
- (void)endDisablingInterfaceAutorotation;
@end

@interface UIScroller : UIView
@end

@interface UIScrollView : UIView
@end

@interface UIWebDocumentView : UIView
@end

@interface UITableViewCell : UIView
@end

@interface UIApplication : UIResponder
- (BOOL)isSuspended;
- (int)statusBarOrientation;
@end

@interface UIEvent : NSObject
- (GSEventRef)_gsEvent;
@end

@interface UITouchesEvent : UIEvent
- (id)_initWithEvent:(GSEventRef)event touches:(id)touches;
@end

@interface UIAccessibilityElement : NSObject
- (id)initWithAccessibilityContainer:(id)container;
@end

@interface UIHardware : NSObject
+ (CGRect)fullScreenApplicationContentRect;
@end

@interface UIActionSheet : UIView
- (id)initWithTitle:(NSString *)title delegate:(id)delegate cancelButtonTitle:(NSString *)cancelButtonTitle destructiveButtonTitle:(NSString *)destructiveButtonTitle otherButtonTitles:(NSString *)otherButtonTitles, ...;
- (void)setActionSheetStyle:(int)style;
- (void)showInView:(UIView *)view;
- (void)dismissWithClickedButtonIndex:(NSInteger)buttonIndex animated:(BOOL)animated;
@end

@protocol UIActionSheetDelegate <NSObject>
@optional
- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex;
- (void)actionSheetCancel:(UIActionSheet *)actionSheet;
- (void)willPresentActionSheet:(UIActionSheet *)actionSheet;
- (void)didPresentActionSheet:(UIActionSheet *)actionSheet;
- (void)actionSheet:(UIActionSheet *)actionSheet willDismissWithButtonIndex:(NSInteger)buttonIndex;
- (void)actionSheet:(UIActionSheet *)actionSheet didDismissWithButtonIndex:(NSInteger)buttonIndex;
@end

extern UIApplication *UIApp;

#endif /* __OBJC__ */

#endif /* VO2G_UIKIT_H */
