#include "SUAXInternal.h"

/* The armv6 rewrite of iTunesStoreUIFramework.axbundle (3GS __text 0x7c4-0x1dd8, the whole bundle: 45
 * classes, 23 categories), loaded by UIAccessibilityLoader into any process that has
 * iTunesStoreUI.framework loaded (the iTunes Store and the App Store).
 *
 * What it covers: the store's table rows (their configuration's text, in the store's content
 * language), price buttons ("<price>, iTunes Plus", "press to buy"), ratings and reviews ("4.5
 * stars"), the star-rating control, banners, the terms-and-conditions link, the load-more and
 * completion rows, search text fields, table headers, and layout changes when a purchase or a page
 * section changes. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitIncremental;
extern UIAccessibilityTraits UIAccessibilityTraitLink;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern id UIApp;
extern float rintf(float x);
extern long lroundf(float x);

@interface UIAccessibilityLoader : NSObject
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad;
@end

@interface NSObject (SUAXAppMessages)
- (id)_accessibilityContentLanguage;
- (void)reloadStrings;
- (void)_accessibilityReloadMediaStrings;
- (id)accessibilityTableViewCellText;
- (NSString *)accessibilityHint;
- (UIAccessibilityTraits)accessibilityTraits;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityLanguage:(id)language;
- (void)setIsAccessibilityElement:(BOOL)isElement;
- (const void *)bytes;
- (NSInteger)integerValue;
- (void)setValue:(float)value;
- (id)superview;
- (void)_buttonAction:(id)sender;
- (void)_showConfirmationAnimationDidStop:(id)animation finished:(id)finished context:(void *)context;
- (BOOL)loadFromDictionary:(id)dictionary dataSource:(id)dataSource;
- (void)_reloadButtons;
- (void)_priceButtonAction:(id)sender;
- (id)_termsAndConditionsControl;
+ (void)loadMessageUIIfNecessary;
- (BOOL)reloadForSectionsWithGroup:(id)group;
- (void)_setActiveChildViewController:(id)controller;
@end

SUAX_SAFE_CATEGORY_INTERFACE(ISItemAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUPriceButtonAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTableCellAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTableCellContentViewAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUCompletionCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTouchCaptureViewAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUCellConfigurationCacheAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(ISBannerInfoAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUBannerCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUBannerCellAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUStructuredPageViewControllerAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTermsAndConditionsViewAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUReviewsButtonAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUApplicationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUStorePageViewControllerAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUReviewCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUReviewsHeaderCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SULoadMoreCellConfigurationAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SURatingControlAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTextContentViewAccessibility)
SUAX_SAFE_CATEGORY_INTERFACE(SUTableHeaderViewAccessibility)

#pragma mark - accessibilityLocalizedString and starStringForStarCount

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.iTunesStoreUIFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

/* Exported (symbol _starStringForStarCount): a 0..1 rating as "<n> star(s)" or "<n.n> stars" (3GS
 * 0x824, from the disassembly): clamp to 0..1, round to tenths with rintf, times 5; a whole number
 * uses star.count.singular / .plural, otherwise star.count.plural.float with the float. */
NSString *starStringForStarCount(float count) {
    if (count > 1.0f) {
        count = 1.0f;
    } else if (count <= 0.0f) {
        count = 0.0f;
    }
    float stars = rintf(count * 10.0f) / 10.0f * 5.0f;
    int whole = (int)stars;
    if (stars > (float)whole) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"star.count.plural.float"), (double)stars];
    }
    NSString *key = whole == 1 ? @"star.count.singular" : @"star.count.plural";
    return [NSString stringWithFormat:accessibilityLocalizedString(key), whole];
}

#pragma mark - NSObject (AXPrivate)

/* Defaults on NSObject: no content language; -reloadStrings does nothing, and
 * -_accessibilityReloadMediaStrings re-runs the receiver's own -reloadStrings (a cell configuration
 * rebuilds its strings array before the categories read it). */
@implementation NSObject (AXPrivate)

- (id)_accessibilityContentLanguage {
    return nil;
}

- (void)reloadStrings {
}

- (void)_accessibilityReloadMediaStrings {
    [self reloadStrings];
}

@end

#pragma mark - AXiTunesStoreUIGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _SUAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        SUAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of ISItem. */
@interface AXiTunesStoreUIGlue : NSObject
+ (void)accessibilityInitializeBundle;
@end

@implementation AXiTunesStoreUIGlue

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        SUAX_TRACE(@"VOT2G: +[AXiTunesStoreUIGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"ISItem"];
        _SUAXInstallSafeCategory(@"SUTableCellContentViewAccessibility");
        _SUAXInstallSafeCategory(@"ISItemAccessibility");
        _SUAXInstallSafeCategory(@"SUPriceButtonAccessibility");
        _SUAXInstallSafeCategory(@"SUTableCellAccessibility");
        _SUAXInstallSafeCategory(@"SUCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SUCompletionCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SUTouchCaptureViewAccessibility");
        _SUAXInstallSafeCategory(@"SUCellConfigurationCacheAccessibility");
        _SUAXInstallSafeCategory(@"ISBannerInfoAccessibility");
        _SUAXInstallSafeCategory(@"SUBannerCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SUBannerCellAccessibility");
        _SUAXInstallSafeCategory(@"SUStructuredPageViewControllerAccessibility");
        _SUAXInstallSafeCategory(@"SUTermsAndConditionsViewAccessibility");
        _SUAXInstallSafeCategory(@"SUReviewsButtonAccessibility");
        _SUAXInstallSafeCategory(@"SUApplicationAccessibility");
        _SUAXInstallSafeCategory(@"SUStorePageViewControllerAccessibility");
        _SUAXInstallSafeCategory(@"SUReviewCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SUReviewsHeaderCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SULoadMoreCellConfigurationAccessibility");
        _SUAXInstallSafeCategory(@"SURatingControlAccessibility");
        _SUAXInstallSafeCategory(@"SUTextContentViewAccessibility");
        _SUAXInstallSafeCategory(@"SUTableHeaderViewAccessibility");
    }
}

@end

/* The cell configurations keep their strings in a C array of NSStrings; KVC
 * _accessibilityStringsArrayPointer hands out a pointer to it. */
static NSString **_SUAXStrings(id configuration) {
    [configuration _accessibilityReloadMediaStrings];
    return (NSString **)[[configuration safeValueForKey:@"_accessibilityStringsArrayPointer"] bytes];
}

#pragma mark - ISItem and SUPriceButton

@implementation ISItemAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"title"];
}

@end

@implementation ISItemAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"ISItem");
}

@end

@implementation ISItemAccessibility_super
@end

@implementation SUPriceButtonAccessibility (SafeCategory)

- (void)_buttonAction:(id)sender {
    [super _buttonAction:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_showConfirmationAnimationDidStop:(id)animation finished:(id)finished context:(void *)context {
    [super _showConfirmationAnimationDidStop:animation finished:finished context:context];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Style 1 is an iTunes Plus price: "<price>, iTunes Plus". */
- (NSString *)accessibilityLabel {
    if ([[self safeValueForKey:@"style"] intValue] == 1) {
        return [NSString stringWithFormat:@"%@, %@", [super accessibilityLabel], accessibilityLocalizedString(@"iTunesPlus")];
    }
    return [super accessibilityLabel];
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"press.buy");
}

@end

@implementation SUPriceButtonAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUPriceButton");
}

@end

@implementation SUPriceButtonAccessibility_super
@end

#pragma mark - SUTableCell and SUTableCellContentView

@implementation SUTableCellAccessibility (SafeCategory)

- (NSString *)accessibilityLanguage {
    return [UIApp _accessibilityContentLanguage];
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %x> : %@ -- :%@:", [self class], self,
                                      [self safeValueForKey:@"_configurationView"], [self accessibilityTableViewCellText]];
}

- (NSString *)accessibilityHint {
    return [[self safeValueForKey:@"_configurationView"] accessibilityHint];
}

- (id)accessibilityTableViewCellText {
    return [[self safeValueForKey:@"_configurationView"] accessibilityLabel];
}

/* The row whose item the store page previews is "selected". */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    id controller = [[self safeValueForKey:@"superview"] safeValueForKey:@"delegate"];
    if ([controller isKindOfClass:NSClassFromString(@"MSStructuredPageViewController")]) {
        id item = [[controller safeValueForKey:@"_activePreviewOverlay"] safeValueForKey:@"_item"];
        if (item != nil) {
            id represented = [[[self safeValueForKey:@"_configurationView"] safeValueForKey:@"_configuration"]
                safeValueForKey:@"representedObject"];
            if ([represented isEqual:item]) {
                traits |= UIAccessibilityTraitSelected;
            }
        }
    }
    return traits;
}

