#include "MSTOREAXInternal.h"

/* Tier B completion (second worker): the 15 table-cell / view safe categories of MobileStore.axbundle
 * (3GS __text 0x8c0-0x1f6c, outside the app category and glue in MobileStoreAX.m), the exported
 * starStringForStarCount (0xa44) and the MSTrackAccessibilityElement class (0x14bc). Method order
 * inside each category follows the 3GS method lists. Format strings and string-array slots were taken
 * from the thumb disassembly where Ghidra dropped them. The cell configurations' strings come from the
 * app's own -_accessibilityStringsArrayPointer (an NSData of NSString pointers), after
 * -_accessibilityReloadMediaStrings. */

MSTOREAX_SAFE_CATEGORY_INTERFACE(MSItemCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSAlbumCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTrackCellContentsAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSAlbumPropertiesViewAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSCollectionCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTwoLineTrackCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTrackListHeaderViewAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSLoadMoreCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTrackListCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSDownloadCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSDownloadCellAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSThreeLineTrackCellConfigurationAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTrackListCopyrightFooterViewAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSDownloadProgressScrubberAccessibility)
MSTOREAX_SAFE_CATEGORY_INTERFACE(MSTrackListLinkCellConfigurationAccessibility)

@implementation MSItemCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSItemCellConfiguration");
}

@end

@implementation MSItemCellConfigurationAccessibility_super
@end

@implementation MSAlbumCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSAlbumCellConfiguration");
}

@end

@implementation MSAlbumCellConfigurationAccessibility_super
@end

@implementation MSTrackCellContentsAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTrackCellContents");
}

@end

@implementation MSTrackCellContentsAccessibility_super
@end

@implementation MSAlbumPropertiesViewAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSAlbumPropertiesView");
}

@end

@implementation MSAlbumPropertiesViewAccessibility_super
@end

@implementation MSCollectionCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSCollectionCellConfiguration");
}

@end

@implementation MSCollectionCellConfigurationAccessibility_super
@end

@implementation MSTwoLineTrackCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTwoLineTrackCellConfiguration");
}

@end

@implementation MSTwoLineTrackCellConfigurationAccessibility_super
@end

@implementation MSTrackListHeaderViewAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTrackListHeaderView");
}

@end

@implementation MSTrackListHeaderViewAccessibility_super
@end

@implementation MSLoadMoreCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSLoadMoreCellConfiguration");
}

@end

@implementation MSLoadMoreCellConfigurationAccessibility_super
@end

@implementation MSTrackListCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTrackListCellConfiguration");
}

@end

@implementation MSTrackListCellConfigurationAccessibility_super
@end

@implementation MSDownloadCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSDownloadCellConfiguration");
}

@end

@implementation MSDownloadCellConfigurationAccessibility_super
@end

@implementation MSDownloadCellAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSDownloadCell");
}

@end

@implementation MSDownloadCellAccessibility_super
@end

@implementation MSThreeLineTrackCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSThreeLineTrackCellConfiguration");
}

@end

@implementation MSThreeLineTrackCellConfigurationAccessibility_super
@end

@implementation MSTrackListCopyrightFooterViewAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTrackListCopyrightFooterView");
}

@end

@implementation MSTrackListCopyrightFooterViewAccessibility_super
@end

@implementation MSDownloadProgressScrubberAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSDownloadProgressScrubber");
}

@end

@implementation MSDownloadProgressScrubberAccessibility_super
@end

@implementation MSTrackListLinkCellConfigurationAccessibility

+ (void)_initializeSafeCategory {
    MSTOREAX_INSTALL_ON(@"MSTrackListLinkCellConfiguration");
}

@end

@implementation MSTrackListLinkCellConfigurationAccessibility_super
@end

static NSString *const *MSTOREAXStrings(id configuration) {
    [configuration _accessibilityReloadMediaStrings];
    return (NSString *const *)[[configuration safeValueForKey:@"_accessibilityStringsArrayPointer"] bytes];
}

/* Exported (symbol _starStringForStarCount), as on the 3GS: the 0..1 rating clamped, rounded to a
 * tenth and scaled to five stars; "%.1f stars"-style when it is not whole. */
