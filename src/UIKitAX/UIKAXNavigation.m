#include "UIKAXInternal.h"

/* Navigation and bars: safe categories on UINavigationBar, UINavigationItemView,
 * UINavigationItemButtonView, UINavigationButton, UINavBarPrompt, UINavigationController, UIToolbar,
 * UIToolbarButton, UIToolbarTextButton, UIBarButtonItem, UITabBar, UITabBarButton, UITabBarItem,
 * UITabBarController and UITabBarCustomizeView, plus the plain category
 * UIView (UINavBarUIViewAccessibility). Most of them label and trait the bar items, carry the
 * bar item's system item number onto the view it creates (as its accessibility identification,
 * which UIView's +_accessibilityTitleForSystemTag: turns into a spoken title), and post
 * ScreenChanged / LayoutChanged when navigation or the bar's buttons change. Method order inside each
 * category follows the 3GS method lists. */

/* UIKit (3.1.3) functions returning the stock navigation-bar images. */
extern id UIImageGetNavigationBarAddButton(void);
extern id UIImageGetNavigationBarBackArrow(void);

/* Implemented by UIView (UIViewAccessibility) in this bundle. */
@interface UIView (UIKAXNavigationSelectors)
+ (id)_accessibilityTitleForSystemTag:(int)tag;
@end

/* UIKit and UIAccessibility selectors this file sends or overrides (3.1.3 types). */
@interface NSObject (UIKAXNavigationSelectors)
- (BOOL)_canHandleStatusBarMouseEvents:(GSEventRef)event;
- (id)popNavigationItemAnimated:(BOOL)animated;
- (void)popNavigationItem;
- (void)_navBarButtonPressed:(id)button;
- (void)navigationBar:(id)navigationBar buttonClicked:(int)button;
- (id)_popViewControllerWithTransition:(int)transition allowPoppingLast:(BOOL)allowPoppingLast;
- (void)pushViewController:(id)viewController transition:(int)transition forceImmediate:(BOOL)forceImmediate;
- (void)viewDidDisappear:(BOOL)animated;
- (void)viewDidAppear:(BOOL)animated;
- (void)_buttonBarFinishedAnimating;
- (void)_showButtons:(int *)buttons withCount:(int)count group:(int)group withDuration:(double)duration
     adjustPositions:(BOOL)adjustPositions skipTag:(int)skipTag;
- (void)_buttonUp:(id)button;
- (id)createViewForToolbar:(id)toolbar;
- (id)createViewForNavigationItem:(id)navigationItem;
- (void)_accessibilityAddIdForView:(id)view;
- (void)beginCustomizingItems:(id)items;
- (void)dismissCustomizeSheet:(BOOL)animated;
- (id)_createViewForTabBar:(id)tabBar showingBadge:(BOOL)showingBadge;
- (id)unselectedImage;
- (id)selectedImage;
- (void)touchesMoved:(id)touches withEvent:(UIEvent *)event;
- (void)touchesBegan:(id)touches withEvent:(UIEvent *)event;
- (id)accessibilityUserDefinedLabel;
- (id)accessibilityUserDefinedTraits;
@end

UIKAX_DECLARE_SAFE_CATEGORY(UITabBarItemAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITabBarAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITabBarControllerAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITabBarCustomizeViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITabBarButtonAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavigationItemViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavigationItemButtonViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavBarPromptAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavigationButtonAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavigationBarAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIBarButtonItemAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIToolbarTextButtonAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIToolbarButtonAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIToolbarAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UINavigationControllerAccessibility)

/* ---- UITabBarItem ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITabBarItemAccessibility, @"UITabBarItem")

@implementation UITabBarItemAccessibility (SafeCategory)

/* The button view gets the item's system item number ("%d") as its identification. */
- (id)_createViewForTabBar:(id)tabBar showingBadge:(BOOL)showingBadge {
    id view = [super _createViewForTabBar:tabBar showingBadge:showingBadge];
    int systemItem = [[self safeValueForKey:@"systemItem"] intValue];
    if (systemItem != 0) {
        [view accessibilitySetIdentification:[NSString stringWithFormat:@"%d", systemItem]];
    }
    return view;
}

