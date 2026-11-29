#include "YTAXInternal.h"
#include "AXRuntime.h"

/* YouTube.axbundle, the rest of the 3GS bundle (__text 0xee8-0x1660): video rows ("<title>, rated
 * <n> stars, <views> views, <duration>, by <author>" from video.format, the duration through
 * MediaPlayerFramework.axbundle's +[MediaPlayerAccessibility stringForDuration:] when that bundle
 * is loaded), the video details text, the empty-category label, the star-rating control
 * (adjustable in fifths), and screen-change notifications around playing and sharing. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitIncremental;
extern long lroundf(float x);

@interface NSObject (YTAXViewMessages)
- (NSUInteger)unsignedIntegerValue;
- (float)value;
- (void)setValue:(float)value;
- (UIAccessibilityTraits)accessibilityTraits;
- (void)_hideShareAnimationDidStop;
- (void)shareVideo:(id)video;
- (void)_hideVideoAnimationDidStop:(id)sender;
- (void)_playVideoAnimationDidStop:(id)sender;
- (void)setVideo:(id)video;
@end

YTAX_SAFE_CATEGORY_INTERFACE(YTVideoAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTVideoInfoTableViewCellAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTVideoTableViewCellAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTVideoCategoryViewAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTControllerAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTLoadTableViewCellAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(ASRatingControlAccessibility)
YTAX_SAFE_CATEGORY_INTERFACE(YTVideoRelatedViewAccessibility)

#pragma mark - NSObject (ZOTNSObjectYTVideoReference)

/* An empty default on NSObject (3GS 0xee8): declares -duration for the video reference. */
@implementation NSObject (ZOTNSObjectYTVideoReference)

- (NSUInteger)duration {
    return 0;
}

@end

#pragma mark - YTVideo

@implementation YTVideoAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTVideo");
}

@end

@implementation YTVideoAccessibility_super
@end

@implementation YTVideoAccessibility (SafeCategory)

/* "<description> <date added> <category> <tags>" (video.extended.format), only when all four
 * exist; otherwise the tags string (nil or not), as on the 3GS. */
- (id)accessibilityExtendedText {
    id description = [self safeValueForKey:@"videoDescription"];
    id dateAdded = [self safeValueForKey:@"dateAddedString"];
    id category = [self safeValueForKey:@"category"];
    id tags = [self safeValueForKey:@"tagsString"];
    if (description != nil && dateAdded != nil && category != nil && tags != nil) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"video.extended.format"), description,
                                          dateAdded, category, tags];
    }
    return tags;
}

/* video.format with title, rating, views, duration ("00:00" unless MediaPlayerAccessibility can
 * format it) and author; the label is an AXAttributedString marked as a number token. The 3GS
 * also looks up the range of the view count in the label and then does not use it; the lookup is
 * kept. */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"title"];
    id author = [self safeValueForKey:@"author"];
    NSUInteger views = [[self safeValueForKey:@"numberOfViews"] unsignedIntegerValue];
    NSUInteger rating = [[self safeValueForKey:@"rating"] unsignedIntegerValue];
    id durationText = @"00:00";
    id duration = [[self safeValueForKey:@"anyVideoReference"] safeValueForKey:@"duration"];
    Class mediaPlayer = NSClassFromString(@"MediaPlayerAccessibility");
    if ([mediaPlayer respondsToSelector:NSSelectorFromString(@"stringForDuration:")] && duration != nil) {
        durationText = [mediaPlayer performSelector:@selector(stringForDuration:) withObject:duration];
    }
    NSString *text = [NSString stringWithFormat:accessibilityLocalizedString(@"video.format"), title, rating, views,
                                                durationText, author];
    AXAttributedString *label = [AXAttributedString axAttributedStringWithString:text];
    (void)[text rangeOfString:[NSString stringWithFormat:@"%d", views]];
    [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber];
    return (NSString *)label;
}

