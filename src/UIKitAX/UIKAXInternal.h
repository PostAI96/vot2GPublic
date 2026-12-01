#ifndef UIKAX_INTERNAL_H
#define UIKAX_INTERNAL_H

/* Private header of the armv6 rewrite of the iPhone 3GS's
 * /System/Library/AccessibilityBundles/UIKit.axbundle/UIKit (iPhone OS 3.1.3): Milestone 5 core, text
 * and keyboard; Milestone 6 tables, web and PDF, pickers and media.
 * Reconstructed from analysis/ghidra/core/UIKit_axbundle.c and analysis/headers_3gs/UIKit_axbundle.h,
 * checked against the 3GS disassembly where Ghidra was unclear.
 *
 * How the bundle works: UIKit sends +_accessibilityStartServer to the principal class
 * UIAccessibilityBundle (a UIAccessibilityLoader subclass). That installs every "safe category":
 * a class <Target>Accessibility (superclass <Target>Accessibility_super, superclass
 * UIAccessibilitySafeCategory) whose methods, defined in the category
 * <Target>Accessibility (SafeCategory), UIAccessibility copies onto the real UIKit class <Target>; the
 * original implementations are parked on <Target>Accessibility_super so [super ...] still reaches
 * them. Plain ObjC categories (UIView (UIViewAccessibility), UILabel (UILabelAccessibility), ...)
 * are attached by the runtime when the bundle loads.
 *
 * Inside a safe-category method `self` is an instance of the UIKit target class, not of the
 * category class, so the target's ivars are only reached through -safeValueForKey: (as on the 3GS)
 * and its methods through the declarations below. */

#include "UIAccessibility.h"

#define UIKAX_HIDDEN __attribute__((visibility("hidden")))

/* VOT2G_SECURE_CHARACTER=1 (scripts/m5/build_uikit_ax.sh): the iPad's 3.2 secure text entry sound
 * announcement (VOT2GSecureCharacter.h, UIKAXKeyboard.m). Without it, the bundle is the 3GS port. */
#ifndef VOT2G_SECURE_CHARACTER
#define VOT2G_SECURE_CHARACTER 0
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* POSIX calls used by the VOT2G debug trace (libSystem). */
#define UIKAX_O_WRONLY 0x0001
#define UIKAX_O_APPEND 0x0008
#define UIKAX_O_CREAT 0x0200
extern int open(const char *path, int flags, ...);
extern long write(int fd, const void *buf, size_t nbyte); /* ssize_t */
extern int fchmod(int fd, mode_t mode);
extern const char *getprogname(void);
extern int vsnprintf(char *str, size_t size, const char *format, va_list ap);

/* GraphicsServices / CoreGraphics / libm calls the 3GS bundle makes (beyond the shared headers). */
extern CGFloat GSStatusBarHeight(void);
extern bool CGRectContainsRect(CGRect rect1, CGRect rect2);
extern CGRect CGRectIntegral(CGRect rect);
extern float ceilf(float x);
extern double floor(double x);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif

/* ---- The 3 non-ObjC exports of the 3GS bundle (nm -gU) ---- */

/* D __Failover: the UIAccessibilityBundle instance that answers selectors UITableViewCell, UIButton
 * and UIScrollView lack (see -handleFailoversForClassNamed:). Initialised data on the 3GS. */
extern id _Failover;

/* T accessibilityLocalizedString: key -> string from this bundle's Accessibility.strings, or nil
 * when the bundle cannot be found by its identifier. */
extern NSString *accessibilityLocalizedString(NSString *key);

/* T AXAddAccessibilityElementsFromSubviews: depth-first walk of `view` (last subview first) that
 * appends every visible accessibility element to `elements`. */
extern void AXAddAccessibilityElementsFromSubviews(id view, NSMutableArray *elements);

/* ---- VOT2G debug trace (not in the 3GS bundle; exports nothing) ----
 * While /var/tmp/vot2g-m5-debug exists, UIKAXTrace appends one line to /var/tmp/vot2g-m5-debug.log:
 *   <CFAbsoluteTime> <process name>[<pid>] VOT2G: <message>
 * opened O_APPEND and written with a single write(), because SpringBoard.axbundle's trace writes to
 * the same file from the same and other processes. Every format string passed in MUST begin with
 * "VOT2G: " so scripts/m5/check_uikit_ax.sh can tell these CFStrings from the 3GS ones. */
#define UIKAX_DEBUG_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define UIKAX_DEBUG_LOG_PATH "/var/tmp/vot2g-m5-debug.log"
UIKAX_HIDDEN extern BOOL UIKAXDebugEnabled(void);
UIKAX_HIDDEN extern void UIKAXTrace(NSString *format, ...);