/* When there is no separate unselected image, the derived one inherits the item image's
 * identification. */
- (id)unselectedImage {
    id unselected = [self safeValueForKey:@"_unselectedImage"];
    id image = [super unselectedImage];
    if (unselected == nil) {
        [image accessibilitySetIdentification:[[self safeValueForKey:@"_image"] accessibilityIdentification]];
    }
    return image;
}

- (id)selectedImage {
    id selected = [self safeValueForKey:@"_selectedImage"];
    id image = [super selectedImage];
    if (selected == nil) {
        [image accessibilitySetIdentification:[[self safeValueForKey:@"_image"] accessibilityIdentification]];
    }
    return image;
}

@end

/* ---- UITabBar ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITabBarAccessibility, @"UITabBar")

@implementation UITabBarAccessibility (SafeCategory)

- (void)beginCustomizingItems:(id)items {
    [super beginCustomizingItems:items];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)dismissCustomizeSheet:(BOOL)animated {
    [super dismissCustomizeSheet:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

/* While the customize sheet is up, points outside the bar hit nothing. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self safeValueForKey:@"_customizeView"] != nil && ![self pointInside:point withEvent:event]) {
        return nil;
    }
    return [super _accessibilityHitTest:point withEvent:event];
}

@end

/* ---- UITabBarController (installed, no methods on the 3GS either) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITabBarControllerAccessibility, @"UITabBarController")

/* VOT2G: the 3GS category UITabBarControllerAccessibility (SafeCategory) has no methods; clang does
 * not emit an empty @implementation, so its metadata is written out in UIKAXEmptyCategories.c. */

/* ---- UITabBarCustomizeView (the "More > Edit" sheet) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITabBarCustomizeViewAccessibility, @"UITabBarCustomizeView")

@implementation UITabBarCustomizeViewAccessibility (SafeCategory)

/* Points that hit nothing (or the sheet itself) map onto the icon grid: _gridCount columns, each
 * bounds.width / (int)_gridCount wide and as tall, starting _gridOffset from the top; the proxy at
 * that grid index gives its view. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    id hit = [super _accessibilityHitTest:point withEvent:event];
    if (hit != nil && hit != (id)self) {
        return hit;
    }
    float gridCount = [[self safeValueForKey:@"_gridCount"] floatValue];
    CGRect bounds = [(id)self bounds];
    float gridOffset = [[self safeValueForKey:@"_gridOffset"] floatValue];
    float cell = bounds.size.width / (float)(int)gridCount;
    float row = floorf((point.y - gridOffset) / cell);
    int index = (int)(gridCount * row + floorf(point.x / cell));
    NSArray *proxies = [self safeValueForKey:@"_proxies"];
    id proxy = nil;
    if (index >= 0 && (NSUInteger)index < [proxies count]) {
        proxy = [proxies objectAtIndex:(NSUInteger)index];
    }
    return [proxy safeValueForKey:@"view"];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

/* Dragging an icon over a bar slot: reorder sound, then "replacing <slot>". */
- (void)touchesMoved:(id)touches withEvent:(UIEvent *)event {
    id before = [self safeValueForKey:@"_replaceItem"];
    [super touchesMoved:touches withEvent:event];
    id after = [self safeValueForKey:@"_replaceItem"];
    if (after != nil && ![before isEqual:after]) {
        id view = [after safeValueForKey:@"view"];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeReorderSound);
        NSString *format = accessibilityLocalizedString(@"replacing.tabbar.icon");
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [NSString stringWithFormat:format, [view accessibilityLabel]]);
    }
}

/* Picking an icon up: "started moving <icon>". */
- (void)touchesBegan:(id)touches withEvent:(UIEvent *)event {
    id before = [self safeValueForKey:@"_draggingProxy"];
    [super touchesBegan:touches withEvent:event];
    id after = [self safeValueForKey:@"_draggingProxy"];
    if (before == nil && after != nil) {
        NSString *format = accessibilityLocalizedString(@"started.moving.tabbar.icon");
        id label = [[after safeValueForKey:@"view"] accessibilityLabel];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [NSString stringWithFormat:format, label]);
    }
}