NSString *starStringForStarCount(float rating) {
    if (rating > 1.0f) {
        rating = 1.0f;
    } else if (rating <= 0.0f) {
        rating = 0.0f;
    }
    float stars = rintf(rating * 10.0f) / 10.0f * 5.0f;
    int whole = (int)stars;
    if (stars > (float)whole) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"star.count.plural.float"), (double)stars];
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(whole == 1 ? @"star.count.singular" : @"star.count.plural"),
                                      whole];
}

#pragma mark - Item cells (shared video / ringtone suffix)

@implementation MSItemCellConfigurationAccessibility (SafeCategory)

/* mediaIconType 2 = "video", 1 = "ringtone", else nil. The 3GS also reads _context and drops it. */
- (id)_accessibilityVideoIconString {
    (void)[self safeValueForKey:@"_context"];
    int type = [[self safeValueForKey:@"mediaIconType"] intValue];
    NSString *key;
    if (type == 2) {
        key = @"video";
    } else if (type == 1) {
        key = @"ringtone";
    } else {
        return nil;
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation MSAlbumCellConfigurationAccessibility (SafeCategory)

/* "<album>, <artist>, <stars>, <price>, <video>, " (string slots 1, 3, 2). */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSMutableString *label = [NSMutableString string];
    if (strings[1] != nil) {
        [label appendFormat:@"%@, ", strings[1]];
    }
    if (strings[3] != nil) {
        [label appendFormat:@"%@, ", strings[3]];
    }
    NSString *third = strings[2];
    if (third != nil) {
        float rating = [[[[self safeValueForKey:@"_representedObject"] safeValueForKey:@"info"]
            safeValueForKey:@"userRating"] floatValue];
        [label appendFormat:@"%@, ", starStringForStarCount(rating)];
        [label appendFormat:@"%@, ", third];
    }
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    if (video != nil) {
        [label appendFormat:@"%@, ", video];
    }
    return label;
}

@end

@implementation MSTrackCellContentsAccessibility (SafeCategory)

/* "<track>. <artist>. Explicit. <video>, ". */
- (NSString *)accessibilityLabel {
    id item = [self safeValueForKey:@"_item"];
    id info = [item safeValueForKey:@"info"];
    id title = [item accessibilityLabel];
    id artist = [info safeValueForKey:@"artist"];
    BOOL isExplicit = [[info safeValueForKey:@"isExplicit"] boolValue];
    NSMutableString *label = [NSMutableString stringWithFormat:@"%@. %@.", title, artist];
    if (isExplicit) {
        [label appendFormat:@" %@. ", accessibilityLocalizedString(@"explicit.content")];
    }
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    if ([video length] != 0) {
        [label appendFormat:@"%@, ", video];
    }
    return label;
}

@end

@implementation MSAlbumPropertiesViewAccessibility (SafeCategory)

/* "<artist>. <album>. <item counts>. <release date>. " */
- (NSString *)accessibilityLabel {
    id artist = [[self safeValueForKey:@"_artistLabel"] accessibilityLabel];
    id album = [[self safeValueForKey:@"_albumLabel"] accessibilityLabel];
    id counts = [[self safeValueForKey:@"_itemCountsLabel"] accessibilityLabel];
    id released = [[self safeValueForKey:@"_releaseDateLabel"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([artist length] != 0) {
        [label appendFormat:@"%@. ", artist];
    }
    if ([album length] != 0) {
        [label appendFormat:@"%@. ", album];
    }
    if ([counts length] != 0) {
        [label appendFormat:@"%@. ", counts];
    }
    if ([released length] != 0) {
        [label appendFormat:@"%@. ", released];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation MSCollectionCellConfigurationAccessibility (SafeCategory)

/* String slots 2 then 1, then the video suffix, each followed by ", ". */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *third = strings[2];
    NSString *second = strings[1];
    NSMutableString *label = [NSMutableString string];
    if ([third length] != 0) {
        [label appendFormat:@"%@, ", third];
    }
    if ([second length] != 0) {
        [label appendFormat:@"%@, ", second];
    }
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    if ([video length] != 0) {
        [label appendFormat:@"%@, ", video];
    }
    return label;
}

@end

@implementation MSTwoLineTrackCellConfigurationAccessibility (SafeCategory)

/* "<slot 2>. <slot 1>. [Explicit. ]<video>, " (slot 0 non-empty marks explicit content). */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *third = strings[2];
    NSString *second = strings[1];
    NSString *first = strings[0];
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    NSMutableString *label = [NSMutableString string];
    if ([third length] != 0) {
        [label appendFormat:@"%@. ", third];
    }
    if ([second length] != 0) {
        [label appendFormat:@"%@. ", second];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@. ", accessibilityLocalizedString(@"explicit.content")];
    }
    if ([video length] != 0) {
        [label appendFormat:@"%@, ", video];
    }
    return label;
}

@end

#pragma mark - Track list header (album title + price button)

/* The header's text element: always as large as its container (the header view). */
@interface MSTrackAccessibilityElement : UIAccessibilityElement
@end

@implementation MSTrackAccessibilityElement

- (CGRect)accessibilityFrame {
    return [[self accessibilityContainer] accessibilityFrame];
}

@end

@implementation MSTrackListHeaderViewAccessibility (SafeCategory)

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityChildren] count];
}

