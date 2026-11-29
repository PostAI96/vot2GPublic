#include "UIKAXInternal.h"

/* The plain ObjC categories this bundle adds to UIKit's base classes, and the bundle's C helpers:
 *   UIView (UIViewAccessibility)      element discovery, ordering, hit testing, frames: what vot's
 *                                     touch exploration and flick navigation walk on every screen
 *   UIView (UIAXTextField)            secure-text and text-area traits used by the text fields
 *   UILabel (UILabelAccessibility)    labels are static text elements when they have text
 *   UIScrollView (UIAXPrivate)        -_accessibilityContentSize
 *   NSObject (WebViewAccessibilityAdditions), NSObject (AXTableChildren),
 *   UIAccessibilityElement (UITableViewCellChildExtensions)  defaults used by web and table code
 * These categories are attached by the runtime when the bundle loads, so on UIView they override
 * UIKit's and UIAccessibility's NSObject defaults; [super ...] reaches those. */

@interface NSObject (UIKAXViewSelectors)
- (id)accessibilityUserDefinedFrame;
- (id)accessibilityUserDefinedTraits;
- (id)accessibilityUserDefinedLabel;
- (id)isAccessibilityUserDefinedElement;
- (id)isAccessibilityUserDefinedWindow;
- (id)_accessibilityScrollParent;
- (NSArray *)_accessibilitySupplementaryHeaderViews;
- (NSArray *)_accessibilitySupplementaryFooterViews;
- (void)accessibilityActivate;
- (void)_accessibilityUnregister;
- (id)objectAtIndex:(NSUInteger)index;
- (id)objectForKey:(id)key;
- (void)setObject:(id)object forKey:(id)key;
- (float)floatValue;
- (unsigned long long)unsignedLongLongValue;
- (CGSize)sizeValue;
- (CGRect)rectValue;
@end

/* UIKit exports */
extern CGSize CGSizeFromString(NSString *string);
extern NSString *NSStringFromCGSize(CGSize size);

@interface UIKeyboardImpl (UIKAXViewSelectors)
+ (id)sharedInstance;
@end

@interface UIView (UIKAXPrivateUIKit)
- (CGRect)convertRect:(CGRect)rect toWindow:(id)window;
@end

/* ---- C helpers ---- */

/* A view takes part in element discovery when it receives touches, is visible and is on screen. */
static BOOL __shouldProcessView(id view) {
    if ([view _accessibilityIgnoresMouseEvents] || [view isHiddenOrHasHiddenAncestor] || [view alpha] == 0.0f) {
        return NO;
    }
    return [view _accessibilityIsFrameOutOfBounds] ? NO : YES;
}

void AXAddAccessibilityElementsFromSubviews(id view, NSMutableArray *elements) {
    NSMutableArray *stack = [[NSMutableArray allocWithZone:NULL] initWithObjects:view, nil];
    while ([stack count] != 0) {
        id current = [[stack lastObject] retain];
        [stack removeLastObject];
        if (__shouldProcessView(current)) {
            if ([current isAccessibilityElement]) {
                [elements addObject:current];
            } else {
                for (id subview in [current subviews]) {
                    if (__shouldProcessView(subview)) {
                        [stack addObject:subview];
                    }
                }
            }
        }
        [current release];
    }
    [stack release];
}

/* Sorts one subview into the discovery: a plain container goes onto `queue` to be walked later
 * (returns YES); an element or a container with ordered children goes into `elements`, preceded and
 * followed by the elements of its supplementary header and footer views (returns NO). */