@end

@implementation SUTableCellAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTableCell");
}

@end

@implementation SUTableCellAccessibility_super
@end

@implementation SUTableCellContentViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLanguage {
    return [UIApp safeValueForKey:@"_accessibilityContentLanguage"];
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<SUTableCellContentView %x> : %@", self, [self safeValueForKey:@"_configuration"]];
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_configuration"] accessibilityLabel];
}

- (NSString *)accessibilityHint {
    return [[self safeValueForKey:@"_configuration"] accessibilityHint];
}

@end

@implementation SUTableCellContentViewAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTableCellContentView");
}

@end

@implementation SUTableCellContentViewAccessibility_super
@end

#pragma mark - Cell configurations

/* SUCellConfiguration (SafeCategory) is empty on the 3GS (SUAXEmptyCategories.c). */
@implementation SUCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUCellConfiguration");
}

@end

@implementation SUCellConfigurationAccessibility_super
@end

@implementation SUCompletionCellConfigurationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return _SUAXStrings(self)[0];
}

@end

@implementation SUCompletionCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUCompletionCellConfiguration");
}

@end

@implementation SUCompletionCellConfigurationAccessibility_super
@end

@implementation SUTouchCaptureViewAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return YES;
}

@end

@implementation SUTouchCaptureViewAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTouchCaptureView");
}

@end

@implementation SUTouchCaptureViewAccessibility_super
@end

@implementation SUCellConfigurationCacheAccessibility (SafeCategory)

/* As on the 3GS, cell reuse is switched off... */
- (void)setCellReuseSource:(id)source {
    (void)source;
}

/* ...and the cache always hands out its own configuration for a row, growing the list (by
 * instances of the first configuration's class, up to row + 5) when the row is past its end. */
- (id)configurationForRow:(unsigned int)row {
    NSMutableArray *configurations = [self safeValueForKey:@"_configurations"];
    NSUInteger count = [configurations count];
    if (count <= row) {
        Class configurationClass = [[configurations objectAtIndex:0] class];
        for (int added = 0; added != (int)(row + 5 - count); added++) {
            id configuration = [[configurationClass alloc] init];
            [configurations addObject:configuration];
            [configuration release];
        }
    }
    return [configurations objectAtIndex:row];
}

@end

@implementation SUCellConfigurationCacheAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUCellConfigurationCache");
}

@end

@implementation SUCellConfigurationCacheAccessibility_super
@end

@implementation ISBannerInfoAccessibility (SafeCategory)

- (BOOL)loadFromDictionary:(id)dictionary dataSource:(id)dataSource {
    return [super loadFromDictionary:dictionary dataSource:dataSource];
}

@end

@implementation ISBannerInfoAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"ISBannerInfo");
}

@end

@implementation ISBannerInfoAccessibility_super
@end

@implementation SUBannerCellConfigurationAccessibility (SafeCategory)

- (NSString *)accessibilityLanguage {
    return [UIApp safeValueForKey:@"_accessibilityContentLanguage"];
}

- (id)accessibilityTableViewCellText {
    return accessibilityLocalizedString(@"featured.album");
}

@end

@implementation SUBannerCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUBannerCellConfiguration");
}

@end

@implementation SUBannerCellConfigurationAccessibility_super
@end

@implementation SUBannerCellAccessibility (SafeCategory)

/* Only the banner's left and right buttons are elements, both named by the banner's text. */
- (void)_reloadButtons {
    [super _reloadButtons];
    for (id view in [self safeValueForKey:@"subviews"]) {
        [view setIsAccessibilityElement:NO];
    }
    [[self safeValueForKey:@"_leftButton"] setIsAccessibilityElement:YES];
    [[self safeValueForKey:@"_leftButton"] setAccessibilityLabel:
        [[[self safeValueForKey:@"_configurationView"] safeValueForKey:@"_configuration"] accessibilityTableViewCellText]];
    [[self safeValueForKey:@"_rightButton"] setIsAccessibilityElement:YES];
    [[self safeValueForKey:@"_rightButton"] setAccessibilityLabel:
        [[[self safeValueForKey:@"_configurationView"] safeValueForKey:@"_configuration"] accessibilityTableViewCellText]];
}