/* Body of every +[<Target>Accessibility _initializeSafeCategory]: the 3GS sends
 * [self installCategoryOnClassNamed:@"<Target>"]; VOT2G adds a trace line (installed / target class
 * missing from this UIKit) while the debug flag exists. */
UIKAX_HIDDEN extern void UIKAXInstallCategoryOnClassNamed(Class category, NSString *targetClassName);

#ifdef __cplusplus
}
#endif

/* ---- Safe-category scaffolding ----
 * UIKAX_DECLARE_SAFE_CATEGORY(UIFooAccessibility) declares the class pair; after it, write
 *   UIKAX_DEFINE_SAFE_CATEGORY(UIFooAccessibility, @"UIFoo")
 *   @implementation UIFooAccessibility (SafeCategory) ... @end
 * which reproduces the 3GS metadata exactly: UIFooAccessibility_super (no methods),
 * UIFooAccessibility (+_initializeSafeCategory only) and the category holding the real methods. */
#define UIKAX_DECLARE_SAFE_CATEGORY(Name)                     \
    @interface Name##_super : UIAccessibilitySafeCategory    \
    @end                                                      \
    @interface Name : Name##_super                            \
    + (void)_initializeSafeCategory;                          \
    @end

#define UIKAX_DEFINE_SAFE_CATEGORY(Name, TargetLiteral)       \
    @implementation Name##_super                              \
    @end                                                      \
    @implementation Name                                      \
    + (void)_initializeSafeCategory {                         \
        UIKAXInstallCategoryOnClassNamed(self, TargetLiteral); \
    }                                                         \
    @end

/* ---- UIKit classes the 3GS bundle references directly (class refs bound to UIKit) ----
 * Layout is never relied on: vo2g_uikit.h pads UIView to its 33-byte 3.1.3 size, and nothing here
 * declares ivars. UIOldSliderControl is declared (with the ivars it reads directly) in its own file. */
@interface UILabel : UIView
@end
@interface UIControl : UIView
@end
@interface UIButton : UIControl
@end
@interface UISegmentedControl : UIControl
@end
@interface UITabBar : UIView
@end
@interface UIImage : NSObject
@end
@interface UIKeyboard : UIView
+ (id)activeKeyboard;
@end
@interface UIKeyboardImpl : UIView
+ (id)activeInstance;
@end
@interface UITextEffectsWindow : UIWindow
@end
@interface UITextField : UIControl
@end
@interface UITable : UIScroller
@end
@interface UITableView : UIScrollView
@end
@interface UITableCell : UIView
@end
@interface UIPreferencesTableCell : UITableCell
@end
@interface UIPreferencesTextTableCell : UIPreferencesTableCell
@end
@interface UIPasteboard : NSObject
+ (id)generalPasteboard;
@end
@interface CAContext : NSObject
+ (NSArray *)allContexts;
@end
@interface NSIndexPath : NSObject
@end

/* VOT2G: build-only layout fix, no behaviour change. UIKit's UIAccessibilityElement is 8 bytes on
 * 3.1.3 (isa + _storage at 0x4; 2G UIKit dump `@interface UIAccessibilityElement : NSObject //
 * instanceSize=8`). vo2g_uikit.h declares it without ivars, which would start this bundle's
 * UIAccessibilityElement subclasses' ivars at 0x4 instead of the 3GS 0x8. _storage is never touched. */
@interface UIAccessibilityElement () {
    id _storage;
}
@end

@interface NSMutableArray (UIKAXFoundation)
+ (id)array;
+ (id)arrayWithCapacity:(NSUInteger)capacity;
- (id)initWithCapacity:(NSUInteger)capacity;
- (void)removeLastObject;
- (void)addObjectsFromArray:(NSArray *)array;
- (void)removeObjectAtIndex:(NSUInteger)index;
- (void)sortUsingSelector:(SEL)comparator;
@end

@interface NSArray (UIKAXFoundation)
- (NSEnumerator *)reverseObjectEnumerator;
- (NSUInteger)indexOfObject:(id)anObject;
- (BOOL)containsObject:(id)anObject;
- (NSArray *)subarrayWithRange:(NSRange)range;
- (NSArray *)sortedArrayUsingSelector:(SEL)comparator;
- (id)firstObject;
@end

@interface NSEnumerator (UIKAXFoundation) <NSFastEnumeration>
- (NSArray *)allObjects;
- (id)nextObject;
@end