/* The touched child, last child first. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    (void)point;
    CGPoint location = {0.0f, 0.0f};
    GSEventRef gsEvent = (GSEventRef)[event _gsEvent];
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    for (id child in [[[self _accessibilityChildren] reverseObjectEnumerator] allObjects]) {
        if (CGRectContainsPoint([child accessibilityFrame], location)) {
            return child;
        }
    }
    return nil;
}

/* One MSTrackAccessibilityElement carrying the header's label and language, then the price button;
 * built once and cached as an object ivar keyed by the view. */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        MSTrackAccessibilityElement *element = [[MSTrackAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setAccessibilityLabel:[self accessibilityLabel]];
        [element setAccessibilityLanguage:[self accessibilityLanguage]];
        [element setAccessibilityFrame:[self accessibilityFrame]];
        [children addObject:element];
        [element release];
        id priceButton = [self safeValueForKey:@"_priceButton"];
        if (priceButton != nil) {
            [children addObject:priceButton];
        }
    }
    return children;
}

/* The store's content language. */
- (id)accessibilityLanguage {
    return [UIApp safeValueForKey:@"_accessibilityContentLanguage"];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* "<artist>, <album>, <release date>, " */
- (NSString *)accessibilityLabel {
    id album = [[self safeValueForKey:@"_albumLabel"] accessibilityLabel];
    id artist = [[self safeValueForKey:@"_artistLabel"] accessibilityLabel];
    id released = [[self safeValueForKey:@"_releaseDateLabel"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([artist length] != 0) {
        [label appendFormat:@"%@, ", artist];
    }
    if ([album length] != 0) {
        [label appendFormat:@"%@, ", album];
    }
    if ([released length] != 0) {
        [label appendFormat:@"%@, ", released];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

#pragma mark - Load-more, track list, download cells

@implementation MSLoadMoreCellConfigurationAccessibility (SafeCategory)

/* "<slot 1>. <slot 0>. " */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *second = strings[1];
    NSString *first = strings[0];
    NSMutableString *label = [NSMutableString string];
    if ([second length] != 0) {
        [label appendFormat:@"%@. ", second];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@. ", first];
    }
    return label;
}

@end

@implementation MSTrackListCellConfigurationAccessibility (SafeCategory)

/* "Track <n>, <title>, <artist>,  <m:ss> <price>, <video>, ": the duration (slot 1) loses its
 * parentheses and carries the MM:SS duration token over its " %@ " span. */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *first = strings[0];
    NSString *duration = strings[1];
    NSString *index = strings[4];
    NSString *fourth = strings[3];
    NSString *third = strings[2];
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    NSMutableString *label = [NSMutableString string];
    if ([index length] != 0) {
        [label appendFormat:accessibilityLocalizedString(@"track.index"), index];
    }
    if ([fourth length] != 0) {
        [label appendFormat:@"%@, ", fourth];
    }
    if ([third length] != 0) {
        [label appendFormat:@"%@, ", third];
    }
    NSUInteger durationStart;
    NSUInteger durationLength;
    if ([duration length] == 0) {
        durationStart = NSNotFound;
        durationLength = 0;
    } else {
        NSMutableString *time = [duration mutableCopyWithZone:NULL];
        [time replaceOccurrencesOfString:@"(" withString:@"" options:0 range:NSMakeRange(0, [time length])];
        [time replaceOccurrencesOfString:@")" withString:@"" options:0 range:NSMakeRange(0, [time length])];
        durationStart = [label length];
        [label appendFormat:@" %@ ", time];
        durationLength = [label length] - durationStart;
        [time release];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@, ", first];
    }
    if ([video length] != 0) {
        [label appendFormat:@"%@, ", video];
    }
    AXAttributedString *result = [AXAttributedString axAttributedStringWithString:label];
    if (durationStart != NSNotFound) {
        [result setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
                   withRange:NSMakeRange(durationStart, durationLength)];
    }
    return result;
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"track.list.listen.hint");
}

@end

@implementation MSDownloadCellConfigurationAccessibility (SafeCategory)

/* Download progress changes under the cursor. */
- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitUpdatesFrequently;
}

/* "<slot 1>. <slot 0>. " */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *second = strings[1];
    NSString *first = strings[0];
    NSMutableString *label = [NSMutableString string];
    if ([second length] != 0) {
        [label appendFormat:@"%@. ", second];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@. ", first];
    }
    return label;
}