@end

@implementation SUBannerCellAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUBannerCell");
}

@end

@implementation SUBannerCellAccessibility_super
@end

#pragma mark - Store pages

@implementation SUStructuredPageViewControllerAccessibility (SafeCategory)

/* After a buy, drop the table's cached AX children a quarter second later. */
- (void)_priceButtonAction:(id)sender {
    [super _priceButtonAction:sender];
    id table = [[sender superview] superview];
    [self performSelector:@selector(_accessibilityClearTable:) withObject:table afterDelay:0.25];
}

- (void)_accessibilityClearTable:(id)table {
    UIAccessibilitySetObjectIvarForKey(nil, table);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation SUStructuredPageViewControllerAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUStructuredPageViewController");
}

@end

@implementation SUStructuredPageViewControllerAccessibility_super
@end

@implementation SUTermsAndConditionsViewAccessibility (SafeCategory)

/* The terms-and-conditions label is a link. */
- (id)_termsAndConditionsControl {
    id control = [super _termsAndConditionsControl];
    id label = [control safeValueForKey:@"_label"];
    [label setAccessibilityTraits:[label accessibilityTraits] | UIAccessibilityTraitLink];
    return control;
}

@end

@implementation SUTermsAndConditionsViewAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTermsAndConditionsView");
}

@end

@implementation SUTermsAndConditionsViewAccessibility_super
@end

@implementation SUReviewsButtonAccessibility (SafeCategory)

/* "<title>. <n> stars" (the stars only when there are ratings). */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id title = [self safeValueForKey:@"title"];
    if ([title length] != 0) {
        [label appendString:title];
    }
    if ([[self safeValueForKey:@"_userRatingCount"] integerValue] > 0) {
        NSString *stars = starStringForStarCount([[self safeValueForKey:@"_userRating"] floatValue]);
        if ([stars length] != 0) {
            [label appendFormat:([label length] == 0 ? @"%@" : @". %@"), stars];
        }
    }
    return label;
}

@end

@implementation SUReviewsButtonAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUReviewsButton");
}

@end

@implementation SUReviewsButtonAccessibility_super
@end

@implementation SUApplicationAccessibility (SafeCategory)

- (id)_accessibilityContentLanguage {
    return [self safeValueForKey:@"storeContentLanguage"];
}

/* Once the store has loaded MessageUI, load its .axbundle too. */
+ (void)loadMessageUIIfNecessary {
    [super loadMessageUIIfNecessary];
    [UIAccessibilityLoader _loadAXBundleForBundle:[NSBundle bundleWithIdentifier:@"com.apple.messageui"] didLoad:NULL];
}

@end

@implementation SUApplicationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUApplication");
}

@end

@implementation SUApplicationAccessibility_super
@end

@implementation SUStorePageViewControllerAccessibility (SafeCategory)

- (BOOL)reloadForSectionsWithGroup:(id)group {
    BOOL reloaded = [super reloadForSectionsWithGroup:group];
    [[self safeValueForKey:@"_sectionSwitchControl"] setAccessibilityLanguage:[UIApp safeValueForKey:@"_accessibilityContentLanguage"]];
    return reloaded;
}

/* Leaving the loading placeholder for real content changes the layout. */
- (void)_setActiveChildViewController:(id)controller {
    id previous = [self safeValueForKey:@"_activeChildViewController"];
    BOOL wasPlaceholder = [previous isKindOfClass:NSClassFromString(@"SUPlaceholderViewController")];
    [super _setActiveChildViewController:controller];
    if (previous != controller && wasPlaceholder) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

@end

@implementation SUStorePageViewControllerAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUStorePageViewController");
}

@end

@implementation SUStorePageViewControllerAccessibility_super
@end

#pragma mark - Reviews and load-more rows

@implementation SUReviewCellConfigurationAccessibility (SafeCategory)

