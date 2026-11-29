#include "MobileSafariAXInternal.h"

/* MobileSafari.axbundle, part 1 (3GS __text 0xc70-0x16dc): the address bar's views, the reload button
 * and the tab (page) switcher. Linked before MobileSafariAX.m so the classes come in the 3GS
 * __objc_classlist order; method order inside each category follows the 3GS method lists. */

#pragma mark - FadeView, AddressViewPushButton

APPAX_DECLARE_SAFE_CATEGORY(FadeViewAccessibility)

@implementation FadeViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* The dimming view over the page while the address bar is being edited hides what is under it. */
- (BOOL)_accessibilityObscuresScreen {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(FadeViewAccessibility, @"FadeView")

APPAX_DECLARE_SAFE_CATEGORY(AddressViewPushButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(AddressViewPushButtonAccessibility, @"AddressViewPushButton")

@implementation AddressViewPushButtonAccessibility (SafeCategory)

/* The "+" button: "add bookmark". */
- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"bookmark.add.text");
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

#pragma mark - EllipsedTextView (the address field)

APPAX_DECLARE_SAFE_CATEGORY(EllipsedTextViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(EllipsedTextViewAccessibility, @"EllipsedTextView")

@implementation EllipsedTextViewAccessibility (SafeCategory)

/* While a page loads: "Loading <n>%. "; otherwise the URL text shown (lastDrawnText), or "". */
- (NSString *)accessibilityValue {
    float progress = [[[[self safeValueForKey:@"delegate"] safeValueForKey:@"progressView"] safeValueForKey:@"progress"]
        floatValue];
    NSMutableString *value = [NSMutableString string];
    NSString *text;
    if (progress < 1.0f && progress > 0.0f) {
        text = [NSString stringWithFormat:accessibilityLocalizedString(@"address.progress"), (double)(progress * 100.0f)];
    } else {
        text = [self safeValueForKey:@"lastDrawnText"];
        if (text == nil) {
            return value;
        }
    }
    [value appendString:text];
    return value;
}

/* "Edits the URL". */
- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"addressbar.hint");
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

#pragma mark - ReloadImageView

APPAX_DECLARE_SAFE_CATEGORY(ReloadImageViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(ReloadImageViewAccessibility, @"ReloadImageView")

@implementation ReloadImageViewAccessibility (SafeCategory)

/* "stop" while loading, else "reload". */
- (NSString *)accessibilityLabel {
    NSString *key = [[self safeValueForKey:@"stopShown"] boolValue] ? @"button.stop" : @"button.reload";
    return accessibilityLocalizedString(key);
}

/* The small icon's frame, 10 points higher and 20 points taller. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.origin.y = frame.origin.y - 10.0f;
    frame.size.height = frame.size.height + 20.0f;
    return frame;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

#pragma mark - TabLayer (one page in the page switcher)

/* No-op defaults so the page switcher's messages to its delegate never raise. */
@interface NSObject (TabLayerAccessibility)
- (void)_animateScrollToDocument:(id)document;
- (void)setActiveTabDocument:(id)document;
@end

@implementation NSObject (TabLayerAccessibility)

- (void)_animateScrollToDocument:(id)document {
    (void)document;
}

- (void)setActiveTabDocument:(id)document {
    (void)document;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(TabLayerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(TabLayerAccessibility, @"TabLayer")

@implementation TabLayerAccessibility (SafeCategory)

/* Three-finger swipes move to the previous / next page and announce "Tab <n> of <count>". */
- (void)accessibilityScrollRightPage {
    id controller = [self safeValueForKey:@"delegate"];
    id documents = [controller safeValueForKey:@"_tabDocuments"];
    NSUInteger index = [documents indexOfObject:[controller safeValueForKey:@"_activeTabDocument"]];
    if (index == NSNotFound) {
        return;
    }
    if ((int)index > 0) {
        index--;
        id document = [documents objectAtIndex:index];
        [controller _animateScrollToDocument:document];
        [controller setActiveTabDocument:document];
    }
    [self _accessibilityUpdateCurrentPageWithController:controller andCurrentPage:(int)index andCount:(int)[documents count]];
}

- (void)accessibilityScrollLeftPage {
    id controller = [self safeValueForKey:@"delegate"];
    id documents = [controller safeValueForKey:@"_tabDocuments"];
    NSUInteger index = [documents indexOfObject:[controller safeValueForKey:@"_activeTabDocument"]];
    if (index == NSNotFound) {
        return;
    }
    if (index < [documents count] - 1) {
        index++;
        id document = [documents objectAtIndex:index];
        [controller _animateScrollToDocument:document];
        [controller setActiveTabDocument:document];
    }
    [self _accessibilityUpdateCurrentPageWithController:controller andCurrentPage:(int)index andCount:(int)[documents count]];
}

/* Drops the cached elements and announces the page. */
- (void)_accessibilityUpdateCurrentPageWithController:(id)controller andCurrentPage:(int)page andCount:(int)count {
    (void)controller;
    NSString *status = [NSString stringWithFormat:accessibilityLocalizedString(@"scrolling.tab.status"), page + 1, count];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, status);
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

/* After a page is closed or added, the cached elements are dropped and the screen re-read. */
- (void)animationDidStop:(id)animationID finished:(id)finished context:(void *)context {
    [super animationDidStop:animationID finished:finished context:context];
    if ([animationID isEqualToString:@"tabCloseAnimation2Frame"] ||
        [animationID isEqualToString:@"tabAddNewDocAnimation2Alpha"]) {
        UIAccessibilitySetObjectIvarForKey(NULL, self);
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

/* "Tab <n> of <count>". */
- (NSString *)_accessibilityScrollStatus {
    id controller = [self safeValueForKey:@"delegate"];
    id documents = [controller safeValueForKey:@"_tabDocuments"];
    NSUInteger index = [documents indexOfObject:[controller safeValueForKey:@"_activeTabDocument"]];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"scrolling.tab.status"), (int)index + 1,
                                      [documents count]];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityInternalData] indexOfObject:element];
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

- (void)accessibilityScrollToVisible {
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityInternalData] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityInternalData] count];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* Four elements, built once and cached as an object ivar keyed by the layer: the page title, its URL,
 * a "close.tab" button (3GS key; the English table has no such entry, so the key itself is spoken)
 * over the tab's close button, and a "go to <title>" button over the page thumbnail. */
- (id)_accessibilityInternalData {
    NSMutableArray *elements = UIAccessibilityObjectIvarForKey(self);
    if (elements == nil) {
        elements = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(elements, self);
        [elements release];

        UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        id title = [[self safeValueForKey:@"_tabTitleView"] accessibilityLabel];
        [element setAccessibilityLabel:title];
        [element setAccessibilityFrame:[[self safeValueForKey:@"_tabTitleView"] accessibilityFrame]];
        [elements addObject:element];
        [element release];

        element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setAccessibilityLabel:[[self safeValueForKey:@"_tabURLView"] accessibilityLabel]];
        [element setAccessibilityFrame:[[self safeValueForKey:@"_tabURLView"] accessibilityFrame]];
        [elements addObject:element];
        [element release];

        id documents = [[self safeValueForKey:@"_delegate"] safeValueForKey:@"tabDocuments"];
        id document = [documents objectAtIndex:[[self safeValueForKey:@"_documentIndex"] integerValue]];

        element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setAccessibilityLabel:accessibilityLocalizedString(@"close.tab")];
        [element setAccessibilityFrame:[[[document safeValueForKey:@"tabButton"] safeValueForKey:@"closeButton"] accessibilityFrame]];
        [element setAccessibilityTraits:UIAccessibilityTraitButton];
        [elements addObject:element];
        [element release];

        element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setAccessibilityLabel:[NSString stringWithFormat:accessibilityLocalizedString(@"tabs.thumbnail.text"), title]];
        [element setAccessibilityFrame:[[[document safeValueForKey:@"tabButton"] safeValueForKey:@"thumbnailLayer"] accessibilityFrame]];
        [element setAccessibilityTraits:UIAccessibilityTraitButton];
        [elements addObject:element];
        [element release];
    }
    return elements;
}

@end

#pragma mark - ThumbnailImageLayer

APPAX_DECLARE_SAFE_CATEGORY(ThumbnailImageLayerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(ThumbnailImageLayerAccessibility, @"ThumbnailImageLayer")

@implementation ThumbnailImageLayerAccessibility (SafeCategory)

/* "Selects the page". */
- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"tabs.thumbnail.hint");
}

/* "go to %@" (the format itself: 3GS). */
- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"tabs.thumbnail.text");
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end