@end

/* ---- UITabBarButton ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITabBarButtonAccessibility, @"UITabBarButton")

@implementation UITabBarButtonAccessibility (SafeCategory)

/* Button; plus Selected for the tab bar's selected item, or Draggable inside the customize sheet. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    id superview = [self safeValueForKey:@"superview"];
    if ([superview isKindOfClass:[UITabBar class]]) {
        if ([[superview safeValueForKey:@"selectedItem"] safeValueForKey:@"_view"] == (id)self) {
            traits |= UIAccessibilityTraitSelected;
        }
    } else if ([superview isKindOfClass:NSClassFromString(@"UITabBarCustomizeView")]) {
        traits |= UIAccessibilityTraitDraggable;
    }
    return traits;
}

/* The title label, then ". <n> new item(s)" for a badge; without a title, a spoken name for the
 * system tags 7 compose, 8 reply, 9 action, 15 camera and 16 trash. */
- (NSString *)accessibilityLabel {
    id label = [[self safeValueForKey:@"_label"] accessibilityLabel];
    id badge = [[[self safeValueForKey:@"_badge"] safeValueForKey:@"_value"] accessibilityLabel];
    if ([badge length] != 0) {
        id withSeparator = [label stringByAppendingString:@". "];
        NSString *format = accessibilityLocalizedString(([badge intValue] == 1) ? @"badge.count.singular"
                                                                                 : @"badge.count.plural");
        label = [withSeparator stringByAppendingFormat:format, badge];
    }
    if ([label length] == 0) {
        NSString *key;
        switch ([[self accessibilityIdentification] integerValue]) {
        case 7:
            key = @"compose.button";
            break;
        case 8:
            key = @"reply.button";
            break;
        case 9:
            key = @"action.button";
            break;
        case 15:
            key = @"camera.button";
            break;
        case 16:
            key = @"trash.button";
            break;
        default:
            return label;
        }
        label = accessibilityLocalizedString(key);
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* ---- UINavigationItemView (the title in the middle of a navigation bar) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavigationItemViewAccessibility, @"UINavigationItemView")

@implementation UINavigationItemViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitStaticText;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"title"];
}

/* An element while it has a title and is not faded out. */
- (BOOL)isAccessibilityElement {
    if ([[self accessibilityLabel] length] == 0) {
        return NO;
    }
    return ([[self safeValueForKey:@"alpha"] floatValue] != 0.0f) ? YES : NO;
}

@end

/* ---- UINavigationItemButtonView (the back button) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavigationItemButtonViewAccessibility, @"UINavigationItemButtonView")

@implementation UINavigationItemButtonViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

@end

/* ---- UINavBarPrompt (the prompt line above a navigation bar's title) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavBarPromptAccessibility, @"UINavBarPrompt")

@implementation UINavBarPromptAccessibility (SafeCategory)

/* Hit only inside the prompt's frame, tested with the event's window location (CGPointZero when
 * there is no GS event). */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    GSEventRef gsEvent = [event _gsEvent];
    CGPoint location = CGPointMake(0.0f, 0.0f);
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    if (!CGRectContainsPoint([self accessibilityFrame], location)) {
        return nil;
    }
    return [super _accessibilityHitTest:point withEvent:event];
}

/* promptBounds in screen coordinates. */
- (CGRect)accessibilityFrame {
    CGRect promptBounds = [[self safeValueForKey:@"promptBounds"] rectValue];
    id window = [self safeValueForKey:@"window"];
    CGRect frame = [(id)self convertRect:promptBounds toView:window];
    return [window convertRect:frame toWindow:nil];
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"prompt"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* ---- UINavigationButton (bar buttons in a navigation bar) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavigationButtonAccessibility, @"UINavigationButton")

@implementation UINavigationButtonAccessibility (SafeCategory)