@end

@implementation MSDownloadCellAccessibility (SafeCategory)

/* After the app sets the accessory button up: "Resume download" for a failed or paused download,
 * "Pause download" for an active one. */
- (void)_reloadAccessoryButton {
    [super _reloadAccessoryButton];
    id download = [[self safeValueForKey:@"configuration"] safeValueForKey:@"representedObject"];
    id status = [download safeValueForKey:@"status"];
    NSString *key;
    if ([[status safeValueForKey:@"failed"] boolValue] || [[status safeValueForKey:@"paused"] boolValue]) {
        key = @"resume.download.button";
    } else if ([[download safeValueForKey:@"isActive"] boolValue]) {
        key = @"pause.download.button";
    } else {
        return;
    }
    [[self safeValueForKey:@"_accessoryButton"] setAccessibilityLabel:accessibilityLocalizedString(key)];
}

@end

@implementation MSThreeLineTrackCellConfigurationAccessibility (SafeCategory)

/* "<slot 3>. <slot 2>. <slot 1>. [Explicit. ]<video>, " (slot 0 non-empty marks explicit content). */
- (NSString *)accessibilityLabel {
    NSString *const *strings = MSTOREAXStrings(self);
    NSString *fourth = strings[3];
    NSString *third = strings[2];
    NSString *second = strings[1];
    NSString *first = strings[0];
    id video = [self safeValueForKey:@"_accessibilityVideoIconString"];
    NSMutableString *label = [NSMutableString string];
    if ([fourth length] != 0) {
        [label appendFormat:@"%@. ", fourth];
    }
    if ([third length] != 0) {
        [label appendFormat:@"%@. ", third];
    }
    if ([second length] != 0) {
        [label appendFormat:@"%@. ", second];
    }
    if ([first length] != 0) {
        [label appendFormat:@"%@. ", accessibilityLocalizedString(@"explicit.content")];
    }
    if ([video length] != 0) {
        [label appendFormat:@"%@, ", video];
    }
    return label;
}

@end

#pragma mark - Footer, progress, link cell

@implementation MSTrackListCopyrightFooterViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"text"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation MSDownloadProgressScrubberAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitNone;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"download.progress.title");
}

@end

@implementation MSTrackListLinkCellConfigurationAccessibility (SafeCategory)

/* The link's text (string slot 0). */
- (NSString *)accessibilityLabel {
    return MSTOREAXStrings(self)[0];
}

@end
