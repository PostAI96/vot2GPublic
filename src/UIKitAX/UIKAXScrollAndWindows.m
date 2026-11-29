#include "UIKAXInternal.h"

/* Scroll views, windows, transitions, view controllers and the responder text utilities of the 3GS
 * UIKit.axbundle (Milestone 5 core):
 *   UIScrollViewAccessibility / UIScrollerAccessibility (safe categories on UIScrollView and the
 *     older UIScroller): the three-finger scroll-by-page actions the AX server performs
 *     (accessibilityScrollUp/Down/Left/RightPage), the "page x of y" status they announce with
 *     UIAccessibilityElementScrolledByPageNotification, and scroll-to-visible for the cursor.
 *   UIWindowAccessibility, UITransitionViewAccessibility, UIViewControllerAccessibility: post
 *     UIAccessibilityScreenChangedNotification when a window comes to the front, a transition ends
 *     or a modal controller is presented or dismissed, so vot re-reads the screen.
 *   UIResponder (UITextAccessibilityUtilities), NSObject (UITextAccessibilityUtilities): the
 *     cut/copy/paste/select text operations.
 * Method order follows the 3GS method lists. */

/* -[UIScrollView contentInset] (3.1.3: {UIEdgeInsets=ffff}). Returned in memory, like CGRect. */
typedef struct {
    CGFloat top;
    CGFloat left;
    CGFloat bottom;
    CGFloat right;
} UIKAXEdgeInsets;

@interface UIPasteboard (UIKAXScrollSelectors)
- (NSString *)string;
@end

@interface NSObject (UIKAXScrollSelectors)
/* UIKit (2G UIKit: UIView (Rendering), UIScrollView, UIScroller, UIWindow, UITransitionView,
 * UIViewController, UIResponder) */
- (CGRect)visibleBounds;
- (UIKAXEdgeInsets)contentInset;
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated;
- (void)scrollRectToVisible:(CGRect)rect animated:(BOOL)animated;
- (void)scrollPointVisibleAtTopLeft:(CGPoint)point;
- (void)_orderFrontWithoutMakingKey;
- (void)_didCompleteTransition:(BOOL)finished;
- (void)dismissModalViewControllerWithTransition:(int)transition;
- (void)presentModalViewController:(id)controller withTransition:(int)transition;
- (void)dismissModalOverlayViewController;
- (void)presentModalViewController:(id)controller fromBarButtonItem:(id)item animated:(BOOL)animated;
- (void)setEditing:(BOOL)editing animated:(BOOL)animated;
- (BOOL)canPerformAction:(SEL)action withSender:(id)sender;
- (void)selectAll:(id)sender;
- (void)paste:(id)sender;
- (void)select:(id)sender;
- (void)cut:(id)sender;
- (void)copy:(id)sender;
/* WebKit text selection (UIWebDocumentView's selection view and frame) */
- (void)setVisible:(BOOL)visible;
- (void)setShowRangedSelection:(BOOL)show;
- (void)selectNSRange:(NSRange)range;
/* UIAccessibility (NSObject (NSObjectAccessibility) storage accessors) */
- (id)accessibilityUserDefinedFrame;
- (id)isAccessibilityUserDefinedWindow;
/* This file */
- (id)_accessibilityScrollStatus;
- (CGFloat)_accessibilityScrollHeightDistance;
- (CGFloat)_accessibilityScrollWidthDistance;
- (BOOL)_accessibilityShouldAnimateScroll;
- (id)_accessibilityTextViewTextOperationResponder;
- (void)_accessibilityPostPasteboardTextForOperation:(NSString *)operation;
@end

/* Which axis the last page scroll used; -_accessibilityScrollStatus reports pages along it.
 * The 3GS has one such file-static per source file (two local `__ScrollVertical` symbols in
 * __DATA,__data: 0x3091c for UIScroller, 0x3091d for UIScrollView), both initialised to 1.
 * VOT2G: both families share this file, so the two statics have distinct names. */
static BOOL _ScrollerScrollVertical = YES;
static BOOL _ScrollVertical = YES;

