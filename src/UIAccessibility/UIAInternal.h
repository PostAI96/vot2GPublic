#ifndef UIA_INTERNAL_H
#define UIA_INTERNAL_H

#include "UIAccessibility.h"

#define UIA_HIDDEN __attribute__((visibility("hidden")))

/* Values the 3GS framework writes into the notification / action globals at start. */
enum {
    kUIAScreenChanged = 1000,
    kUIALayoutChanged = 1001,
    kUIAGSEventReceived = 1003,
    kUIAScreenLocked = 1004,
    kUIAValueChanged = 1005,
    kUIAAlert = 1006,
    kUIAWebPageLoaded = 1007,
    kUIAAnnouncement = 1008,
    kUIAElementScrolledByPage = 1009,
    kUIAAutoCorrectionMade = 1010,
    kUIAKeyboardKeySelected = 1012,
    kUIAAutoCorrectionDisplayed = 1013,
    kUIAKeyboardChanged = 1014,
    kUIASpringBoardReturn = 1015,
    kUIAElementMoved = 1016
};

/* Attribute ids carried over AXRuntime IPC (accessibilityAttributeValue:). */
enum {
    kUIAAttrLabel = 2001,
    kUIAAttrHint = 2002,
    kUIAAttrFrame = 2003,
    kUIAAttrTraits = 2004,
    kUIAAttrSelectedTextRange = 2005,
    kUIAAttrValue = 2006,
    kUIAAttrCenterPoint = 2007,
    kUIAAttrLanguage = 2008,
    kUIAAttrScrollStatus = 2009,
    kUIAAttrTextOperations = 2010,
    kUIAParamLabelForRange = 2500,
    kUIAParamNextElements = 2501,
    kUIAParamPreviousElements = 2502,
    kUIAAttrElementFirst = 3000,
    kUIAAttrElementLast = 3002,
    kUIAAttrElementArray = 3004,
    kUIAAttrGesturePracticeRegion = 9000
};

/* Action ids handled by -accessibilityPerformAction:withValue:. */
enum {
    kUIAActionZoomOut = 2001,
    kUIAActionZoomIn = 2002,
    kUIAActionScrollToVisible = 2003,
    kUIAActionIncrement = 2004,
    kUIAActionDecrement = 2005,
    kUIAActionScrollDownPage = 2006,
    kUIAActionScrollUpPage = 2007,
    kUIAActionScrollLeftPage = 2008,
    kUIAActionScrollRightPage = 2009,
    kUIAActionActivate = 2010,
    kUIAActionStartStopToggle = 2011,
    kUIAActionTextOperation = 2012,
    kUIAActionSetCurrentGesture = 9000
};

#ifdef __OBJC__

/* UIKit's informal container protocol (implemented by UIKit / the .axbundles). */
@interface NSObject (UIAccessibilityContainer)
- (NSInteger)accessibilityElementCount;
- (id)accessibilityElementAtIndex:(NSInteger)index;
- (NSInteger)indexOfAccessibilityElement:(id)element;
@end

/* Selectors UIAccessibility sends but does not implement itself; UIKit, SpringBoard, the
 * .axbundles, or the safe-category machinery provide them at run time. */
@interface NSObject (UIAccessibilityExternalSelectors)
- (void)accessibilityScrollDownPage;
- (void)accessibilityScrollUpPage;
- (void)accessibilityScrollRightPage;
- (void)accessibilityScrollLeftPage;
- (void)accessibilityScrollToVisible;
- (void)accessibilityZoomInAtPoint:(CGPoint)point;
- (void)accessibilityZoomOutAtPoint:(CGPoint)point;
- (void)accessibilityIncrement;
- (void)accessibilityDecrement;
- (void)accessibilityActivate;
- (void)accessibilityStartStopToggle;
- (void)accessibilityDisable;
- (void)_accessibilityInitialize;
- (BOOL)_accessibilityIsSystemWideServer;
- (id)_accessibilityScrollStatus;
- (NSArray *)_accessibilityTextOperations;
- (id)_accessibilityNextElementsWithCount:(unsigned long)count;
- (id)_accessibilityPreviousElementsWithCount:(unsigned long)count;
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view;
- (void)_accessibilitySetSelectedTextRange:(NSRange)range;
- (NSRange)_accessibilitySelectedTextRange;
- (CGRect)_accessibilityGesturePracticeRegion;
- (id)accessibilityLabelForRange:(NSRange *)range;
- (void)_accessibilityTextOperationAction:(NSString *)action;
- (void)_accessibilitySetCurrentGesture:(id)gesture;
- (void)_accessibilityCut;
- (void)_accessibilityCopy;
- (void)_accessibilityPaste;
- (void)_accessibilitySelect;
- (void)_accessibilitySelectAll;
- (BOOL)_accessibilityIsScrollAncestor;
- (BOOL)_accessibilityHasTextOperations;
- (BOOL)_accessibilityIsScrollable;
- (id)_accessibilityScrollAncestor;
- (id)_accessibilityScrollAncestorForSelector:(SEL)selector;
- (id)_accessibilityScrollParent;
- (id)_accessibilityTextViewTextOperationResponder;
- (NSArray *)_accessibilitySupplementaryHeaderViews;
- (NSArray *)_accessibilitySupplementaryFooterViews;
- (id)_accessibilityHitTestSupplementaryViews:(NSArray *)views point:(CGPoint)point withEvent:(UIEvent *)event;
- (id)accessibilityUserDefinedLanguage;
- (id)isAccessibilityUserDefinedElement;
- (id)accessibilityUserDefinedTraits;
- (id)isAccessibilityUserDefinedWindow;
- (id)accessibilityUserDefinedCenterPoint;
- (id)accessibilityUserDefinedFrame;
- (id)accessibilityUserDefinedHint;
- (id)accessibilityUserDefinedValue;
- (id)accessibilityUserDefinedLabel;
- (id)__original_forwardingTargetForSelector:(SEL)sel;
+ (BOOL)__original_resolveClassMethod:(SEL)sel;
@end

/* At run time installCategoryOnClassNamed: parks NSBundle's original implementation here. */
@interface NSBundleAccessibility_super (UIAOriginalNSBundleMethods)
- (BOOL)loadAndReturnError:(NSError **)error;
@end

#ifdef __cplusplus
extern "C" {
#endif
/* Creates (+1) the AXUIElement for a live element, caching the element on first use.
 * Exported, as on the 3GS (_createAXUIElementWithElement). */
extern AXUIElementRef _createAXUIElementWithElement(id element);
/* The live element for an AXUIElement uid (UIApp for kAXApplicationUID), or nil if it is not
 * in the element cache. Exported, as on the 3GS. */
extern id _elementForAXUIElementUniqueId(uint64_t uid);
#ifdef __cplusplus
}
#endif

#endif /* __OBJC__ */

/* Source file name used in the safe-category log lines (the 3GS build logged its SourceCache path). */
#define UIA_SAFE_CATEGORY_FILE "UIAccessibilitySafeCategory.m"

#endif /* UIA_INTERNAL_H */
