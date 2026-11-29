#include "UIKAXInternal.h"

/* UIApplicationAccessibility: safe category on UIApplication. It provides -_accessibilityInitialize
 * and -accessibilityDisable, which UIAccessibilityLoader (Milestone 3) sends to UIApp when the AX
 * server starts and stops, and answers the application-level attributes vot asks the app element
 * for: 3000 first element, 3001 summary element, 3002 responder element, 3003 bundle identifier,
 * 3004 typing candidates. Method order follows the 3GS category. */

/* The table row element classes of this bundle (UIKAXTableCells.m, UIKAXTableViews.m). */
@interface UITableCellAccessibilityElement : UIAccessibilityElement
@end
@interface UITableViewCellAccessibilityElement : UIAccessibilityElement
@end

@interface NSObject (UIKAXApplicationSelectors)
- (id)tableCell;
- (id)tableViewCell;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityLabel:(NSString *)label;
- (CGFloat)level;
@end

UIKAX_DECLARE_SAFE_CATEGORY(UIApplicationAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIApplicationAccessibility, @"UIApplication")

@implementation UIApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSBundle *mainBundle = [NSBundle mainBundle];
    id label = [mainBundle objectForInfoDictionaryKey:@"CFBundleDisplayName"];
    if (label == nil) {
        label = [mainBundle objectForInfoDictionaryKey:@"CFBundleName"];
    }
    if (label == nil) {
        label = [(id)self _accessibilityBundleIdentifier];
    }
    return label;
}

- (id)_accessibilityBundleIdentifier {
    return [[NSBundle mainBundle] bundleIdentifier];
}

/* The topmost visible, enabled UIWindow (by CAContext level) whose layer contains `point`.
 * Used for the main window when there is no key window. */
- (id)_accessibilityUIWindowFindWithGlobalPoint:(CGPoint)point {
    static Class UIWindowClass = Nil;
    static Class UITextEffectsWindowClass = Nil; /* looked up as on the 3GS, never read */
    NSAutoreleasePool *pool = [[NSAutoreleasePool allocWithZone:NULL] init];
    if (UIWindowClass == Nil) {
        UIWindowClass = [UIWindow class];
        UITextEffectsWindowClass = [UITextEffectsWindow class];
    }
    (void)UITextEffectsWindowClass;
    id found = nil;
    CGFloat bestLevel = -3.4028234663852886e+38f; /* -FLT_MAX */
    for (id context in [CAContext allContexts]) {
        id layer = [context layer];
        CGRect bounds = [layer bounds];
        if (layer == nil || [layer isHidden] || !([layer opacity] > 0.05)) {
            continue;
        }
        if (![[layer delegate] isKindOfClass:UIWindowClass]) {
            continue;
        }
        CGPoint local = [layer convertPoint:point fromLayer:nil];
        if (!CGRectContainsPoint(bounds, local) || !(bounds.size.width > 1.0f) || !(bounds.size.height > 1.0f)) {
            continue;
        }
        id window = [layer delegate];
        if (!(bestLevel < [context level])) {
            continue;
        }
        if (![window isEnabled] || !([window size].width > 1.0f) || !([window size].height > 1.0f) ||
            ![window acceptsGlobalPoint:point]) {
            continue;
        }
        bestLevel = [context level];
        found = window;
    }
    [pool release];
    return found;
}

- (int)_accessibilityApplicationForPosition:(CGPoint)point {
    (void)point;
    return -1;
}

- (id)accessibilityAttributeValue:(int)attribute {
    SEL selector;
    switch (attribute) {
    case 3000:
        selector = @selector(_accessibilityFirstElement);
        break;
    case 3001:
        selector = @selector(_accessibilitySummaryElement);
        break;
    case 3002:
        selector = @selector(_accessibilityResponderElement);
        break;
    case 3003:
        selector = @selector(_accessibilityBundleIdentifier);
        break;
    case 3004:
        selector = @selector(_accessibilityTypingCandidates);
        break;
    default:
        return [super accessibilityAttributeValue:attribute];
    }
    return ((id (*)(id, SEL))objc_msgSend)((id)self, selector);
}

/* Autocorrection prompt, or the inline candidate cells (plus a "more" arrow element), of the active
 * keyboard. */