static BOOL __assignViewToArray(id view, NSMutableArray *elements, NSMutableArray *queue) {
    if (!__shouldProcessView(view)) {
        return NO;
    }
    BOOL isElement = [view isAccessibilityElement];
    if (![view _accessibilityHasOrderedChildren] && !isElement) {
        [queue addObject:view];
        return YES;
    }
    for (id header in [view _accessibilitySupplementaryHeaderViews]) {
        if (__shouldProcessView(header)) {
            if ([header _accessibilityHasOrderedChildren]) {
                [elements addObject:header];
            } else {
                AXAddAccessibilityElementsFromSubviews(header, elements);
            }
        }
    }
    [elements addObject:view];
    for (id footer in [view _accessibilitySupplementaryFooterViews]) {
        if (__shouldProcessView(footer)) {
            if ([footer _accessibilityHasOrderedChildren]) {
                [elements addObject:footer];
            } else {
                AXAddAccessibilityElementsFromSubviews(footer, elements);
            }
        }
    }
    return NO;
}

/* ---- UIView (UIViewAccessibility) ---- */

@implementation UIView (UIViewAccessibility)

- (BOOL)_accessibilityObscuresScreen {
    return NO;
}

/* NSNotFound: a plain view is not an accessibility container (the UIKit default would be 0). */
- (NSInteger)accessibilityElementCount {
    return 0x7fffffff;
}

- (BOOL)_accessibilityIgnoresMouseEvents {
    return NO;
}

- (BOOL)_accessibilityAllowsSiblingsWhenOvergrown {
    return NO;
}

- (void)accessibilityActivate {
    [[self superview] accessibilityActivate];
}

/* Elements before this one in its container (nearest first). `count` is ignored, as on the 3GS. */
- (id)_accessibilityPreviousElementsWithCount:(unsigned long)count {
    (void)count;
    id parent = [self _accessibilityChildVendingParent];
    NSArray *elements = [parent _accessibilityElementsInContainer];
    NSUInteger ownIndex = [elements indexOfObject:self];
    NSUInteger index = ownIndex;
    if (ownIndex == 0x7fffffff && self != parent) {
        index = [elements indexOfObject:parent];
    }
    if (index == 0x7fffffff) {
        return nil;
    }
    if ([parent _accessibilityHasOrderedChildren] && (self == parent || ownIndex == 0x7fffffff)) {
        index = index + 1; /* the ordered container itself comes first */
    } else if (index == 0) {
        return nil;
    }
    return [[[elements subarrayWithRange:NSMakeRange(0, index)] reverseObjectEnumerator] allObjects];
}

/* The outermost ancestor container with ordered children, else self. */
- (id)_accessibilityChildVendingParent {
    id parent = nil;
    for (id container = self; container != nil;) {
        container = [container accessibilityContainer];
        if ([container _accessibilityHasOrderedChildren]) {
            parent = container;
        }
    }
    return (parent != nil) ? parent : self;
}

- (BOOL)accessibilityIsWindow {
    if ([self isAccessibilityUserDefinedWindow] == nil) {
        return NO;
    }
    return [[self isAccessibilityUserDefinedWindow] boolValue];
}

- (void)_accessibilityPostNotification:(NSString *)name {
    if ([name isEqualToString:@"AXLayoutChange"] && UIAccessibilityLayoutChangedNotification != 0) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)_accessibilityFinalize {
    _UIAccessibilityRemoveFromNotificationCache(self);
    [self _accessibilityUnregister];
}

- (CGRect)accessibilityFrame {
    id frame = [self accessibilityUserDefinedFrame];
    if (frame == nil) {
        return [self _accessibilityFrameForView:self];
    }
    return [frame rectValue];
}

/* `view`'s bounds in screen coordinates (window coordinates of its window, converted to the screen).
 * A window whose frame starts below y = 400 is not the screen window, so the first application
 * window is used; so is the key window for the text-effects (keyboard) window. */
- (CGRect)_accessibilityFrameForView:(id)view {
    id window = [view window];
    if ([window frame].origin.y > 400.0f) {
        window = [[UIApp windows] objectAtIndex:0];
    }
    if ([window isKindOfClass:[UITextEffectsWindow class]]) {
        window = [UIApp keyWindow];
    }
    CGRect frame = [view convertRect:[view bounds] toView:window];
    frame = [window convertRect:frame toWindow:nil];
    return frame;
}

- (id)accessibilityContainer {
    id container = [super accessibilityContainer];
    if (container == nil) {
        container = [self superview];
    }
    return container;
}

- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self accessibilityElementCount] == 0x7fffffff) {
        return [self __accessibilityHitTest:point withEvent:event];
    }
    return [super _accessibilityHitTest:point withEvent:event];
}

- (BOOL)isAccessibilityElement {
    return [super isAccessibilityElement];
}

- (UIAccessibilityTraits)accessibilityTraits {
    id traits = [self accessibilityUserDefinedTraits];
    if (traits == nil) {
        return [super accessibilityTraits];
    }
    return [traits unsignedLongLongValue];
}

/* Hit testing for a plain view: an accessibility element that contains the point answers itself;
 * otherwise the subviews are asked front to back; a view that hides the whole screen (or says it
 * obscures it) answers itself so nothing behind it is reached. A point outside the view is handed to
 * whatever UIKit's own hit test finds there, unless that is an ancestor. */
- (id)__accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self _accessibilityIgnoresMouseEvents]) {
        return nil;
    }
    if (![self pointInside:point withEvent:event]) {
        id hit = [self hitTest:point withEvent:event];
        if (hit == nil || [self isDescendantOfView:hit]) {
            return nil;
        }
        return [hit _accessibilityHitTest:[hit convertPoint:point fromView:self] withEvent:event];
    }
    if ([self isAccessibilityElement] && [self alpha] > 0.0f) {
        return self;
    }
    NSArray *subviews = [self subviews];
    CGSize screen = GSMainScreenSize();
    for (NSInteger i = (NSInteger)[subviews count] - 1; i >= 0; i--) {
        id subview = [subviews objectAtIndex:i];
        if ([subview alpha] == 0.0f || [subview isHidden]) {
            continue;
        }
        id found = [subview _accessibilityHitTest:[subview convertPoint:point fromView:self] withEvent:event];
        if (found != nil) {
            return found;
        }
    }
    BOOL obscures = [self _accessibilityObscuresScreen];
    if (!obscures) {
        if ([self isHidden] || !([self alpha] > 0.0f) || ![self isOpaque] || ![self isUserInteractionEnabled] ||
            [self accessibilityIsWindow]) {
            return nil;
        }
    }
    CGRect frame = [self frame];
    BOOL fullScreen = NO;
    if (frame.size.width >= screen.width) {
        fullScreen = (frame.size.height + GSStatusBarHeight() >= screen.height) ? YES : NO;
    }
    return (fullScreen || obscures) ? self : nil;
}

/* The elements inside `view`, found depth first (front subview first) without the window logic of
 * -_accessibilityElementsInContainer and unsorted. */
- (NSArray *)_accessibilityAccessibleElementsInView:(id)view {
    NSMutableArray *elements = [NSMutableArray array];
    NSMutableArray *queue = [[NSMutableArray allocWithZone:NULL] init];
    [queue addObject:view];
    while ([queue count] != 0) {
        id current = [[queue lastObject] retain];
        [queue removeLastObject];
        if ([current isAccessibilityElement]) {
            [elements addObject:current];
        } else {
            for (id subview in [[[current subviews] reverseObjectEnumerator] allObjects]) {
                __assignViewToArray(subview, elements, queue);
            }
        }
        [current release];
    }
    [queue release];
    return elements;
}

/* Every accessibility element on screen for the window this view is in, sorted into reading order
 * by -accessibilityCompareGeometry:. Which windows are walked: the status bar window alone when the
 * view is in it; an alert window (UIKit's or SpringBoard's) alone; otherwise the frontmost enabled,
 * visible window, the keyboard (text effects) window when it has content, and the key window. A
 * full-screen container stops its siblings behind it from being walked, and elements entirely
 * under the keyboard are skipped unless they are in the keyboard window. */