/* Style 2 (the "done" style) also reads as selected. */
- (UIAccessibilityTraits)accessibilityTraits {
    int style = [[self safeValueForKey:@"style"] intValue];
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if (style == 2) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

/* User label, else title, else a name for the stock add / back images, else UIKit's label, else
 * the system tag's title. */
- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    id title = [self safeValueForKey:@"title"];
    if ([title length] != 0) {
        return title;
    }
    id image = [self safeValueForKey:@"image"];
    id label;
    if (UIImageGetNavigationBarAddButton() == image) {
        label = accessibilityLocalizedString(@"uibutton.navbar.add.button.title");
    } else if (UIImageGetNavigationBarBackArrow() == image) {
        label = accessibilityLocalizedString(@"uibutton.navbar.back.button.title");
    } else {
        label = [super accessibilityLabel];
    }
    if (label == nil) {
        label = [UIView _accessibilityTitleForSystemTag:[[self accessibilityIdentification] intValue]];
    }
    return label;
}

/* While accessibility is on, taps on the status bar are not routed to the button. */
- (BOOL)_canHandleStatusBarMouseEvents:(GSEventRef)event {
    if (_UIAccessibilityIsEnabled()) {
        return NO;
    }
    return [super _canHandleStatusBarMouseEvents:event];
}

@end

/* ---- UINavigationBar ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavigationBarAccessibility, @"UINavigationBar")

@implementation UINavigationBarAccessibility (SafeCategory)

- (BOOL)_canHandleStatusBarMouseEvents:(GSEventRef)event {
    if (_UIAccessibilityIsEnabled()) {
        return NO;
    }
    return [super _canHandleStatusBarMouseEvents:event];
}

- (id)popNavigationItemAnimated:(BOOL)animated {
    id item = [super popNavigationItemAnimated:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    return item;
}

- (void)popNavigationItem {
    [super popNavigationItem];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_navBarButtonPressed:(id)button {
    [super _navBarButtonPressed:button];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- UIView (UINavBarUIViewAccessibility) ---- */

@implementation UIView (UINavBarUIViewAccessibility)

/* Orders navigation-bar subviews: by y when their tops differ by 6 points or more, else by x, then by
 * bottom edge. */
- (int)_navBarCompareGeometry:(id)other {
    CGRect mine = [self frame];
    CGRect theirs = [other frame];
    int dy = (int)(mine.origin.y - theirs.origin.y);
    if (dy < 0) {
        dy = -dy;
    }
    if (!((float)dy < 6.0f)) {
        if (mine.origin.y > theirs.origin.y) {
            return 1;
        }
        if (theirs.origin.y > mine.origin.y) {
            return -1;
        }
    }
    if (mine.origin.x < theirs.origin.x) {
        return -1;
    }
    if (mine.origin.x > theirs.origin.x) {
        return 1;
    }
    /* The 3GS branches on "less or unordered" here (ARM lt after vcmp). */
    return !(CGRectGetMaxY(mine) >= CGRectGetMaxY(theirs)) ? -1 : 1;
}

@end

/* ---- UIBarButtonItem ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIBarButtonItemAccessibility, @"UIBarButtonItem")

@implementation UIBarButtonItemAccessibility (SafeCategory)

- (id)createViewForToolbar:(id)toolbar {
    id view = [super createViewForToolbar:toolbar];
    [(id)self _accessibilityAddIdForView:view];
    return view;
}

- (id)createViewForNavigationItem:(id)navigationItem {
    id view = [super createViewForNavigationItem:navigationItem];
    [(id)self _accessibilityAddIdForView:view];
    return view;
}

/* A label set on the item reaches its view at once; -_updateView is run through KVC (as on the
 * 3GS) to refresh it. */
- (void)setAccessibilityLabel:(NSString *)label {
    [super setAccessibilityLabel:label];
    [[self safeValueForKey:@"_view"] setAccessibilityLabel:label];
    [self safeValueForKey:@"_updateView"];
}

/* Copies the item's identification (or its system item number, "%d"), label, hint and user traits
 * onto the view created for it. */