- (id)_accessibilityTypingCandidates {
    static id moreArrow = nil;
    NSMutableArray *candidates = [NSMutableArray array];
    id keyboard = [UIKeyboardImpl activeInstance];
    id prompt = [keyboard safeValueForKey:@"m_autocorrectPrompt"];
    if (prompt != nil) {
        [prompt setAccessibilityTraits:UIAccessibilityTraitSelectionDismissesItem];
        [candidates addObject:prompt];
    }
    if ([candidates count] != 0) {
        return candidates;
    }
    id candidateList = [keyboard safeValueForKey:@"m_candidateList"];
    id inlineView = [candidateList safeValueForKey:@"_inlineView"];
    id correctionView = [inlineView safeValueForKey:@"m_correctionView"];
    NSArray *cells = [correctionView safeValueForKey:@"_candidateCellArray"];
    if ([cells count] == 0) {
        return candidates;
    }
    CGFloat maxX = CGRectGetMaxX([[cells lastObject] accessibilityFrame]);
    for (id cell in cells) {
        [candidates addObject:cell];
        [cell setAccessibilityTraits:UIAccessibilityTraitButton];
    }
    if ([[correctionView safeValueForKey:@"_showingArrow"] boolValue]) {
        if (moreArrow == nil) {
            moreArrow = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [moreArrow setAccessibilityLabel:accessibilityLocalizedString(@"more.key")];
            [moreArrow setAccessibilityTraits:UIAccessibilityTraitButton];
        }
        CGRect frame = [correctionView accessibilityFrame];
        frame.origin.x = maxX;
        frame.size.width = 34.0f;
        [moreArrow setAccessibilityFrame:frame];
        [candidates addObject:moreArrow];
    }
    return candidates;
}

/* First element in the main window marked as the summary element (the status bar's summary on the
 * 3GS), or nil. */
- (id)_accessibilitySummaryElement {
    id mainWindow = [(id)self _accessibilityMainWindow];
    NSMutableArray *elements = [[mainWindow _accessibilityElementsInContainer] mutableCopyWithZone:NULL];
    [elements insertObject:mainWindow atIndex:0];
    for (id element in elements) {
        if ((UIAccessibilityTraitSummaryElement & [element accessibilityTraits]) == UIAccessibilityTraitSummaryElement) {
            /* VOT2G: the 3GS returned here without releasing the copy (a leak on every query);
             * the element is kept alive past the release by the autorelease pool. */
            [[element retain] autorelease];
            [elements release];
            return element;
        }
    }
    [elements release];
    return nil;
}

/* The element VoiceOver lands on first: the first responder's element, else the first
 * accessibility element (or first element of the first container) in the main window. */
- (id)_accessibilityFirstElement {
    id mainWindow = [(id)self _accessibilityMainWindow];
    id first = [(id)self _accessibilityResponderElement];
    if (first != nil) {
        return first;
    }
    NSArray *elements = [mainWindow _accessibilityElementsInContainer];
    if ((NSInteger)[elements count] > 0) {
        for (id element in elements) {
            if ([element isAccessibilityElement]) {
                return element;
            }
            NSInteger count = [element accessibilityElementCount];
            for (NSInteger i = 0; i != count; i++) {
                id child = [element accessibilityElementAtIndex:i];
                if ([child isAccessibilityElement]) {
                    return child;
                }
            }
        }
    }
    return nil;
}

/* The frontmost alert overlay window, else the key window, else the window under the screen
 * centre. */
- (id)_accessibilityMainWindow {
    static Class AlertWindow = Nil;
    if (AlertWindow == Nil) {
        AlertWindow = NSClassFromString(@"_UIAlertOverlayWindow");
    }
    for (id window in [[self safeValueForKey:@"windows"] reverseObjectEnumerator]) {
        if ([window isKindOfClass:AlertWindow]) {
            return window;
        }
    }
    id window = [self safeValueForKey:@"keyWindow"];
    if (window == nil) {
        CGSize screen = GSMainScreenSize();
        window = [(id)self _accessibilityUIWindowFindWithGlobalPoint:CGPointMake(screen.width * 0.5f, screen.height * 0.5f)];
    }
    return window;
}

