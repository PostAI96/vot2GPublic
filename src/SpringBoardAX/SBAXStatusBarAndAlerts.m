#include "SBAXInternal.h"

/* Status bar odds and ends, Spotlight results, alerts and home-screen paging
 * (3GS __text 0x5ab4-0x64f0). */

SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarProgressViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBSearchTableViewCellAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAlertAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBIconScrollViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBTextDisplayViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarInCallViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBStatusBarAccessibility)

@interface NSObject (SBAXStatusBarAndAlertsMessages)
+ (id)statusBarImageNamed:(NSString *)name forMode:(int)mode;
- (void)activate;
- (void)deactivate;
- (void)scrollToIconListAtIndex:(int)index animate:(BOOL)animate;
- (NSString *)_accessibilityUpdateCurrentPageWithController:(id)controller andCurrentPage:(int)page post:(BOOL)post;
- (NSString *)componentsJoinedByString:(NSString *)separator;
- (double)doubleValue;
- (void)updateDoubleHeightView;
- (id)airplaneView;
@end

/* ---- Status bar network activity spinner ---- */

@implementation SBStatusBarProgressViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarProgressView");
}

@end

@implementation SBStatusBarProgressViewAccessibility_super
@end

@implementation SBStatusBarProgressViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitStatusBarElement;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"network.connection.inprogress");
}

- (BOOL)isAccessibilityElement {
    return [[AXSpringBoardGlueSharedStatusBarController() safeValueForKey:@"showsProgress"] boolValue];
}

@end

/* ---- Status bar images carry their name as the AX identification (see SBUIImageView) ---- */

@implementation SBStatusBarControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarController");
}

@end

@implementation SBStatusBarControllerAccessibility_super
@end

@implementation SBStatusBarControllerAccessibility (SafeCategory)

+ (id)statusBarImageNamed:(NSString *)name forMode:(int)mode {
    id image = [super statusBarImageNamed:name forMode:mode];
    [image accessibilitySetIdentification:name];
    return image;
}

@end

/* ---- Spotlight result cell: "<identification>: <title>, <subtitles joined by '. '>" ---- */

@implementation SBSearchTableViewCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    NSString *identification = [self accessibilityIdentification];
    if ([identification length] != 0) {
        [label appendString:identification];
        [label appendString:@": "];
    }
    NSString *title = [self safeValueForKey:@"title"];
    if ([title length] != 0) {
        [label appendString:title];
    }
    NSString *subtitle = [[self safeValueForKey:@"subtitleComponents"] componentsJoinedByString:@". "];
    if ([subtitle length] != 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:subtitle];
    }
    if ([label length] == 0) {
        return [super accessibilityLabel];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBSearchTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBSearchTableViewCell");
}

@end

@implementation SBSearchTableViewCellAccessibility_super
@end

/* ---- SBAlert (any full-screen alert: calls, unlock, power down, ...): the screen changed ---- */

@implementation SBAlertAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAlert");
}

@end

@implementation SBAlertAccessibility_super
@end

@implementation SBAlertAccessibility (SafeCategory)