/* ---- UIScrollerAccessibility (UIScroller, the 2.x scroller still used by UITable) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIScrollerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIScrollerAccessibility, @"UIScroller")

@implementation UIScrollerAccessibility (SafeCategory)

- (void)accessibilityScrollRightPage {
    _ScrollerScrollVertical = NO;
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    CGFloat x = CGRectGetMinX(visible) + visible.size.width;
    CGFloat last = content.width - visible.size.width;
    if (x > last) {
        x = last;
    }
    [self scrollPointVisibleAtTopLeft:CGPointMake(x, visible.origin.y)];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollLeftPage {
    _ScrollerScrollVertical = NO;
    CGRect visible = [self visibleBounds];
    CGFloat x = visible.origin.x - visible.size.width;
    if (x < 0.0f) {
        x = 0.0f;
    }
    [self scrollPointVisibleAtTopLeft:CGPointMake(x, visible.origin.y)];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollDownPage {
    _ScrollerScrollVertical = YES;
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    CGFloat y = CGRectGetMinY(visible) + visible.size.height;
    CGFloat last = content.height - visible.size.height;
    if (y > last) {
        y = last;
    }
    [self scrollPointVisibleAtTopLeft:CGPointMake(visible.origin.x, y)];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollUpPage {
    _ScrollerScrollVertical = YES;
    CGRect visible = [self visibleBounds];
    CGFloat y = visible.origin.y - visible.size.height;
    if (y < 0.0f) {
        y = 0.0f;
    }
    [self scrollPointVisibleAtTopLeft:CGPointMake(visible.origin.x, y)];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

/* "page <current> of <pages>" (Accessibility.strings key scroll.page.summary) along the axis of the
 * last page scroll. */
- (id)_accessibilityScrollStatus {
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    CGFloat length;
    CGFloat offset;
    int pages;
    if (_ScrollerScrollVertical) {
        length = content.height;
        pages = (int)floorf(content.height / visible.size.height);
        offset = visible.origin.y;
    } else {
        length = content.width;
        pages = (int)floorf(content.width / visible.size.width);
        offset = visible.origin.x;
    }
    int page = (int)ceilf((CGFloat)pages * (offset / length));
    return [NSString stringWithFormat:accessibilityLocalizedString(@"scroll.page.summary"), page + 1, pages + 1];
}

/* Scrolls `frame` (in this scroller, or `view`'s bounds when a view is given) into the visible area,
 * which loses 20 points at the top (status bar). As on the 3GS, the horizontal tests use the frame's
 * origin.x on both sides. */
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view {
    CGRect visible = [self visibleBounds];
    if (view != nil) {
        frame = [view convertRect:[view bounds] toView:(UIView *)self];
    } else {
        frame = [self convertRect:frame fromView:nil];
    }
    if (CGRectContainsRect(visible, frame)) {
        return;
    }
    visible.size.height -= 20.0f;
    visible.origin.y += 20.0f;
    if (frame.origin.x < CGRectGetMinX(visible) || CGRectGetMidY(frame) < CGRectGetMinY(visible) ||
        frame.origin.x > CGRectGetMaxX(visible) || CGRectGetMidY(frame) > CGRectGetMaxY(visible)) {
        [self scrollRectToVisible:frame animated:NO];
    }
}