- (NSArray *)_accessibilityElementsInContainer {
    static Class AlertWindow = Nil;
    static Class SBStatusWindow = Nil;
    static Class TextEffectsWindow = Nil;
    static Class SBAlertWindow = Nil;
    NSMutableArray *queue = [[NSMutableArray allocWithZone:NULL] initWithCapacity:8];
    if (AlertWindow == Nil) {
        AlertWindow = NSClassFromString(@"_UIAlertOverlayWindow");
        SBStatusWindow = NSClassFromString(@"SBStatusWindow");
        TextEffectsWindow = NSClassFromString(@"UITextEffectsWindow");
        SBAlertWindow = NSClassFromString(@"SBAlertWindow");
    }
    id window = [self window];
    CGRect keyboardFrame = CGRectZero;
    id keyboardWindow = nil;
    id topWindow = nil;

    if ([window isKindOfClass:SBStatusWindow]) {
        [queue addObject:window];
    } else {
        if ([self isKindOfClass:AlertWindow] || [self isKindOfClass:SBAlertWindow]) {
            topWindow = self;
        } else if ([window isKindOfClass:AlertWindow] || [window isKindOfClass:SBAlertWindow]) {
            topWindow = window;
        } else {
            CGFloat topLevel = -3.4028234663852886e+38f; /* -FLT_MAX */
            for (id candidate in [[[UIApp windows] reverseObjectEnumerator] allObjects]) {
                if (![candidate accessibilityIsWindow] || !(topLevel < [candidate windowLevel]) || ![candidate isEnabled] ||
                    !([candidate alpha] > 0.0f) || [candidate isKindOfClass:SBStatusWindow]) {
                    continue;
                }
                if ([candidate isKindOfClass:TextEffectsWindow]) {
                    if ([[candidate subviews] count] != 0) {
                        keyboardFrame = [[UIKeyboard activeKeyboard] accessibilityFrame];
                        [queue addObject:candidate];
                        keyboardWindow = candidate;
                    }
                } else {
                    topLevel = [candidate windowLevel];
                    topWindow = candidate;
                }
            }
            id keyWindow = [UIApp keyWindow];
            if (keyWindow != nil) {
                if (topWindow == nil || ![topWindow isEqual:keyWindow]) {
                    [queue addObject:keyWindow];
                }
            } else if (window != nil) {
                [queue addObject:window];
            }
        }
        if (topWindow != nil && ![queue containsObject:topWindow]) {
            [queue addObject:topWindow];
        }
        if ([self accessibilityIsWindow] && ![queue containsObject:self]) {
            [queue addObject:self];
        }
    }

    NSMutableArray *elements = [[NSMutableArray allocWithZone:NULL] initWithCapacity:8];
    CGSize screen = GSMainScreenSize();
    CGFloat usableHeight = screen.height - GSStatusBarHeight();
    BOOL keyboardFrameValid = (keyboardFrame.size.width > 0.0f && keyboardFrame.size.height > 0.0f &&
                               keyboardFrame.origin.x >= 0.0f && keyboardFrame.origin.y >= 0.0f) ? YES : NO;
    id currentWindow = nil;
    while ([queue count] != 0) {
        id view = [[queue lastObject] retain];
        if ([view accessibilityIsWindow]) {
            currentWindow = view;
        }
        [queue removeLastObject];
        for (id subview in [[[view subviews] reverseObjectEnumerator] allObjects]) {
            if (currentWindow != keyboardWindow && keyboardFrameValid &&
                CGRectContainsRect(keyboardFrame, [subview accessibilityFrame])) {
                continue;
            }
            BOOL queued = __assignViewToArray(subview, elements, queue);
            CGRect frame = [subview frame];
            if (frame.size.width >= screen.width && frame.size.height + GSStatusBarHeight() >= usableHeight && queued &&
                ![subview _accessibilityAllowsSiblingsWhenOvergrown]) {
                break;
            }
        }
        [view release];
    }
    [queue release];
    [elements sortUsingSelector:@selector(accessibilityCompareGeometry:)];
    return [elements autorelease];
}

/* Reading-order comparison for -sortUsingSelector:, by status bar orientation (1 portrait,
 * 2 upside down, 3 and 4 landscape). An element inside a scroll view against one outside is placed
 * by the scroll view's origin. Otherwise elements whose leading edges are within 4 points are on the
 * same row and compare across it; other rows compare down the screen; ties fall to the far edge. */