@end

#pragma mark - Video rows

@implementation YTVideoInfoTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityTableViewCellText {
    return [[self safeValueForKey:@"video"] accessibilityLabel];
}

@end

@implementation YTVideoInfoTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTVideoInfoTableViewCell");
}

@end

@implementation YTVideoInfoTableViewCellAccessibility_super
@end

@implementation YTVideoTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityTableViewCellText {
    return [[self safeValueForKey:@"video"] accessibilityLabel];
}

@end

@implementation YTVideoTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTVideoTableViewCell");
}

@end

@implementation YTVideoTableViewCellAccessibility_super
@end

#pragma mark - YTVideoCategoryView

@implementation YTVideoCategoryViewAccessibility (SafeCategory)

/* An element only while the category has no videos: it then says "no videos". */
- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"_hasNoVideos"] boolValue];
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"no.videos");
}

@end

@implementation YTVideoCategoryViewAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTVideoCategoryView");
}

@end

@implementation YTVideoCategoryViewAccessibility_super
@end

#pragma mark - YTController

@implementation YTControllerAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTController");
}

@end

@implementation YTControllerAccessibility_super
@end

@implementation YTControllerAccessibility (SafeCategory)

- (void)_hideShareAnimationDidStop {
    [super _hideShareAnimationDidStop];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)shareVideo:(id)video {
    [super shareVideo:video];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_hideVideoAnimationDidStop:(id)sender {
    [super _hideVideoAnimationDidStop:sender];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_playVideoAnimationDidStop:(id)sender {
    [super _playVideoAnimationDidStop:sender];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

#pragma mark - YTLoadTableViewCell

@implementation YTLoadTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"textLabel"] accessibilityLabel];
}

@end

@implementation YTLoadTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTLoadTableViewCell");
}

@end

@implementation YTLoadTableViewCellAccessibility_super
@end

#pragma mark - ASRatingControl (the star rating)

@implementation ASRatingControlAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Adjust by a fifth (one star), within 0..1; the arithmetic is in double, as on the 3GS. */
- (void)accessibilityDecrement {
    float value = [self value];
    if (value > 0.0f) {
        [self setValue:(float)((double)value - 0.2)];
    }
}

- (void)accessibilityIncrement {
    float value = [self value];
    if (value < 1.0f) {
        [self setValue:(float)((double)value + 0.2)];
    }
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"starRating.label");
}

/* "<n> star(s)": lroundf(value * 5). */
- (NSString *)accessibilityValue {
    long stars = lroundf([self value] * 5.0f);
    NSString *key = stars == 1 ? @"starRating.format.singular" : @"starRating.format.plural";
    return [NSString stringWithFormat:accessibilityLocalizedString(key), stars];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitIncremental;
}

@end

/* Empty defaults on NSObject (3GS 0x146c, 0x1470): declare the rating control's float -value and
 * -setValue:. As on the 3GS every object in the YouTube process then answers these two selectors. */
@implementation NSObject (ZOTNSObjectSRatingControl)

- (float)value {
    return 0.0f;
}

- (void)setValue:(float)value {
    (void)value;
}

@end

@implementation ASRatingControlAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"ASRatingControl");
}

@end

@implementation ASRatingControlAccessibility_super
@end

#pragma mark - YTVideoRelatedView

@implementation YTVideoRelatedViewAccessibility

+ (void)_initializeSafeCategory {
    YTAX_INSTALL_ON(@"YTVideoRelatedView");
}

@end

@implementation YTVideoRelatedViewAccessibility_super
@end

@implementation YTVideoRelatedViewAccessibility (SafeCategory)

/* A new video replaces the related list: drop the cached AX children (UIKit.axbundle's
 * -_accessibilityClearChildren, sent through KVC). */
- (void)setVideo:(id)video {
    [super setVideo:video];
    [self safeValueForKey:@"_accessibilityClearChildren"];
}

@end
