#include "ASAXInternal.h"

/* Tier B completion (second worker): the 11 safe categories of AppStore.axbundle (3GS __text
 * 0x13e8-0x22fc), in the 3GS __text order; method order inside each category follows the 3GS method
 * lists. Format strings and string-array slots were taken from the thumb disassembly where Ghidra
 * dropped them. Every text the store shows is spoken in the store's content language
 * (-[UIApplication _accessibilityContentLanguage], read by key). The cell configurations' strings
 * come from the app's own -_accessibilityStringsArrayPointer, after -_accessibilityReloadMediaStrings. */

@interface NSObject (ASAXViewMessages)
- (void)_updateOverlays;
@end

ASAX_SAFE_CATEGORY_INTERFACE(ASApplicationPageInfoListingViewAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASScreenshotsViewAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASApplicationPageHeaderViewAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASApplicationInfoListingViewItemAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASSoftwareCellConfigurationAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASCollectionCellConfigurationAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASBannerCellConfigurationAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASUpdatesViewControllerAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASButtonCellConfigurationAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASUpdateCellConfigurationAccessibility)
ASAX_SAFE_CATEGORY_INTERFACE(ASApplicationPageUserAgreementCellAccessibility)

static id ASAXContentLanguage(void) {
    return [UIApp safeValueForKey:@"_accessibilityContentLanguage"];
}

static NSString *const *ASAXStrings(id configuration) {
    return (NSString *const *)[[configuration safeValueForKey:@"_accessibilityStringsArrayPointer"] bytes];
}

/* "<n> star(s)" from a 0..5 rating, "%.1f stars" when it is not whole. */
static NSString *ASAXStarsText(float stars) {
    int whole = (int)stars;
    if (stars > (float)whole) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"star.count.plural.float"), (double)stars];
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(whole == 1 ? @"star.count.singular" : @"star.count.plural"),
                                      whole];
}

/* "<stars>. <n> review(s). " or "No reviews. " appended to `label`. */
static void ASAXAppendRating(NSMutableString *label, NSUInteger count, float stars) {
    NSString *text;
    if (count == 0) {
        [label appendFormat:@"%@. ", accessibilityLocalizedString(@"review.count.none")];
        return;
    }
    text = ASAXStarsText(stars);
    if ([text length] != 0) {
        [label appendFormat:@"%@. ", text];
    }
    text = [NSString stringWithFormat:accessibilityLocalizedString(count == 1 ? @"review.count.singular" : @"review.count.plural"),
                                      count];
    if ([text length] != 0) {
        [label appendFormat:@"%@. ", text];
    }
}

#pragma mark - Application page: info listing, screenshots, header

@implementation ASApplicationPageInfoListingViewAccessibility (SafeCategory)

/* Every info item's label followed by ". ". */
- (NSString *)accessibilityLabel {
    id items = [self safeValueForKey:@"_infoItems"];
    NSMutableString *label = [NSMutableString string];
    for (id item in items) {
        NSString *text = [item accessibilityLabel];
        if (text != nil) {
            [label appendString:text];
            [label appendString:@". "];
        }
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASApplicationPageInfoListingViewAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASApplicationPageInfoListingView");
}

@end

@implementation ASApplicationPageInfoListingViewAccessibility_super
@end

@implementation ASScreenshotsViewAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASScreenshotsView");
}

@end

@implementation ASScreenshotsViewAccessibility_super
@end

@implementation ASScreenshotsViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "Screenshot". */
- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"screenshot.view");
}

@end

@implementation ASApplicationPageHeaderViewAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASApplicationPageHeaderView");
}

@end

@implementation ASApplicationPageHeaderViewAccessibility_super
@end

@implementation ASApplicationPageHeaderViewAccessibility (SafeCategory)

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityInternalData] objectAtIndex:index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityInternalData] indexOfObject:element];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityInternalData] count];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* The topmost child whose frame holds the touch (the event's window location; the point argument is
 * not used). */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    (void)point;
    CGPoint location = {0.0f, 0.0f};
    GSEventRef gsEvent = (GSEventRef)[event _gsEvent];
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    for (id child in [[[self _accessibilityInternalData] reverseObjectEnumerator] allObjects]) {
        if (CGRectContainsPoint([child accessibilityFrame], location)) {
            return child;
        }
    }
    return nil;
}

/* "<title>. <company>. <stars>. <n> reviews. " */
- (NSString *)accessibilityLabel {
    id item = [self safeValueForKey:@"_item"];
    id info = [item safeValueForKey:@"info"];
    NSMutableString *label = [NSMutableString string];
    id title = [item safeValueForKey:@"title"];
    if ([title length] != 0) {
        [label appendFormat:@"%@. ", title];
    }
    id company = [[info safeValueForKey:@"company"] safeValueForKey:@"title"];
    if ([company length] != 0) {
        [label appendFormat:@"%@. ", company];
    }
    NSUInteger count = [[info safeValueForKey:@"userRatingCount"] unsignedIntegerValue];
    float stars = 0.0f;
    if (count != 0) {
        stars = [[[self safeValueForKey:@"_ratingsView"] safeValueForKey:@"_value"] floatValue] * 5.0f;
    }
    ASAXAppendRating(label, count, stars);
    return label;
}

/* One element for the header text (the view's own frame, label and language) and the price
 * button, built once and cached as an object ivar keyed by the view. */