- (NSInteger)accessibilityCompareGeometry:(id)other {
    CGRect a = [self accessibilityFrame];
    CGRect b = [other accessibilityFrame];
    int orientation = [UIApp statusBarOrientation];
    id selfParent = [self _accessibilityScrollParent];
    id otherParent = [other _accessibilityScrollParent];

    if (selfParent != nil && otherParent == nil) {
        CGRect p = [selfParent accessibilityFrame];
        switch (orientation) {
        case 1: return (b.origin.y > p.origin.y) ? -1 : 1;
        case 2: return (b.origin.y < p.origin.y) ? -1 : 1;
        case 3: return (b.origin.x < p.origin.x) ? -1 : 1;
        case 4: return (b.origin.x > p.origin.x) ? -1 : 1;
        }
    }
    if (otherParent != nil && selfParent == nil) {
        CGRect q = [otherParent accessibilityFrame];
        switch (orientation) {
        case 1: return (a.origin.y > q.origin.y) ? 1 : -1;
        case 2: return (a.origin.y < q.origin.y) ? 1 : -1;
        case 3: return (a.origin.x < q.origin.x) ? 1 : -1;
        case 4: return (a.origin.x > q.origin.x) ? 1 : -1;
        }
    }

    BOOL sameRow = NO;
    BOOL known = YES;
    CGFloat delta = 0.0f;
    switch (orientation) {
    case 1:
    case 2:
        delta = a.origin.y - b.origin.y;
        break;
    case 3:
        delta = CGRectGetMaxX(a) - CGRectGetMaxX(b);
        break;
    case 4:
        delta = a.origin.x - b.origin.x;
        break;
    default:
        known = NO;
        break;
    }
    if (known) {
        int distance = (int)delta;
        if (distance < 0) {
            distance = -distance;
        }
        sameRow = ((CGFloat)distance < 4.0f) ? YES : NO;
    }

    if (sameRow) {
        switch (orientation) {
        case 1:
            if (a.origin.x > b.origin.x) return 1;
            if (a.origin.x < b.origin.x) return -1;
            break;
        case 2:
            if (a.origin.x < b.origin.x) return 1;
            if (a.origin.x > b.origin.x) return -1;
            break;
        case 3:
            if (a.origin.y > b.origin.y) return 1;
            if (a.origin.y < b.origin.y) return -1;
            break;
        case 4:
            if (a.origin.y < b.origin.y) return 1;
            if (a.origin.y > b.origin.y) return -1;
            break;
        }
    } else {
        switch (orientation) {
        case 1:
            if (a.origin.y > b.origin.y) return 1;
            if (a.origin.y < b.origin.y) return -1;
            break;
        case 2:
            if (a.origin.y < b.origin.y) return 1;
            if (a.origin.y > b.origin.y) return -1;
            break;
        case 3:
            if (CGRectGetMaxX(a) < CGRectGetMaxX(b)) return 1;
            if (CGRectGetMaxX(a) > CGRectGetMaxX(b)) return -1;
            break;
        case 4:
            if (a.origin.x > b.origin.x) return 1;
            if (a.origin.x < b.origin.x) return -1;
            break;
        }
    }
    switch (orientation) {
    case 1: return (CGRectGetMaxY(a) >= CGRectGetMaxY(b)) ? 1 : -1;
    case 2: return (CGRectGetMaxY(a) <= CGRectGetMaxY(b)) ? 1 : -1;
    case 3: return (CGRectGetMaxX(a) <= CGRectGetMaxX(b)) ? 1 : -1;
    case 4: return (CGRectGetMaxX(a) >= CGRectGetMaxX(b)) ? 1 : -1;
    }
    return 1;
}