- (void)deactivate {
    [super deactivate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)activate {
    [super activate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- Home screen pages: VoiceOver's three-finger flicks scroll the icon lists ---- */

@implementation SBIconScrollViewAccessibility (SafeCategory)

/* Flick right: the previous page (the search page is index -1). */
- (void)accessibilityScrollRightPage {
    id controller = [self safeValueForKey:@"delegate"];
    int page = [[controller safeValueForKey:@"_currentIconListIndex"] intValue];
    if (page != -1) {
        page = page - 1;
        [controller scrollToIconListAtIndex:page animate:YES];
    }
    [self _accessibilityUpdateCurrentPageWithController:controller andCurrentPage:page post:YES];
}

/* Flick left: the next page. */
- (void)accessibilityScrollLeftPage {
    id controller = [self safeValueForKey:@"delegate"];
    int page = [[controller safeValueForKey:@"_currentIconListIndex"] intValue];
    int count = (int)[[[controller safeValueForKey:@"_iconModel"] safeValueForKey:@"iconLists"] count];
    if (page < count - 1) {
        page = page + 1;
        [controller scrollToIconListAtIndex:page animate:YES];
    }
    [self _accessibilityUpdateCurrentPageWithController:controller andCurrentPage:page post:YES];
}

- (void)accessibilityScrollUpPage {
}

- (void)accessibilityScrollDownPage {
}

- (NSString *)_accessibilityScrollStatus {
    id controller = [self safeValueForKey:@"delegate"];
    int page = [[controller safeValueForKey:@"_currentIconListIndex"] intValue];
    return [self _accessibilityUpdateCurrentPageWithController:controller andCurrentPage:page post:NO];
}

/* "page 2 of 4" (or the search page); with post, announced and followed by a screen change. */
- (NSString *)_accessibilityUpdateCurrentPageWithController:(id)controller andCurrentPage:(int)page post:(BOOL)post {
    NSUInteger count = [[[controller safeValueForKey:@"_iconModel"] safeValueForKey:@"iconLists"] count];
    NSString *status;
    if (page == -1) {
        status = accessibilityLocalizedString(@"springboard.search.page");
    } else {
        status = [NSString stringWithFormat:accessibilityLocalizedString(@"springboard.page.status"), page + 1, count];
    }
    if (post) {
        UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, status);
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
    return status;
}

@end

@implementation SBIconScrollViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBIconScrollView");
}

@end

@implementation SBIconScrollViewAccessibility_super
@end

/* ---- SBTextDisplayView (lock screen and alert text) ---- */

@implementation SBTextDisplayViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"_text"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBTextDisplayViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBTextDisplayView");
}

@end

@implementation SBTextDisplayViewAccessibility_super
@end

/* ---- Double-height in-call status bar: "<preamble>, 1 hour 2 minutes 3 seconds" ---- */

@implementation SBStatusBarInCallViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    NSString *preamble = [self safeValueForKey:@"_durationPreamble"];
    if ([preamble length] != 0) {
        [label appendString:preamble];
    }
    NSMutableString *duration;
    double inCall = [[self safeValueForKey:@"_inCallDuration"] doubleValue];
    if (inCall > 0.0) {
        int seconds = (int)floor(inCall);
        if (seconds < 1) {
            duration = [NSMutableString string];
        } else {
            int hours = seconds / 3600;
            int minutes = (seconds % 3600) / 60;
            seconds = (seconds % 3600) % 60;
            duration = [NSMutableString string];
            if (hours != 0) {
                [duration appendFormat:accessibilityLocalizedString(hours == 1 ? @"hour.format" : @"hours.format"), hours];
            }
            if (minutes != 0) {
                if ([duration length] != 0) {
                    [duration appendString:@" "];
                }
                [duration appendFormat:accessibilityLocalizedString(minutes == 1 ? @"minute.format" : @"minutes.format"), minutes];
            }
            if (seconds != 0) {
                if ([duration length] != 0) {
                    [duration appendString:@" "];
                }
                [duration appendFormat:accessibilityLocalizedString(seconds == 1 ? @"second.format" : @"seconds.format"), seconds];
            }
        }
    } else {
        duration = nil;
    }
    if ([duration length] != 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:duration];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBStatusBarInCallViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBarInCallView");
}

@end

@implementation SBStatusBarInCallViewAccessibility_super
@end

/* ---- SBStatusBar ---- */

@implementation SBStatusBarAccessibility (SafeCategory)

/* The in-call bar takes the whole status bar's touches. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    static Class CallView = Nil;
    if (CallView == Nil) {
        CallView = NSClassFromString(@"SBStatusBarInCallView");
    }
    for (id view in [self safeValueForKey:@"subviews"]) {
        if ([view isKindOfClass:CallView]) {
            return [view _accessibilityHitTest:point withEvent:event];
        }
    }
    return [super _accessibilityHitTest:point withEvent:event];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)updateDoubleHeightView {
    id before = [self safeValueForKey:@"_doubleHeightView"];
    [super updateDoubleHeightView];
    if (before != [self safeValueForKey:@"_doubleHeightView"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (id)airplaneView {
    id view = [super airplaneView];
    [view setAccessibilityLabel:accessibilityLocalizedString(@"airplane.mode.image")];
    [view setIsAccessibilityElement:YES];
    [view setAccessibilityTraits:UIAccessibilityTraitStatusBarElement];
    return view;
}

@end

@implementation SBStatusBarAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBStatusBar");
}

@end

@implementation SBStatusBarAccessibility_super
@end