- (id)_accessibilityInternalData {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] initWithCapacity:2];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setAccessibilityFrame:[self accessibilityFrame]];
        [element setAccessibilityLabel:[self accessibilityLabel]];
        [element setAccessibilityLanguage:[self accessibilityLanguage]];
        [children addObject:element];
        [element release];
        id price = [self safeValueForKey:@"_priceButton"];
        if (price != nil) {
            [children addObject:price];
        }
    }
    return children;
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

#pragma mark - Info listing items, software / collection cells

@implementation ASApplicationInfoListingViewItemAccessibility (SafeCategory)

/* "<label>: <value>. <value>" */
- (NSString *)accessibilityLabel {
    id label = [self safeValueForKey:@"_label"];
    id values = [[self safeValueForKey:@"_values"] componentsJoinedByString:@". "];
    return [NSString stringWithFormat:@"%@: %@", label, values];
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASApplicationInfoListingViewItemAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASApplicationInfoListingViewItem");
}

@end

@implementation ASApplicationInfoListingViewItemAccessibility_super
@end

@implementation ASSoftwareCellConfigurationAccessibility (SafeCategory)

/* "<name>, <company>, <price>, <stars>. <n> reviews. " (string slots 4, 0, 2); the rating is
 * clamped to 0..1, rounded to a tenth, times 5. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = ASAXStrings(self);
    NSString *name = strings[4];
    NSString *first = strings[0];
    NSString *third = strings[2];
    NSMutableString *label = [NSMutableString string];
    if ([name length] != 0) {
        [label appendFormat:@"%@, ", name];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@, ", first];
    }
    if ([third length] != 0) {
        [label appendFormat:@"%@, ", third];
    }
    id info = [[self safeValueForKey:@"_representedObject"] safeValueForKey:@"info"];
    NSUInteger count = [[info safeValueForKey:@"userRatingCount"] unsignedIntegerValue];
    float stars = 0.0f;
    if (count != 0) {
        float rating = [[info safeValueForKey:@"userRating"] floatValue];
        if (rating > 1.0f) {
            rating = 1.0f;
        } else if (rating <= 0.0f) {
            rating = 0.0f;
        }
        stars = (rintf(rating * 10.0f) / 10.0f) * 5.0f;
    }
    ASAXAppendRating(label, count, stars);
    return label;
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASSoftwareCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASSoftwareCellConfiguration");
}

@end

@implementation ASSoftwareCellConfigurationAccessibility_super
@end

@implementation ASCollectionCellConfigurationAccessibility (SafeCategory)

/* String slot 1. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    return ASAXStrings(self)[1];
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASCollectionCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASCollectionCellConfiguration");
}

@end

@implementation ASCollectionCellConfigurationAccessibility_super
@end

#pragma mark - Banner, updates, buttons, update cells, user agreement

@implementation ASBannerCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASBannerCellConfiguration");
}

@end

@implementation ASBannerCellConfigurationAccessibility_super
@end

@implementation ASBannerCellConfigurationAccessibility (SafeCategory)

/* "Featured app". */
- (id)accessibilityTableViewCellText {
    return accessibilityLocalizedString(@"featured.app");
}

@end

@implementation ASUpdatesViewControllerAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASUpdatesViewController");
}

@end

@implementation ASUpdatesViewControllerAccessibility_super
@end

@implementation ASUpdatesViewControllerAccessibility (SafeCategory)

/* The loading view's label is an element only while the "no updates" label exists. */
- (void)_updateOverlays {
    [super _updateOverlays];
    id loadingLabel = [[self safeValueForKey:@"_loadingView"] safeValueForKey:@"_label"];
    [loadingLabel setIsAccessibilityElement:([self safeValueForKey:@"_noUpdatesLabel"] != nil)];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation ASButtonCellConfigurationAccessibility (SafeCategory)

/* String slot 0. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    return ASAXStrings(self)[0];
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASButtonCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASButtonCellConfiguration");
}

@end

@implementation ASButtonCellConfigurationAccessibility_super
@end

@implementation ASUpdateCellConfigurationAccessibility (SafeCategory)

/* String slots 3, 4, 0, 1 each followed by ", ", then slot 2. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = ASAXStrings(self);
    NSString *s2 = strings[2];
    NSString *s3 = strings[3];
    NSString *s0 = strings[0];
    NSString *s1 = strings[1];
    NSString *s4 = strings[4];
    NSMutableString *label = [NSMutableString string];
    if ([s3 length] != 0) {
        [label appendFormat:@"%@, ", s3];
    }
    if ([s4 length] != 0) {
        [label appendFormat:@"%@, ", s4];
    }
    if ([s0 length] != 0) {
        [label appendFormat:@"%@, ", s0];
    }
    if ([s1 length] != 0) {
        [label appendFormat:@"%@, ", s1];
    }
    if ([s2 length] != 0) {
        [label appendFormat:@"%@", s2];
    }
    return label;
}

- (id)accessibilityLanguage {
    return ASAXContentLanguage();
}

@end

@implementation ASUpdateCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASUpdateCellConfiguration");
}

@end

@implementation ASUpdateCellConfigurationAccessibility_super
@end

@implementation ASApplicationPageUserAgreementCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"userAgreement"] safeValueForKey:@"title"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation ASApplicationPageUserAgreementCellAccessibility

+ (void)_initializeSafeCategory {
    ASAX_INSTALL_ON(@"ASApplicationPageUserAgreementCell");
}

@end

@implementation ASApplicationPageUserAgreementCellAccessibility_super
@end