/* Localized names for UIBarButtonSystemItem-style tags (toolbar and navigation bar buttons). */
+ (id)_accessibilityTitleForSystemTag:(int)tag {
    NSString *key;
    switch (tag) {
    case 4: key = @"uibutton.navbar.add.button.title"; break;
    case 7: key = @"compose.button"; break;
    case 8: key = @"reply.button"; break;
    case 9: key = @"action.button"; break;
    case 10: key = @"organize.button"; break;
    case 11: key = @"bookmarks.button"; break;
    case 12: key = @"search.button"; break;
    case 13: key = @"refresh.button"; break;
    case 14: key = @"stop.button"; break;
    case 15: key = @"camera.button"; break;
    case 17: key = @"play.button"; break;
    case 18: key = @"pause.button"; break;
    case 19: key = @"rewind.button"; break;
    case 20: key = @"fastforward.button"; break;
    case -11:
    case -10:
    case 16:
    case 110: key = @"garbage.toolbar.button.text"; break;
    case -9: key = @"info.toolbar.button.text"; break;
    case -7: key = @"viewlist.toolbar.button.text"; break;
    case -6:
    case 3: key = @"save.toolbar.button.text"; break;
    case -5:
    case 2: key = @"edit.toolbar.button.text"; break;
    case -3: key = @"new.toolbar.button.text"; break;
    case -2:
    case 1: key = @"cancel.toolbar.button.text"; break;
    case -1: key = @"done.toolbar.button.text"; break;
    default: return nil;
    }
    return accessibilityLocalizedString(key);
}

/* Elements after this one in its container. `count` is ignored, as on the 3GS. */
- (id)_accessibilityNextElementsWithCount:(unsigned long)count {
    (void)count;
    id parent = [self _accessibilityChildVendingParent];
    NSArray *elements = [parent _accessibilityElementsInContainer];
    NSUInteger ownIndex = [elements indexOfObject:self];
    NSUInteger index = ownIndex;
    if (ownIndex == 0x7fffffff && self != parent) {
        index = [elements indexOfObject:parent];
    }
    if (index == 0x7fffffff) {
        return nil;
    }
    NSUInteger total;
    if ([parent _accessibilityHasOrderedChildren] && (self == parent || ownIndex == 0x7fffffff)) {
        total = [elements count]; /* start at the ordered container itself */
    } else {
        total = [elements count];
        if (index == total - 1) {
            return nil;
        }
        index = index + 1;
    }
    return [elements subarrayWithRange:NSMakeRange(index, total - index)];
}

@end

/* ---- UIView (UIAXTextField) ---- */

@implementation UIView (UIAXTextField)

/* Traits of an editable text area: secure entry, autocorrection (explicitly on, or default with the
 * keyboard's autocorrection preference on), autocapitalization, and always "updates frequently". */
- (UIAccessibilityTraits)_accessibilityTextAreaTraits {
    id keyboard = [UIKeyboardImpl sharedInstance];
    id inputTraits = [self safeValueForKey:@"textInputTraits"];
    UIAccessibilityTraits traits = 0;
    if ([[inputTraits safeValueForKey:@"isSecureTextEntry"] boolValue]) {
        traits = UIAccessibilityTraitSecureTextField;
    }
    BOOL keyboardAutocorrects = [[keyboard safeValueForKey:@"autocorrectionPreference"] boolValue];
    NSInteger autocorrectionType = [[inputTraits safeValueForKey:@"autocorrectionType"] integerValue];
    NSInteger autocapitalizationType = [[inputTraits safeValueForKey:@"autocapitalizationType"] integerValue];
    if (autocorrectionType == 2 || (autocorrectionType == 0 && keyboardAutocorrects)) {
        traits |= UIAccessibilityTraitUsesAutoCorrection;
    }
    if (autocapitalizationType != 0) {
        traits |= UIAccessibilityTraitUsesAutoCapitalization;
    }
    return traits | UIAccessibilityTraitUpdatesFrequently;
}

/* "1 secure character" / "%d secure characters" for a secure field's contents; nil when empty. */
- (NSString *)_accessibilitySecureTextForString:(NSString *)string {
    NSUInteger length = [string length];
    NSString *key;
    if (length == 1) {
        key = @"secure.character.singular";
    } else if (length < 2) {
        return nil;
    } else {
        key = @"secure.character.plural";
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(key), length];
}