- (CGSize)_accessibilityContentSize {
    return [[self safeValueForKey:@"_contentSize"] sizeValue];
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

@end

/* ---- UIScrollViewAccessibility ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIScrollViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIScrollViewAccessibility, @"UIScrollView")

@implementation UIScrollViewAccessibility (SafeCategory)

/* The user-defined frame, else the inherited frame moved in by the content inset (as on the 3GS:
 * x += left and width -= right, y += top and height -= bottom). */
- (CGRect)accessibilityFrame {
    id userFrame = [self accessibilityUserDefinedFrame];
    if (userFrame != nil) {
        return [userFrame rectValue];
    }
    CGRect frame = [super accessibilityFrame];
    UIKAXEdgeInsets inset = [self contentInset];
    CGRect result;
    result.origin.x = frame.origin.x + inset.left;
    result.size.width = frame.size.width - inset.right;
    result.origin.y = frame.origin.y + inset.top;
    result.size.height = frame.size.height - inset.bottom;
    return result;
}

- (void)accessibilityScrollLeftPage {
    _ScrollVertical = NO;
    CGRect visible = [self visibleBounds];
    CGFloat x = visible.origin.x - [self _accessibilityScrollWidthDistance];
    if (x < 0.0f) {
        x = 0.0f;
    }
    [self setContentOffset:CGPointMake(x, visible.origin.y) animated:[self _accessibilityShouldAnimateScroll]];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollRightPage {
    _ScrollVertical = NO;
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    if (content.width > visible.size.width) {
        CGFloat distance = [self _accessibilityScrollWidthDistance];
        CGFloat x = distance + CGRectGetMinX(visible);
        CGFloat last = content.width - distance;
        if (x > last) {
            x = last;
        }
        [self setContentOffset:CGPointMake(x, visible.origin.y) animated:[self _accessibilityShouldAnimateScroll]];
    }
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollDownPage {
    _ScrollVertical = YES;
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    if (content.height > visible.size.height) {
        CGFloat distance = [self _accessibilityScrollHeightDistance];
        CGFloat y = distance + CGRectGetMinY(visible);
        CGFloat last = content.height - distance;
        if (y > last) {
            y = last;
        }
        [self setContentOffset:CGPointMake(visible.origin.x, y) animated:[self _accessibilityShouldAnimateScroll]];
    }
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollUpPage {
    _ScrollVertical = YES;
    CGRect visible = [self visibleBounds];
    CGFloat y = visible.origin.y - [self _accessibilityScrollHeightDistance];
    if (y < 0.0f) {
        y = 0.0f;
    }
    [self setContentOffset:CGPointMake(visible.origin.x, y) animated:[self _accessibilityShouldAnimateScroll]];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

/* "page <current> of <pages>" along the axis of the last page scroll. */
- (id)_accessibilityScrollStatus {
    CGRect visible = [self visibleBounds];
    CGSize content = [self _accessibilityContentSize];
    CGFloat length;
    CGFloat offset;
    int pages;
    if (_ScrollVertical) {
        length = content.height;
        pages = (int)floorf(content.height / visible.size.height);
        offset = visible.origin.y;
    } else {
        length = content.width;
        pages = (int)floorf(content.width / visible.size.width);
        offset = visible.origin.x;
    }
    int page = (int)ceilf((CGFloat)pages * (offset / length));
    return [NSString stringWithFormat:accessibilityLocalizedString(@"scroll.page.summary"), page + 1, pages + 1];
}

/* One page is one visible height / width. */
- (CGFloat)_accessibilityScrollHeightDistance {
    return [self visibleBounds].size.height;
}

- (CGFloat)_accessibilityScrollWidthDistance {
    return [self visibleBounds].size.width;
}

- (BOOL)_accessibilityShouldAnimateScroll {
    return NO;
}

/* Scrolls `frame` (in this scroll view, or `view`'s bounds when a view is given) into the visible
 * area less the 20-point status bar band at the top, unless it is already inside. */
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view {
    CGRect visible = [self visibleBounds];
    if (view != nil) {
        frame = [view convertRect:[view bounds] toView:(UIView *)self];
    } else {
        frame = [self convertRect:frame fromView:nil];
    }
    visible.size.height -= 20.0f;
    visible.origin.y += 20.0f;
    if (CGRectGetMinX(frame) < CGRectGetMinX(visible) || CGRectGetMidY(frame) < CGRectGetMinY(visible) ||
        CGRectGetMaxX(frame) > CGRectGetMaxX(visible) || CGRectGetMidY(frame) > CGRectGetMaxY(visible)) {
        [self scrollRectToVisible:frame animated:NO];
    }
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

@end

/* ---- UIViewControllerAccessibility: a screen change after every modal presentation, dismissal and
 * edit-mode switch ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIViewControllerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIViewControllerAccessibility, @"UIViewController")

@implementation UIViewControllerAccessibility (SafeCategory)

- (void)dismissModalViewControllerWithTransition:(int)transition {
    [super dismissModalViewControllerWithTransition:transition];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)presentModalViewController:(id)controller withTransition:(int)transition {
    [super presentModalViewController:controller withTransition:transition];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)dismissModalOverlayViewController {
    [super dismissModalOverlayViewController];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)presentModalViewController:(id)controller fromBarButtonItem:(id)item animated:(BOOL)animated {
    [super presentModalViewController:controller fromBarButtonItem:item animated:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- UIWindowAccessibility ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIWindowAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIWindowAccessibility, @"UIWindow")

@implementation UIWindowAccessibility (SafeCategory)

/* An enabled window brought to the front changes the screen. */
- (void)_orderFrontWithoutMakingKey {
    [super _orderFrontWithoutMakingKey];
    if ([[self safeValueForKey:@"isEnabled"] boolValue]) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

/* Every window is an accessibility window unless the app said otherwise. */
- (BOOL)accessibilityIsWindow {
    if ([self isAccessibilityUserDefinedWindow] == nil) {
        return YES;
    }
    return [[self isAccessibilityUserDefinedWindow] boolValue];
}

/* UIWindow warps points for zoomed/offset windows; under accessibility the point is used as is. */
- (CGPoint)warpPoint:(CGPoint)point {
    return point;
}

@end

/* ---- UITransitionViewAccessibility ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITransitionViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITransitionViewAccessibility, @"UITransitionView")

@implementation UITransitionViewAccessibility (SafeCategory)

- (void)_didCompleteTransition:(BOOL)finished {
    [super _didCompleteTransition:finished];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- Text operations on any responder (VoiceOver's rotor edit actions) ---- */

@implementation UIResponder (UITextAccessibilityUtilities)

- (id)_accessibilityTextViewTextOperationResponder {
    return self;
}

- (void)_accessibilitySelectAll {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if ([responder canPerformAction:@selector(selectAll:) withSender:nil]) {
        [responder selectAll:nil];
    }
}

- (void)_accessibilityPaste {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if ([responder canPerformAction:@selector(paste:) withSender:nil]) {
        [responder paste:nil];
    }
}

- (void)_accessibilitySelect {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if ([responder canPerformAction:@selector(select:) withSender:nil]) {
        [responder select:nil];
    }
}

- (void)_accessibilityCut {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if ([responder canPerformAction:@selector(cut:) withSender:nil]) {
        [responder cut:nil];
        [self _accessibilityPostPasteboardTextForOperation:(NSString *)kAXTextOperationActionCut];
    }
}

- (void)_accessibilityCopy {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if ([responder canPerformAction:@selector(copy:) withSender:nil]) {
        [responder copy:nil];
        [self _accessibilityPostPasteboardTextForOperation:(NSString *)kAXTextOperationActionCopy];
    }
}

- (NSArray *)_accessibilityTextOperations {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    NSMutableArray *operations = [NSMutableArray array];
    if ([responder canPerformAction:@selector(copy:) withSender:nil]) {
        [operations addObject:(id)kAXTextOperationActionCopy];
    }
    if ([responder canPerformAction:@selector(select:) withSender:nil]) {
        [operations addObject:(id)kAXTextOperationActionSelect];
    }
    if ([responder canPerformAction:@selector(cut:) withSender:nil]) {
        [operations addObject:(id)kAXTextOperationActionCut];
    }
    if ([responder canPerformAction:@selector(paste:) withSender:nil]) {
        [operations addObject:(id)kAXTextOperationActionPaste];
    }
    if ([responder canPerformAction:@selector(selectAll:) withSender:nil]) {
        [operations addObject:(id)kAXTextOperationActionSelectAll];
    }
    return operations;
}

- (BOOL)_accessibilityHasTextOperations {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    return [responder canPerformAction:@selector(copy:) withSender:nil] ||
           [responder canPerformAction:@selector(paste:) withSender:nil] ||
           [responder canPerformAction:@selector(select:) withSender:nil] ||
           [responder canPerformAction:@selector(cut:) withSender:nil] ||
           [responder canPerformAction:@selector(selectAll:) withSender:nil];
}

/* Announces the pasteboard text after a cut or copy, followed by the localized operation name
 * ("<text>, <operation>"). */
- (void)_accessibilityPostPasteboardTextForOperation:(NSString *)operation {
    NSString *text = [[UIPasteboard generalPasteboard] string];
    if ([text length] == 0) {
        return;
    }
    if ([operation length] != 0) {
        text = [text stringByAppendingFormat:@", %@", accessibilityLocalizedString(operation)];
    }
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text);
}

@end

/* Text selection in web-backed text (UIWebDocumentView): only acts when the receiver's content
 * belongs to a WebView. The begin/endSelectionChange "keys" are WebKit methods called through
 * -safeValueForKey:, as on the 3GS. */
@implementation NSObject (UITextAccessibilityUtilities)

- (void)_accessibilitySetTextSelection:(NSRange)range {
    id selectionView = [self safeValueForKey:@"selectionView"];
    id webView = [[self safeValueForKey:@"content"] safeValueForKey:@"webView"];
    if ([webView isKindOfClass:NSClassFromString(@"WebView")]) {
        [selectionView setVisible:YES];
        [selectionView setShowRangedSelection:YES];
        [self safeValueForKey:@"beginSelectionChange"];
        [[webView safeValueForKey:@"selectedFrame"] selectNSRange:range];
        [(id)self setNeedsDisplay];
        [self safeValueForKey:@"endSelectionChange"];
    }
}

@end