@interface NSString (UIKAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)args;
+ (id)stringWithFormat:(NSString *)format, ...;
- (NSUInteger)length;
- (BOOL)isEqualToString:(NSString *)aString;
- (NSString *)stringByAppendingFormat:(NSString *)format, ...;
- (NSInteger)integerValue;
- (unichar)characterAtIndex:(NSUInteger)index;
- (NSString *)lowercaseString;
- (NSString *)uppercaseString;
- (BOOL)hasPrefix:(NSString *)aString;
- (BOOL)hasSuffix:(NSString *)aString;
- (NSString *)substringFromIndex:(NSUInteger)from;
- (NSString *)substringToIndex:(NSUInteger)to;
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set;
@end

@interface NSNumber (UIKAXFoundation)
+ (NSNumber *)numberWithBool:(BOOL)value;
+ (NSNumber *)numberWithInteger:(NSInteger)value;
- (BOOL)boolValue;
- (NSInteger)integerValue;
@end

@interface NSBundle (UIKAXFoundation)
- (id)objectForInfoDictionaryKey:(NSString *)key;
@end

/* ---- Methods of UIKit and of other accessibility code that this bundle sends through `id` or to
 * `self` inside safe categories. One declaration per selector for the whole bundle, with the 3.1.3
 * types (they decide float / BOOL / struct-return code generation). File-local additions go in the
 * .m file, in a category named UIKAX<File>Selectors, after checking the selector is not here. ---- */
@interface NSObject (UIKAXSelectors)
/* UIView / UIWindow / UIApplication / CALayer */
- (CGFloat)alpha;
- (BOOL)isHidden;
- (BOOL)isHiddenOrHasHiddenAncestor;
- (BOOL)isOpaque;
- (BOOL)isUserInteractionEnabled;
- (BOOL)isEnabled;
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event;
- (id)hitTest:(CGPoint)point withEvent:(UIEvent *)event;
- (BOOL)isDescendantOfView:(id)view;
- (CGRect)convertRect:(CGRect)rect fromView:(id)view;
- (CGRect)convertRect:(CGRect)rect toWindow:(id)window;
- (CGRect)convertRect:(CGRect)rect fromWindow:(id)window;
- (CGPoint)convertPoint:(CGPoint)point toWindow:(id)window;
- (CGPoint)convertPoint:(CGPoint)point fromWindow:(id)window;
- (CGFloat)windowLevel;
- (id)keyWindow;
- (NSArray *)windows;
- (id)firstResponder;
- (id)nextResponder;
- (NSInteger)tag;
- (id)layer;
- (id)delegate;
- (CGFloat)opacity;
- (BOOL)acceptsGlobalPoint:(CGPoint)point;
- (CGPoint)convertPoint:(CGPoint)point fromLayer:(id)layer;
- (CGSize)size;
- (id)text;
- (id)title;
- (id)image;
- (BOOL)isSelected;
- (BOOL)isHighlighted;
- (void)sendActionsForControlEvents:(NSUInteger)events;
/* UIKit's informal accessibility container protocol */
- (NSInteger)accessibilityElementCount;
- (id)accessibilityElementAtIndex:(NSInteger)index;
- (NSInteger)indexOfAccessibilityElement:(id)element;
/* UIAccessibility private methods (NSObject (NSObjectAccessibility) and friends) */
- (id)accessibilityIdentification;
- (void)setAccessibilityIdentification:(id)identification;
- (BOOL)_accessibilityHasOrderedChildren;
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event;
- (id)__accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event;
- (BOOL)_accessibilityIgnoresMouseEvents;
- (BOOL)_accessibilityObscuresScreen;
- (BOOL)_accessibilityAllowsSiblingsWhenOvergrown;
- (BOOL)accessibilityIsWindow;
- (id)_accessibilityChildVendingParent;
- (NSArray *)_accessibilityElementsInContainer;
- (NSArray *)_accessibilityAccessibleElementsInView:(id)view;
- (CGRect)_accessibilityFrameForView:(id)view;
- (NSInteger)accessibilityCompareGeometry:(id)other;
- (void)_accessibilityPostNotification:(NSString *)name;
- (id)_accessibilityResponderElement;
- (BOOL)_accessibilityServesAsFirstResponder;
- (id)_accessibilitySummaryElement;
- (id)_accessibilityFirstElement;
- (id)_accessibilityMainWindow;
- (id)_accessibilityBundleIdentifier;
- (id)_accessibilityTypingCandidates;
- (id)_accessibilityUIWindowFindWithGlobalPoint:(CGPoint)point;
- (int)_accessibilityApplicationForPosition:(CGPoint)point;
- (void)accessibilityInitialize;
- (BOOL)_accessibilityIsSystemWideServer;
- (NSString *)_accessibilitySecureTextForString:(NSString *)string;
- (UIAccessibilityTraits)_accessibilityTextAreaTraits;
- (CGSize)_accessibilityContentSize;
@end

#endif /* __OBJC__ */

#endif /* UIKAX_INTERNAL_H */
