#ifndef UIACCESSIBILITY_H
#define UIACCESSIBILITY_H

/* /System/Library/PrivateFrameworks/UIAccessibility.framework/UIAccessibility (iPhoneOS 3.1.3),
 * reconstructed for armv6 from analysis/ghidra/core/UIAccessibility.c and
 * analysis/headers_3gs/UIAccessibility.h. */

#include "vo2g_uikit.h"
#include "AXRuntime.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Private traits: zero until _UIAccessibilityStart() copies them from AXRuntime's kAX*Trait. */
extern UIAccessibilityTraits UIAccessibilityTraitHeader;
extern UIAccessibilityTraits UIAccessibilityTraitWebContent;
extern UIAccessibilityTraits UIAccessibilityTraitTextEntry;
extern UIAccessibilityTraits UIAccessibilityTraitPickerElement;
extern UIAccessibilityTraits UIAccessibilityTraitIncremental;
extern UIAccessibilityTraits UIAccessibilityTraitHasTextCursor;
extern UIAccessibilityTraits UIAccessibilityTraitLaunchIcon;
extern UIAccessibilityTraits UIAccessibilityTraitStatusBarElement;
extern UIAccessibilityTraits UIAccessibilityTraitSecureTextField;
extern UIAccessibilityTraits UIAccessibilityTraitUsesAutoCorrection;
extern UIAccessibilityTraits UIAccessibilityTraitUsesAutoCapitalization;
extern UIAccessibilityTraits UIAccessibilityTraitPageControl;
extern UIAccessibilityTraits UIAccessibilityTraitHighlighted;
extern UIAccessibilityTraits UIAccessibilityTraitOn;
extern UIAccessibilityTraits UIAccessibilityTraitOff;
extern UIAccessibilityTraits UIAccessibilityTraitSelectionDismissesItem;
extern UIAccessibilityTraits UIAccessibilityTraitVisited;
extern UIAccessibilityTraits UIAccessibilityTraitScrollable;
extern UIAccessibilityTraits UIAccessibilityTraitSpacer;
extern UIAccessibilityTraits UIAccessibilityTraitTableIndex;
extern UIAccessibilityTraits UIAccessibilityTraitMap;
extern UIAccessibilityTraits UIAccessibilityTraitTextOperationsAvailable;
extern UIAccessibilityTraits UIAccessibilityTraitDraggable;
extern UIAccessibilityTraits UIAccessibilityTraitGesturePracticeRegion;
extern UIAccessibilityTraits UIAccessibilityTraitPopupButton;

/* Private notifications (values assigned by _UIAccessibilityStart(): 1003..1016). */
extern UIAccessibilityNotifications UIAccessibilityGSEventReceivedNotification;
extern UIAccessibilityNotifications UIAccessibilityScreenLockedNotification;
extern UIAccessibilityNotifications UIAccessibilityValueChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityAlertNotification;
extern UIAccessibilityNotifications UIAccessibilityWebPageLoadedNotification;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern UIAccessibilityNotifications UIAccessibilityElementScrolledByPageNotification;
extern UIAccessibilityNotifications UIAccessibilityAutoCorrectionMadeNotification;
extern UIAccessibilityNotifications UIAccessibilityKeyboardKeySelectedNotification;
extern UIAccessibilityNotifications UIAccessibilityAutoCorrectionDisplayedNotification;
extern UIAccessibilityNotifications UIAccessibilityKeyboardChangedNotification;
extern UIAccessibilityNotifications UIAccessibilitySpringBoardReturnNotification;
extern UIAccessibilityNotifications UIAccessibilityElementMovedNotification;

/* Action codes passed to -accessibilityPerformAction:withValue: (values assigned at start). */
extern int UIAccessibilityScrollToVisibleAction;
extern int UIAccessibilityIncrementAction;
extern int UIAccessibilityDecrementAction;
extern int UIAccessibilityScrollDownPageAction;
extern int UIAccessibilityScrollUpPageAction;
extern int UIAccessibilityScrollLeftPageAction;
extern int UIAccessibilityScrollRightPageAction;
extern int UIAccessibilityActivateAction;
extern int UIAccessibilityStartStopToggleAction;

extern uint32_t kUIAccessibilityGSEventFlagEventFallThru;
extern CFStringRef kUIAccessibilityBundleExtension;

/* AX server lifecycle */
extern void _UIAccessibilityStart(Boolean systemWideServer);
extern void _UIAccessibilityStop(void);
extern void _UIAccessibilityBroadcastNotificationFunction(UIAccessibilityNotifications notification, void *argument);
extern void _UIAccessibilityIgnoreNextNotification(UIAccessibilityNotifications notification);
extern CFStringRef _UIAccessibilityBundlesFolder(void);
extern CFStringRef _kUIAccessibilityBundlesFolder; /* "/System/Library/AccessibilityBundles" */

/* Element cache: maps a live element pointer to the 32-bit id carried in the low word of its
 * AXUIElement uid (the high word carries the pointer itself). */
extern uint32_t _UIAccessibilityIsInElementCache(const void *element);
extern uint32_t _UIAccessibilityAddToElementCache(const void *element);
extern void _UIAccessibilityRemoveFromElementCache(const void *element);