/* "<title>, <stars>, <author/date>, <review>" from the configuration's strings (1, stars, 2, 0). */
- (NSString *)accessibilityLabel {
    NSString **strings = _SUAXStrings(self);
    NSMutableString *label = [NSMutableString string];
    [label appendString:strings[1]];
    id info = [[self safeValueForKey:@"_representedObject"] safeValueForKey:@"info"];
    if (info != nil) {
        NSString *stars = starStringForStarCount([[info safeValueForKey:@"userRating"] floatValue]);
        if ([stars length] != 0) {
            if ([label length] != 0) {
                [label appendString:@", "];
            }
            [label appendString:stars];
        }
    }
    if ([strings[2] length] != 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:strings[2]];
    }
    if ([strings[0] length] != 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:strings[0]];
    }
    return label;
}

@end

@implementation SUReviewCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUReviewCellConfiguration");
}

@end

@implementation SUReviewCellConfigurationAccessibility_super
@end

@implementation SUReviewsHeaderCellConfigurationAccessibility (SafeCategory)

/* "<title>, <stars>, <count>" from the configuration's strings (1, stars, 0). */
- (NSString *)accessibilityLabel {
    NSString **strings = _SUAXStrings(self);
    NSMutableString *label = [NSMutableString string];
    [label appendString:strings[1]];
    id info = [[self safeValueForKey:@"_representedObject"] safeValueForKey:@"info"];
    if (info != nil) {
        NSString *stars = starStringForStarCount([[info safeValueForKey:@"userRating"] floatValue]);
        if ([stars length] != 0) {
            if ([label length] != 0) {
                [label appendString:@", "];
            }
            [label appendString:stars];
        }
    }
    if ([strings[0] length] != 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:strings[0]];
    }
    return label;
}

@end

@implementation SUReviewsHeaderCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUReviewsHeaderCellConfiguration");
}

@end

@implementation SUReviewsHeaderCellConfigurationAccessibility_super
@end

@implementation SULoadMoreCellConfigurationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return _SUAXStrings(self)[0];
}

@end

@implementation SULoadMoreCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SULoadMoreCellConfiguration");
}

@end

@implementation SULoadMoreCellConfigurationAccessibility_super
@end

#pragma mark - SURatingControl, SUTextContentView, SUTableHeaderView

@implementation SURatingControlAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Adjust by a fifth (one star) within 0..1, in float as on the 3GS. */
- (void)accessibilityDecrement {
    float value = [[self safeValueForKey:@"value"] floatValue];
    if (value > 0.0f) {
        [self setValue:value - 0.2f];
    }
}

- (void)accessibilityIncrement {
    float value = [[self safeValueForKey:@"value"] floatValue];
    if (value < 1.0f) {
        [self setValue:value + 0.2f];
    }
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"starRating.label");
}

- (NSString *)accessibilityValue {
    long stars = lroundf([[self safeValueForKey:@"value"] floatValue] * 5.0f);
    NSString *key = stars == 1 ? @"star.count.singular" : @"star.count.plural";
    return [NSString stringWithFormat:accessibilityLocalizedString(key), stars];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitIncremental;
}

@end

@implementation SURatingControlAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SURatingControl");
}

@end

@implementation SURatingControlAccessibility_super
@end

@implementation SUTextContentViewAccessibility (SafeCategory)

/* The text with its placeholder as a label ("<text>, <placeholder>" format), or whichever exists. */
- (NSString *)accessibilityLabel {
    id placeholder = [self safeValueForKey:@"placeholder"];
    id text = [[self safeValueForKey:@"text"] accessibilityLabel];
    if (text == nil) {
        return placeholder;
    }
    if ([placeholder length] == 0) {
        return text;
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"textContent.with.label.format"), text, placeholder];
}

@end

@implementation SUTextContentViewAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTextContentView");
}

@end

@implementation SUTextContentViewAccessibility_super
@end

@implementation SUTableHeaderViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<title>, <subtitle>, " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"title"];
    id subtitle = [self safeValueForKey:@"subtitle"];
    NSMutableString *label = [NSMutableString string];
    if ([title length] != 0) {
        [label appendFormat:@"%@, ", title];
    }
    if ([subtitle length] != 0) {
        [label appendFormat:@"%@, ", subtitle];
    }
    return label;
}

@end

@implementation SUTableHeaderViewAccessibility

+ (void)_initializeSafeCategory {
    SUAX_INSTALL_ON(@"SUTableHeaderView");
}

@end

@implementation SUTableHeaderViewAccessibility_super
@end
