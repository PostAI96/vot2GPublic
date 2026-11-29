#include "MobileSafariAXInternal.h"

/* MobileSafari.axbundle, part 3 (3GS __text 0x186c-0x209c): the button bar, the address view and
 * its title, the generic UIView rule, page activation and the browser controller. Linked after
 * MobileSafariAX.m (glue, SafariUIApplicationAccessibility) so the classes come in the 3GS
 * __objc_classlist order. */

#pragma mark - UIToolbarButton (Safari's button bar)

/* Installed on UIKit's UIToolbarButton: Safari's buttons by tag. */
APPAX_DECLARE_SAFE_CATEGORY(UIToolbarButtonSafariAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIToolbarButtonSafariAccessibility, @"UIToolbarButton")

@implementation UIToolbarButtonSafariAccessibility (SafeCategory)

/* Tags 1-2 Bookmarks, 3-4 Tabs, 5-6 Back, 7-8 Forward, 15-16 Utilities; other tags (and a missing
 * string) fall back to UIKit's label. */
- (NSString *)accessibilityLabel {
    NSString *key;
    switch ([[self safeValueForKey:@"tag"] unsignedIntegerValue]) {
        case 1:
        case 2:
            key = @"buttonbar.bookmarks.text";
            break;
        case 3:
        case 4:
            key = @"buttonbar.tabs.text";
            break;
        case 5:
        case 6:
            key = @"buttonbar.back.text";
            break;
        case 7:
        case 8:
            key = @"buttonbar.forward.text";
            break;
        case 15:
        case 16:
            key = @"buttonbar.webclip.text";
            break;
        default:
            key = nil;
            break;
    }
    if (key != nil) {
        NSString *label = accessibilityLocalizedString(key);
        if (label != nil) {
            return label;
        }
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - OrientedLabel, AddressView

APPAX_DECLARE_SAFE_CATEGORY(OrientedLabelAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(OrientedLabelAccessibility, @"OrientedLabel")

@implementation OrientedLabelAccessibility (SafeCategory)

/* The page title label is read through its container (MobileSafariUIViewAccessibility below). */
- (BOOL)isAccessibilityElement {
    return ![[self accessibilityIdentification] isEqualToString:@"titleTextView"];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(AddressViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(AddressViewAccessibility, @"AddressView")

@implementation AddressViewAccessibility (SafeCategory)

/* Labels the lock icon "secure connection" / "secure and validated connection" when the security
 * button is shown and the active page's isSecure differs from the flag (3GS condition kept). */
- (void)setShowsSecurityButton:(BOOL)shows {
    BOOL secure = [[[[[NSClassFromString(@"BrowserController") safeValueForKey:@"sharedBrowserController"]
        safeValueForKey:@"tabController"] safeValueForKey:@"activeTabDocument"] safeValueForKey:@"isSecure"] boolValue];
    [super setShowsSecurityButton:shows];
    if (shows && secure != shows) {
        id lock = [self safeValueForKey:@"_lockView"];
        [lock accessibilitySetIdentification:@"lockView"];
        NSString *key = ([self safeValueForKey:@"_evOrganizationName"] == nil) ? @"secure.icon" : @"secure.validated.icon";
        [lock setAccessibilityLabel:accessibilityLocalizedString(key)];
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

/* Names the address field "Address" and tags the title view and its container for the rules here
 * and in MobileSafariUIViewAccessibility. */
- (id)initWithFrame:(CGRect)frame {
    id view = [super initWithFrame:frame];
    [[view safeValueForKey:@"_ellipsedTextView"] setAccessibilityLabel:accessibilityLocalizedString(@"address.text")];
    [[view safeValueForKey:@"_titleTextView"] accessibilitySetIdentification:@"titleTextView"];
    [[view safeValueForKey:@"_titleTextViewContainer"] accessibilitySetIdentification:@"titleTextViewContainer"];
    return view;
}

/* Brings the address bar back: scrolls the first UIScroller among the superview's subviews to the
 * top left unless it is there already. VOT2G: on a mutation during the enumeration the 3GS (gcc)
 * re-read the subviews for objc_enumerationMutation; clang passes the collection it is enumerating. */
- (void)accessibilityScrollToVisible {
    Class scrollerClass = [UIScroller self];
    id superview = [self safeValueForKey:@"superview"];
    for (id subview in [superview safeValueForKey:@"subviews"]) {
        if ([subview isKindOfClass:scrollerClass]) {
            CGPoint offset = [subview offset];
            if (CGPointZero.x == offset.x && CGPointZero.y == offset.y) {
                return;
            }
            [subview scrollPointVisibleAtTopLeft:CGPointZero];
            UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
            return;
        }
    }
}

@end

#pragma mark - UIView (every view in Safari)

/* Installed on UIKit's UIView: only the address bar's title container (identification
 * titleTextViewContainer) is affected; every other view defers to UIKit.axbundle after one
 * -accessibilityIdentification / -isEqualToString: test (cost per query in Safari). */
APPAX_DECLARE_SAFE_CATEGORY(MobileSafariUIViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(MobileSafariUIViewAccessibility, @"UIView")

@implementation MobileSafariUIViewAccessibility (SafeCategory)

/* The title container reads "<page title> <lock label>": the first subview tagged titleTextView and
 * the first tagged lockView (looked for only until a title is found); nil when both are empty. */
- (NSString *)accessibilityLabel {
    if (![[self accessibilityIdentification] isEqualToString:@"titleTextViewContainer"]) {
        return [super accessibilityLabel];
    }
    id title = nil;
    id lock = nil;
    for (id subview in [self subviews]) {
        id identification = [subview accessibilityIdentification];
        if (title == nil && [identification isEqualToString:@"titleTextView"]) {
            title = subview;
            continue;
        }
        if (lock == nil) {
            lock = [identification isEqualToString:@"lockView"] ? subview : nil;
        }
    }
    NSMutableString *label = [NSMutableString string];
    NSString *titleText = [title accessibilityLabel];
    if ([titleText length] != 0) {
        [label appendString:titleText];
    }
    NSString *lockText = [lock accessibilityLabel];
    if ([lockText length] != 0) {
        if ([label length] != 0) {
            [label appendString:@" "];
        }
        [label appendString:lockText];
    }
    return ([label length] != 0) ? label : nil;
}

- (BOOL)isAccessibilityElement {
    if ([[self accessibilityIdentification] isEqualToString:@"titleTextViewContainer"]) {
        return YES;
    }
    return [super isAccessibilityElement];
}

@end

#pragma mark - TabDocument, BrowserController

APPAX_DECLARE_SAFE_CATEGORY(TabDocumentAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(TabDocumentAccessibility, @"TabDocument")

@implementation TabDocumentAccessibility (SafeCategory)

- (void)makeTabDocumentActive {
    [super makeTabDocumentActive];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

APPAX_DECLARE_SAFE_CATEGORY(BrowserControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(BrowserControllerAccessibility, @"BrowserController")

@implementation BrowserControllerAccessibility (SafeCategory)

/* Each button-bar action that swaps the whole screen tells VoiceOver so. */
- (void)toggleTabsFromButtonBar {
    [super toggleTabsFromButtonBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)showActionPanelFromButtonBar {
    [super showActionPanelFromButtonBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)toggleBookmarksFromButtonBar {
    [super toggleBookmarksFromButtonBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