- (void)_accessibilityAddIdForView:(id)view {
    id identification = [self accessibilityIdentification];
    BOOL setIdentification = YES;
    if ([identification length] == 0) {
        int systemItem = [[self safeValueForKey:@"systemItem"] intValue];
        if (systemItem == 0) {
            setIdentification = NO;
        } else {
            identification = [NSString stringWithFormat:@"%d", systemItem];
        }
    }
    if (setIdentification) {
        [view accessibilitySetIdentification:identification];
    }
    NSString *label = [self accessibilityLabel];
    if ([label length] != 0) {
        [view setAccessibilityLabel:label];
    }
    if ([self accessibilityHint] != nil) {
        [view setAccessibilityHint:[self accessibilityHint]];
    }
    if ([self accessibilityUserDefinedTraits] != nil) {
        [view setAccessibilityTraits:[[self accessibilityUserDefinedTraits] unsignedLongLongValue]];
    }
}

@end

/* ---- UIToolbarTextButton ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIToolbarTextButtonAccessibility, @"UIToolbarTextButton")

@implementation UIToolbarTextButtonAccessibility (SafeCategory)

/* _title, else UIKit's label, else the first subview element with a non-empty label. */
- (NSString *)accessibilityLabel {
    id label = [self safeValueForKey:@"_title"];
    if (label == nil) {
        label = [super accessibilityLabel];
    }
    if (label == nil) {
        for (id subview in [self safeValueForKey:@"subviews"]) {
            if ([subview isAccessibilityElement]) {
                label = [subview accessibilityLabel];
            }
            if ([label length] != 0) {
                return label;
            }
        }
    }
    return label;
}

@end

/* ---- UIToolbarButton ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIToolbarButtonAccessibility, @"UIToolbarButton")

@implementation UIToolbarButtonAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    UIAccessibilityTraits button = UIAccessibilityTraitButton;
    UIAccessibilityTraits selected = [[self safeValueForKey:@"_isOn"] boolValue] ? UIAccessibilityTraitSelected : 0;
    return traits | button | selected;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

/* The button's label view, else the title for its tag (or, with no tag, its identification), else
 * UIKit's label. */
- (NSString *)accessibilityLabel {
    id label = [[self safeValueForKey:@"label"] accessibilityLabel];
    if ([label length] == 0) {
        NSInteger tag = [[self safeValueForKey:@"tag"] integerValue];
        if (tag == 0) {
            tag = [[self accessibilityIdentification] integerValue];
        }
        label = [UIView _accessibilityTitleForSystemTag:tag];
    }
    if ([label length] == 0) {
        label = [super accessibilityLabel];
    }
    return label;
}

@end

/* ---- UIToolbar ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIToolbarAccessibility, @"UIToolbar")

@implementation UIToolbarAccessibility (SafeCategory)

- (void)_buttonBarFinishedAnimating {
    [super _buttonBarFinishedAnimating];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* An animated change posts LayoutChanged from -_buttonBarFinishedAnimating; an immediate one here. */
- (void)_showButtons:(int *)buttons withCount:(int)count group:(int)group withDuration:(double)duration
     adjustPositions:(BOOL)adjustPositions skipTag:(int)skipTag {
    [super _showButtons:buttons withCount:count group:group withDuration:duration adjustPositions:adjustPositions
                skipTag:skipTag];
    if (duration <= 0.0) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)_buttonUp:(id)button {
    [super _buttonUp:button];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

/* Points on the bar but on no button hit the bar itself. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    id hit = [super _accessibilityHitTest:point withEvent:event];
    if (hit == nil) {
        hit = [self pointInside:point withEvent:event] ? (id)self : nil;
    }
    return hit;
}

@end

/* ---- UINavigationController ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UINavigationControllerAccessibility, @"UINavigationController")

@implementation UINavigationControllerAccessibility (SafeCategory)

- (void)navigationBar:(id)navigationBar buttonClicked:(int)button {
    [super navigationBar:navigationBar buttonClicked:button];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (id)_popViewControllerWithTransition:(int)transition allowPoppingLast:(BOOL)allowPoppingLast {
    id viewController = [super _popViewControllerWithTransition:transition allowPoppingLast:allowPoppingLast];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    return viewController;
}

- (void)pushViewController:(id)viewController transition:(int)transition forceImmediate:(BOOL)forceImmediate {
    [super pushViewController:viewController transition:transition forceImmediate:forceImmediate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