/* The accessibility element that stands for the key window's first responder. Walks from the
 * first UIView in the responder chain up through its superviews; table cells resolve to their
 * table's row element (UITableCellAccessibilityElement / UITableViewCellAccessibilityElement), a text field outside a cell to its
 * first child element. Falls back to the summary element when it serves as first responder. */
- (id)_accessibilityResponderElement {
    id responder = [[self safeValueForKey:@"keyWindow"] firstResponder];
    id result = [responder _accessibilityResponderElement];
    if (result != nil) {
        return result;
    }
    for (; responder != nil; responder = [responder nextResponder]) {
        if ([responder isKindOfClass:[UIView class]]) {
            break;
        }
    }
    if (responder == nil) {
        return nil;
    }
    /* The row elements of the two table families (UIKAXTableCells.m, UIKAXTableViews.m). Milestone 5
     * looked them up by name while they were not in the build; since Milestone 6 they are direct
     * class refs again, as on the 3GS. */
    Class tableCellElementClass = [UITableCellAccessibilityElement class];
    Class tableViewCellElementClass = [UITableViewCellAccessibilityElement class];

    result = nil;
    for (id view = responder; view != nil; view = [view superview]) {
        if ([view _accessibilityIsFrameOutOfBounds]) {
            continue;
        }
        if ([view isAccessibilityElement]) {
            if ([view isKindOfClass:[UITableCell class]] || [view isKindOfClass:[UITableViewCell class]]) {
                id mock = [view safeValueForKey:@"_accessibilityMockParent"];
                if (mock != nil && [mock isAccessibilityElement]) {
                    result = mock;
                    break;
                }
            }
            result = view;
            continue;
        }
        if ([view isKindOfClass:[UITable class]] || [view isKindOfClass:[UITableView class]]) {
            break;
        }
        if ([view isKindOfClass:[UITableViewCell class]] || [view isKindOfClass:[UITableCell class]]) {
            id table = [view superview];
            if ([table isKindOfClass:[UITable class]] || [table isKindOfClass:[UITableView class]]) {
                NSInteger count = [table accessibilityElementCount];
                /* VOT2G: 0x7fffffff (NSNotFound) is UIView's "not a container" answer. The 3GS loops up
                 * to it unchecked; on the 2G under Milestone 5 (no table categories yet) that loop ran
                 * for 2^31 elements whenever a text field in a table cell had focus, and the watchdog
                 * killed Settings (0x8badf00d, Stephen's Wi-Fi password, 2026-11-23 00:13 and 01:14).
                 * The table categories answer real counts; the guard keeps any other case safe. */
                if (count >= 0x7fffffff) {
                    count = 0;
                }
                for (NSInteger i = 0; i < count; i++) {
                    id element = [table accessibilityElementAtIndex:i];
                    id cell = nil;
                    if ([element isKindOfClass:tableCellElementClass]) {
                        cell = [element tableCell];
                    } else if ([element isKindOfClass:tableViewCellElementClass]) {
                        cell = [element tableViewCell];
                    }
                    if ([cell isEqual:view]) {
                        result = element;
                        break;
                    }
                }
            } else if ([view isKindOfClass:[UIPreferencesTextTableCell class]]) {
                return view;
            }
        }
        NSInteger count = [view accessibilityElementCount];
        if (count > 0 && count < 0x7fffffff) {
            id superview = [view superview];
            if ([view isKindOfClass:[UITextField class]] && ![superview isKindOfClass:[UITableViewCell class]] &&
                ![superview isKindOfClass:[UITableCell class]]) {
                result = [view accessibilityElementAtIndex:0];
                break;
            }
            result = view;
        }
    }
    if (result == nil) {
        id summary = [(id)self _accessibilitySummaryElement];
        result = [summary _accessibilityServesAsFirstResponder] ? summary : nil;
    }
    return result;
}

- (void)accessibilityDisable {
    UIKAXTrace(@"VOT2G: -[UIApplication accessibilityDisable] in %@", [[NSBundle mainBundle] bundleIdentifier]);
}

- (void)_accessibilityInitialize {
    UIKAXTrace(@"VOT2G: -[UIApplication _accessibilityInitialize] in %@", [[NSBundle mainBundle] bundleIdentifier]);
    _UIAccessibilityAddToElementCache(self);
    [(id)self accessibilityInitialize];
}

- (void)accessibilityInitialize {
}

@end