/* Per-element user-defined attribute storage (label, hint, traits, frame, ...). */
extern void _UIAccessibilityRemoveElementStorage(const void *element);

/* Observer registry for AX notifications */
extern void _UIAccessibilityRemoveFromNotificationCache(const void *element);
extern void _UIAccessibilityRemoveObserverFromAllNotifications(AXObserverCookieRef observer);
extern void _UIAccessibilityAddObserver(AXObserverCookieRef observer, const void *element, uint32_t notification);
extern void _UIAccessibilityRemoveObserver(AXObserverCookieRef observer, const void *element, uint32_t notification);

/* Safe-category machinery and helpers used by every .axbundle */
extern void UIAccessibilitySetObjectIvarForKey(CFTypeRef value, const void *key);
extern void *UIAccessibilitySymbolWithName(CFStringRef name);
extern void *accessibilityCreateRawFingerEvent(int handEventType, CGPoint location, uint32_t unused, void *eventRecord);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
extern id _UIAccessibilityElementStorageForKey(id element, NSString *key);
extern void _UIAccessibilitySetElementStorageForKeyValue(id element, NSString *key, id value);
extern CGPoint _UIAccessibilityScreenPointForEvent(UIEvent *event);
extern void UIAccessibilityPostNotificationForObservedElement(id element, id observedElement, uint32_t notification, CFTypeRef data);
extern NSString *accessibilityUIKitLocalizedString(NSString *key);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilityInstallSafeCategory(NSString *categoryClassName);
#ifdef __cplusplus
}
#endif

@interface UIAccessibilityLoader : NSObject
+ (void)initialize;
+ (void)_accessibilityStartServer;
+ (void)_accessibilityStopServer;
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad;
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad forceLoad:(BOOL)forceLoad;
+ (NSBundle *)_axBundleForBundle:(NSBundle *)bundle;
+ (NSArray *)_accessibilityBundlesForBundle:(NSBundle *)bundle;
@end

@interface UIAccessibilitySafeCategory : NSObject
+ (void)initialize;
+ (void)installCategoryOnClassNamed:(NSString *)className;
+ (void)_addCategoryMethod:(Method)method toClass:(Class)cls isClass:(BOOL)isClass;
@end

@interface UIAccessibilitySafeCategory__NSObject : UIAccessibilitySafeCategory
+ (BOOL)resolveClassMethod:(SEL)sel;
- (id)forwardingTargetForSelector:(SEL)sel;
@end

@interface NSBundleAccessibility_super : UIAccessibilitySafeCategory
@end

@interface NSBundleAccessibility : NSBundleAccessibility_super
+ (void)_initializeSafeCategory;
@end

@interface UIAccessibilityElementSuperCategory_super : UIAccessibilitySafeCategory
@end

@interface UIAccessibilityElementSuperCategory : UIAccessibilityElementSuperCategory_super
+ (void)_initializeSafeCategory;
@end

@interface NSAccessibilityObserverElementPair : NSObject {
@public
    id _observer;
    id _element;
}
- (id)initWithObserver:(id)observer andElement:(id)element;
- (id)observer;
- (id)element;
@end

/* Informal accessibility protocol UIAccessibility adds to every object (3.1.3 private set). */
@interface NSObject (NSObjectAccessibility)
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
- (BOOL)isAccessibilityElement;
- (NSString *)accessibilityLabel;
- (NSString *)accessibilityHint;
- (NSString *)accessibilityValue;
- (NSString *)accessibilityLanguage;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (CGPoint)accessibilityCenterPoint;
- (id)accessibilityLabelForRange:(NSRange *)range;
- (id)accessibilityContainer;
- (id)accessibilityIdentification;
- (void)setIsAccessibilityElement:(BOOL)isElement;
- (void)setAccessibilityLabel:(NSString *)label;
- (void)setAccessibilityHint:(NSString *)hint;
- (void)setAccessibilityValue:(NSString *)value;
- (void)setAccessibilityLanguage:(NSString *)language;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityCenterPoint:(CGPoint)point;
- (void)setAccessibilityContainer:(id)container;
- (void)setIsAccessibilityWindow:(BOOL)isWindow;
- (void)accessibilitySetIdentification:(id)identification;
- (id)accessibilityAttributeValue:(int)attribute;
- (id)accessibilityAttributeValue:(int)attribute forParameter:(id)parameter;
- (void)accessibilityPerformAction:(int)action withValue:(id)value;
- (void)_accessibilitySetValue:(id)value forAttribute:(int)attribute;
- (void)_accessibilityUnregister;
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event;
- (id)accessibilityHitTest:(CGPoint)point;
- (BOOL)_accessibilityIsFrameOutOfBounds;
@end

@interface NSObject (UIAccessibilitySafeCategory)
- (id)safeValueForKey:(NSString *)key;
- (id)safeValueForKeyPath:(NSString *)keyPath;
- (void)handleFailoversForClassNamed:(NSString *)className;
@end

#endif /* __OBJC__ */

#endif /* UIACCESSIBILITY_H */