@end

/* ---- UILabel (UILabelAccessibility) ---- */

@implementation UILabel (UILabelAccessibility)

- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] == nil) {
        return UIAccessibilityTraitStaticText;
    }
    return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
}

- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] == nil) {
        return [self text];
    }
    return [self accessibilityUserDefinedLabel];
}

/* A label is an element when it is visible and has text, unless the app said otherwise. */
- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] != nil) {
        return [[self isAccessibilityUserDefinedElement] boolValue];
    }
    if ([self alpha] <= 0.0f || [self isHidden]) {
        return NO;
    }
    return ([[self accessibilityLabel] length] != 0) ? YES : NO;
}

@end

/* ---- NSObject (WebViewAccessibilityAdditions) ---- */

@implementation NSObject (WebViewAccessibilityAdditions)

- (id)accessibilityRootElement {
    return nil;
}

- (id)accessibilityHitTest:(CGPoint)point {
    (void)point;
    return nil;
}

- (id)__accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    (void)point;
    (void)event;
    return nil;
}

@end

/* ---- UIAccessibilityElement (UITableViewCellChildExtensions) ----
 * A table cell's child elements remember the subview they stand for ("TableViewStorage": its class,
 * size and y offset in the cell) so they can be matched again after the cell is reused. 3GS quirk
 * kept: -storeSubviewData: stores the class under "view" while the readers look for "class", so
 * -representsSubview and -elementMatchesSubview: answer NO for data stored here. */

@implementation UIAccessibilityElement (UITableViewCellChildExtensions)

- (BOOL)representsSubview {
    id storage = _UIAccessibilityElementStorageForKey(self, @"TableViewStorage");
    if (![storage isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    return ([storage objectForKey:@"class"] != nil) ? YES : NO;
}

- (float)initialYOffset {
    id storage = _UIAccessibilityElementStorageForKey(self, @"TableViewStorage");
    if (![storage isKindOfClass:[NSDictionary class]]) {
        return 0.0f;
    }
    return [[storage objectForKey:@"yOffset"] floatValue];
}

- (BOOL)elementMatchesSubview:(id)subview {
    id storage = _UIAccessibilityElementStorageForKey(self, @"TableViewStorage");
    if (![storage isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    id viewClass = [storage objectForKey:@"class"];
    if (viewClass == nil) {
        return NO;
    }
    CGSize size = CGSizeFromString([storage objectForKey:@"size"]);
    if (![subview isKindOfClass:viewClass]) {
        return NO;
    }
    CGRect frame = [subview frame];
    if (frame.size.width != size.width) {
        return NO;
    }
    return (size.height == frame.size.height) ? YES : NO;
}

- (void)storeSubviewData:(id)subview {
    id storage = _UIAccessibilityElementStorageForKey(self, @"TableViewStorage");
    if (storage == nil) {
        storage = [[NSMutableDictionary allocWithZone:NULL] init];
        _UIAccessibilitySetElementStorageForKeyValue(self, @"TableViewStorage", storage);
        [storage release];
    }
    [storage setObject:[subview class] forKey:@"view"];
    CGRect frame = [subview accessibilityFrame];
    CGRect parentFrame = [[subview superview] accessibilityFrame];
    [storage setObject:NSStringFromCGSize(frame.size) forKey:@"size"];
    [storage setObject:[NSNumber numberWithFloat:frame.origin.y - parentFrame.origin.y] forKey:@"yOffset"];
}

@end

/* ---- UIScrollView (UIAXPrivate) ---- */

@implementation UIScrollView (UIAXPrivate)

- (CGSize)_accessibilityContentSize {
    return [[self safeValueForKey:@"_contentSize"] sizeValue];
}

@end

/* ---- NSObject (AXTableChildren) ---- */

@implementation NSObject (AXTableChildren)

- (void)accessibilityUpdateChildrenFrames {
}

@end
