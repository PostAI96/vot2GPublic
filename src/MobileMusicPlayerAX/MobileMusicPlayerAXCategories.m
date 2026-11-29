#include "MobileMusicPlayerAXInternal.h"

/* The safe categories of MobileMusicPlayer.axbundle (3GS __text 0x1978-0x34cc), in the 3GS __text
 * order. Method order inside each category follows the 3GS method lists. Format strings and the
 * string-array slots each label reads were taken from the thumb disassembly (Ghidra drops the
 * varargs of -appendFormat: and +stringWithFormat:).
 *
 * The lists: the iPod app's table rows are MediaTableCell (a UITableViewCell subclass of the app)
 * drawing a "cell configuration" object; MediaTableCellAccessibility makes the cell the element and
 * takes its label from the configuration's -accessibilityLabel, which the *CellConfiguration
 * categories below build from the configuration's string array. That array comes from
 * -[ArrayCellConfiguration _accessibilityStringsArrayPointer], a method of the iPod app itself (an
 * NSData-like object whose -bytes are the configuration's NSString * slots); each label first sends
 * -_accessibilityReloadMediaStrings, i.e. the app's -reloadStrings (NSObject (AXPrivate) supplies an
 * empty default). Quirks kept: most labels end in ", " ("%@, " is appended per string), and the
 * movie label reads "Duration: , <time>, ". */

#pragma mark - MediaTableCell

APPAX_DECLARE_SAFE_CATEGORY(MediaTableCellAccessibility)

@implementation MediaTableCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"configuration"] accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Rows are never reused while VoiceOver may hold their elements. */
- (BOOL)reusable {
    return NO;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MediaTableCellAccessibility, @"MediaTableCell")

#pragma mark - CellConfigurationCache

APPAX_DECLARE_SAFE_CATEGORY(CellConfigurationCacheAccessibility)

@implementation CellConfigurationCacheAccessibility (SafeCategory)

/* When a row past the cached configurations is asked for, grows the cache by (row + 10 - count) new
 * instances of the class of configuration 0, then returns the row's configuration. The 3GS adds each
 * alloc/init'd object without releasing it (a small leak, kept). */
- (id)configurationForRow:(unsigned int)row {
    NSMutableArray *configurations = [self safeValueForKey:@"_configurations"];
    if ([configurations count] <= row) {
        NSUInteger count = [configurations count];
        Class configurationClass = [[configurations objectAtIndex:0] class];
        for (int i = 0; i < (int)(row + 10 - count); i++) {
            [configurations addObject:[[configurationClass alloc] init]];
        }
    }
    return [configurations objectAtIndex:row];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(CellConfigurationCacheAccessibility, @"CellConfigurationCache")

#pragma mark - FlipperButton

APPAX_DECLARE_SAFE_CATEGORY(FlipperButtonAccessibility)

@implementation FlipperButtonAccessibility (SafeCategory)

/* "Play view" on the front (album art) side, "Album tracks" on the back. */
- (NSString *)accessibilityLabel {
    NSString *key = [[self safeValueForKey:@"isOnFront"] boolValue] ? @"flipper.button.now.playing"
                                                                   : @"flipper.button.track.list";
    return accessibilityLocalizedString(key);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(FlipperButtonAccessibility, @"FlipperButton")

#pragma mark - MusicAlbumCell

APPAX_DECLARE_SAFE_CATEGORY(MusicAlbumCellAccessibility)

@implementation MusicAlbumCellAccessibility (SafeCategory)

/* "<artist>: <album>" when both are known, else the album. */
- (NSString *)accessibilityLabel {
    id album = [self safeValueForKey:@"album"];
    id artist = [self safeValueForKey:@"artist"];
    if (album != nil && artist != nil) {
        album = [NSString stringWithFormat:accessibilityLocalizedString(@"album.artist.cell.format"), artist, album];
    }
    return album;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MusicAlbumCellAccessibility, @"MusicAlbumCell")

#pragma mark - NowPlayingAlbumBackCell

APPAX_DECLARE_SAFE_CATEGORY(NowPlayingAlbumBackCellAccessibility)

@implementation NowPlayingAlbumBackCellAccessibility (SafeCategory)

/* "Track <n>, <title>, <duration>". The duration string comes from the app's
 * CopyProgressStringForSeconds and is not released (3GS). */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"_title"];
    unsigned int duration = [[self safeValueForKey:@"_duration"] unsignedIntValue];
    unsigned int index = [[self safeValueForKey:@"_index"] unsignedIntValue];
    NSString *progress = AXMobileMusicPlayerGlueCopyProgressStringForSeconds(duration);
    if (title == nil) {
        return nil;
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"now.playing.table.cell.format"), index, title,
                                      progress];
}

- (BOOL)accessibilityIsIgnored {
    return NO;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(NowPlayingAlbumBackCellAccessibility, @"NowPlayingAlbumBackCell")

#pragma mark - UserMessageView

APPAX_DECLARE_SAFE_CATEGORY(UserMessageViewAccessibility)

@implementation UserMessageViewAccessibility (SafeCategory)

/* "<title>. <subtitle>". */
- (NSString *)accessibilityLabel {
    NSString *title = [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
    if (title == nil) {
        title = @"";
    }
    NSString *subtitle = [[self safeValueForKey:@"_subtitleLabel"] accessibilityLabel];
    if (subtitle == nil) {
        subtitle = @"";
    }
    return [NSString stringWithFormat:@"%@. %@", title, subtitle];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(UserMessageViewAccessibility, @"UserMessageView")

#pragma mark - Cell configurations (string arrays)

/* The configuration's string slots (NSString *), from the iPod app's own accessor. */
static NSString *const *AXMMPStrings(id configuration) {
    return (NSString *const *)[[configuration safeValueForKey:@"_accessibilityStringsArrayPointer"] bytes];
}

APPAX_DECLARE_SAFE_CATEGORY(SimpleCellConfigurationAccessibility)

@implementation SimpleCellConfigurationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"title"];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(SimpleCellConfigurationAccessibility, @"SimpleCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(SongCellConfigurationAccessibility)

@implementation SongCellConfigurationAccessibility (SafeCategory)

/* "<song>, <artist/album>, [Currently playing., ]" (slots 0 and 1). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    if (strings[0] != nil) {
        [label appendFormat:@"%@, ", strings[0]];
    }
    if (strings[1] != nil) {
        [label appendFormat:@"%@, ", strings[1]];
    }
    id playing = [self safeValueForKey:@"_accessibilityPlayingIconString"];
    if (playing != nil) {
        [label appendFormat:@"%@, ", playing];
    }
    return label;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(SongCellConfigurationAccessibility, @"SongCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(TelevisionCellConfigurationAccessibility)

@implementation TelevisionCellConfigurationAccessibility (SafeCategory)

/* Slots 1, 0, 3, 4 in that order, then the unplayed / playing marks. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    if (strings[1] != nil) {
        [label appendFormat:@"%@, ", strings[1]];
    }
    if (strings[0] != nil) {
        [label appendFormat:@"%@, ", strings[0]];
    }
    if (strings[3] != nil) {
        [label appendFormat:@"%@, ", strings[3]];
    }
    if (strings[4] != nil) {
        [label appendFormat:@"%@, ", strings[4]];
    }
    id marks = [self safeValueForKey:@"_accessibilityUnplayedOrPlayingIconString"];
    if (marks != nil) {
        [label appendFormat:@"%@, ", marks];
    }
    return label;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(TelevisionCellConfigurationAccessibility, @"TelevisionCellConfiguration")

/* NSObject (AXNSObjectGroupCellConfiguration): a zero default for the global context's
 * -unplayedIndicatorStyleForQuery:entityIndex:, so the group label below never raises. */
@interface NSObject (AXNSObjectGroupCellConfiguration)
- (int)unplayedIndicatorStyleForQuery:(id)query entityIndex:(unsigned int)index;
@end

@implementation NSObject (AXNSObjectGroupCellConfiguration)

- (int)unplayedIndicatorStyleForQuery:(id)query entityIndex:(unsigned int)index {
    (void)query;
    (void)index;
    return 0;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(GroupCellConfigurationAccessibility)

@interface GroupCellConfigurationAccessibility (SafeCategory)
- (NSString *)_accessibilityUnplayedIconString;
@end

@implementation GroupCellConfigurationAccessibility (SafeCategory)

/* "<group>, <count>, [Contains unplayed items., ]" (slots 0 and 1). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    if (strings[0] != nil) {
        [label appendFormat:@"%@, ", strings[0]];
    }
    if (strings[1] != nil) {
        [label appendFormat:@"%@, ", strings[1]];
    }
    NSString *unplayed = [self _accessibilityUnplayedIconString];
    if (unplayed != nil) {
        [label appendFormat:@"%@, ", unplayed];
    }
    return label;
}

/* For a MusicLibrary MLQuery row: property 0xcb (bits 0x104 set) asks the global context for the
 * unplayed indicator style (1 partially played, 2 unplayed); otherwise a non-zero property 0xd3 means
 * unplayed. */
- (NSString *)_accessibilityUnplayedIconString {
    id query = [self safeValueForKey:@"_query"];
    id entityIndexNumber = [self safeValueForKey:@"_entityIndex"];
    unsigned int entityIndex = (unsigned int)[entityIndexNumber integerValue];
    if (entityIndexNumber == nil || ![query isKindOfClass:[MLQuery class]]) {
        return nil;
    }
    id globalContext = [self safeValueForKey:@"_globalContext"];
    NSString *key;
    if (([query unsignedValueForProperty:0xcb ofEntityAtIndex:entityIndex] & 0x104) != 0) {
        int style = [globalContext unplayedIndicatorStyleForQuery:query entityIndex:entityIndex];
        if (style == 1) {
            key = @"partiallyplayedContents.icon";
        } else if (style == 2) {
            key = @"unplayedContents.icon";
        } else {
            return nil;
        }
    } else if ([query unsignedValueForProperty:0xd3 ofEntityAtIndex:entityIndex] != 0) {
        key = @"unplayedContents.icon";
    } else {
        return nil;
    }
    return [NSString stringWithFormat:@"%@.", accessibilityLocalizedString(key)];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(GroupCellConfigurationAccessibility, @"GroupCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(PodcastCellConfigurationAccessibility)

@implementation PodcastCellConfigurationAccessibility (SafeCategory)

/* Slots 0-5, then the unplayed / playing marks. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    for (int i = 0; i != 6; i++) {
        if (strings[i] != nil) {
            [label appendFormat:@"%@, ", strings[i]];
        }
    }
    id marks = [self safeValueForKey:@"_accessibilityUnplayedOrPlayingIconString"];
    if (marks != nil) {
        [label appendFormat:@"%@, ", marks];
    }
    return label;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PodcastCellConfigurationAccessibility, @"PodcastCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(HyperlinkCellConfigurationAccessibility)

@implementation HyperlinkCellConfigurationAccessibility (SafeCategory)

/* Slot 0 (after -reloadStrings itself, not -_accessibilityReloadMediaStrings: 3GS). */
- (NSString *)accessibilityLabel {
    [self reloadStrings];
    return AXMMPStrings(self)[0];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(HyperlinkCellConfigurationAccessibility, @"HyperlinkCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(PlaylistCellConfigurationAccessibility)

@implementation PlaylistCellConfigurationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    return AXMMPStrings(self)[0];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PlaylistCellConfigurationAccessibility, @"PlaylistCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(AlbumCellConfigurationAccessibility)

@implementation AlbumCellConfigurationAccessibility (SafeCategory)

/* "<album>. <artist>." (slots 0 and 1, empty when missing). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSString *first = strings[0];
    if (first == nil) {
        first = @"";
    }
    NSString *second = strings[1];
    if (second == nil) {
        second = @"";
    }
    return [NSString stringWithFormat:@"%@. %@.", first, second];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(AlbumCellConfigurationAccessibility, @"AlbumCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(AudioBookCellConfigurationAccessibility)

@implementation AudioBookCellConfigurationAccessibility (SafeCategory)

/* Slots 0-4, then the unplayed / playing marks. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    for (int i = 0; i != 5; i++) {
        if (strings[i] != nil) {
            [label appendFormat:@"%@, ", strings[i]];
        }
    }
    id marks = [self safeValueForKey:@"_accessibilityUnplayedOrPlayingIconString"];
    if (marks != nil) {
        [label appendFormat:@"%@, ", marks];
    }
    return label;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(AudioBookCellConfigurationAccessibility, @"AudioBookCellConfiguration")

#pragma mark - PlaybackTitlesView

APPAX_DECLARE_SAFE_CATEGORY(PlaybackTitlesViewAccessibility)

@implementation PlaybackTitlesViewAccessibility (SafeCategory)

/* The now-playing title lines, each followed by "." and separated by a space. VOT2G: on a mutation
 * during the enumeration the 3GS (gcc) re-read _labels for objc_enumerationMutation; clang passes the
 * collection it is enumerating (the call raises either way). */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    for (id line in [self safeValueForKey:@"_labels"]) {
        NSString *text = [line accessibilityLabel];
        if (text != nil) {
            if ([label length] != 0) {
                [label appendString:@" "];
            }
            [label appendString:text];
            [label appendString:@"."];
        }
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PlaybackTitlesViewAccessibility, @"PlaybackTitlesView")

#pragma mark - More cell configurations

APPAX_DECLARE_SAFE_CATEGORY(MusicVideoCellConfigurationAccessibility)

@implementation MusicVideoCellConfigurationAccessibility (SafeCategory)

/* Slots 0-2, then the unplayed / playing marks. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    for (int i = 0; i != 3; i++) {
        if (strings[i] != nil) {
            [label appendFormat:@"%@, ", strings[i]];
        }
    }
    id marks = [self safeValueForKey:@"_accessibilityUnplayedOrPlayingIconString"];
    if (marks != nil) {
        [label appendFormat:@"%@, ", marks];
    }
    return label;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MusicVideoCellConfigurationAccessibility, @"MusicVideoCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(BackOfAlbumCellConfigurationAccessibility)

@implementation BackOfAlbumCellConfigurationAccessibility (SafeCategory)

/* "<a>. <b>. <c>" (slots 0-2, empty when missing). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSString *first = strings[0];
    if (first == nil) {
        first = @"";
    }
    NSString *second = strings[1];
    if (second == nil) {
        second = @"";
    }
    NSString *third = strings[2];
    if (third == nil) {
        third = @"";
    }
    return [NSString stringWithFormat:@"%@. %@. %@", first, second, third];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(BackOfAlbumCellConfigurationAccessibility, @"BackOfAlbumCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(MediaActionButtonsCellAccessibility)

@implementation MediaActionButtonsCellAccessibility (SafeCategory)

/* The row of buttons is a container; its buttons are the elements. */
- (BOOL)isAccessibilityElement {
    return NO;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MediaActionButtonsCellAccessibility, @"MediaActionButtonsCell")

/* TableViewControllerAccessibility has no methods on the 3GS; its empty (SafeCategory) category is
 * written by hand in MobileMusicPlayerAXEmptyCategories.c (clang drops an empty category). */
APPAX_DECLARE_SAFE_CATEGORY(TableViewControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(TableViewControllerAccessibility, @"TableViewController")

#pragma mark - Now-playing buttons

APPAX_DECLARE_SAFE_CATEGORY(NowPlayingNavigationButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(NowPlayingNavigationButtonAccessibility, @"NowPlayingNavigationButton")

@implementation NowPlayingNavigationButtonAccessibility (SafeCategory)

/* "Now playing". */
- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"button.nowplaying.text");
}

@end

APPAX_DECLARE_SAFE_CATEGORY(MusicCoverFlowPlayIndicatorAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(MusicCoverFlowPlayIndicatorAccessibility, @"MusicCoverFlowPlayIndicator")

@implementation MusicCoverFlowPlayIndicatorAccessibility (SafeCategory)

/* "Pause" while the indicator image's identification contains "Pause", else "Play". */
- (NSString *)accessibilityLabel {
    id identification = [[[self safeValueForKey:@"_indicatorImageView"] image] accessibilityIdentification];
    NSRange range = [identification rangeOfString:@"Pause"];
    return accessibilityLocalizedString(range.location == NSNotFound ? @"play.button" : @"pause.button");
}

@end

/* Installed on UIKit's UIPushButton: the iPod app's "moreInfo" button reads "Track list". */
APPAX_DECLARE_SAFE_CATEGORY(UIIPodPushButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIIPodPushButtonAccessibility, @"UIPushButton")

@implementation UIIPodPushButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"moreInfo"]) {
        return accessibilityLocalizedString(@"tracklist.button");
    }
    return [super accessibilityLabel];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(MovieCellConfigurationAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(MovieCellConfigurationAccessibility, @"MovieCellConfiguration")

@implementation MovieCellConfigurationAccessibility (SafeCategory)

/* Slots 0-4; slot 2 (the duration) is preceded by "Duration: , " (3GS quirk: the prefix goes through
 * the same "%@, " format). Then the unplayed / playing marks. */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSMutableString *label = [NSMutableString string];
    for (int i = 0; i != 5; i++) {
        NSString *string = strings[i];
        if (string != nil) {
            if (i == 2) {
                [label appendFormat:@"%@, ", accessibilityLocalizedString(@"duration")];
            }
            [label appendFormat:@"%@, ", string];
        }
    }
    id marks = [self safeValueForKey:@"_accessibilityUnplayedOrPlayingIconString"];
    if (marks != nil) {
        [label appendFormat:@"%@, ", marks];
    }
    return label;
}

@end

#pragma mark - Cover Flow

APPAX_DECLARE_SAFE_CATEGORY(MusicCoverFlowViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(MusicCoverFlowViewAccessibility, @"MusicCoverFlowView")

/* A transparent element laid over the middle of Cover Flow (the view's frame inset by 100 points on
 * each side), so VoiceOver has something to read: the selected album's properties. */
@interface AXCoverFlowRepresentation : UIView
- (BOOL)isAccessibilityElement;
- (NSString *)accessibilityHint;
- (NSString *)accessibilityLabel;
@end

@implementation MusicCoverFlowViewAccessibility (SafeCategory)

- (void)accessibilityScrollLeftPage {
    NSInteger selected = [[self safeValueForKey:@"indexOfSelectedCover"] integerValue];
    NSInteger count = [[self safeValueForKey:@"_coverCount"] integerValue];
    NSInteger next = selected + 1;
    if (next < count) {
        [self selectCoverAtIndex:next];
    } else {
        next = count - 1;
    }
    NSString *status = [NSString stringWithFormat:accessibilityLocalizedString(@"coverflow.page.summary"), next + 1, count];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, status);
}

- (void)accessibilityScrollRightPage {
    NSInteger selected = [[self safeValueForKey:@"indexOfSelectedCover"] integerValue];
    NSInteger count = [[self safeValueForKey:@"_coverCount"] integerValue];
    NSInteger previous = selected - 1;
    if (previous < 0) {
        previous = 0;
    } else {
        [self selectCoverAtIndex:previous];
    }
    NSString *status = [NSString stringWithFormat:accessibilityLocalizedString(@"coverflow.page.summary"), previous + 1,
                                                  count];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, status);
}

/* "Showing cover <n> of <count>". */
- (NSString *)_accessibilityScrollStatus {
    NSInteger selected = [[self safeValueForKey:@"indexOfSelectedCover"] integerValue];
    NSInteger count = [[self safeValueForKey:@"_coverCount"] integerValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"coverflow.page.summary"), selected + 1, count];
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

- (BOOL)_accessibilityObscuresScreen {
    return YES;
}

- (id)initWithFrame:(CGRect)frame delegate:(id)delegate {
    id view = [super initWithFrame:frame delegate:delegate];
    frame = CGRectInset(frame, 100.0f, 100.0f);
    AXCoverFlowRepresentation *representation = [[AXCoverFlowRepresentation alloc] initWithFrame:frame];
    [representation setBackgroundColor:[UIColor clearColor]];
    [representation setIsAccessibilityElement:YES];
    [view addSubview:representation];
    [representation release];
    return view;
}

@end

@implementation AXCoverFlowRepresentation

/* An element except while the Cover Flow controller's _state is 8. */
- (BOOL)isAccessibilityElement {
    return [[[[self superview] safeValueForKey:@"delegate"] safeValueForKey:@"_state"] intValue] != 8;
}

/* "Shows the tracks". */
- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"coverflow.hint");
}

/* The selected album's property strings, each followed by ", ". */
- (NSString *)accessibilityLabel {
    id properties = [[[[self superview] safeValueForKey:@"delegate"] safeValueForKey:@"_propertiesView"]
        safeValueForKey:@"_properties"];
    NSMutableString *label = [NSMutableString string];
    for (id property in properties) {
        [label appendFormat:@"%@, ", property];
    }
    return label;
}

@end

#pragma mark - Unplayed / playing marks

APPAX_DECLARE_SAFE_CATEGORY(DetailedCellConfigurationAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(DetailedCellConfigurationAccessibility, @"DetailedCellConfiguration")

@implementation DetailedCellConfigurationAccessibility (SafeCategory)

/* "Partially played" / "Unplayed" (unless hideUnplayedIndicator), then ", " and the playing mark;
 * nil when both are empty. */
- (NSString *)_accessibilityUnplayedOrPlayingIconString {
    NSMutableString *marks = [[NSMutableString allocWithZone:NULL] init];
    id hide = [self safeValueForKey:@"hideUnplayedIndicator"];
    if (hide != nil && ![hide boolValue]) {
        int style = [[self safeValueForKey:@"_accessibilityUnplayedIndicatorStyle"] intValue];
        NSString *key = nil;
        if (style == 1) {
            key = @"partiallyPlayed.icon";
        } else if (style == 2) {
            key = @"unplayed.icon";
        }
        if (key != nil) {
            [marks appendString:accessibilityLocalizedString(key)];
        }
    }
    id playing = [self safeValueForKey:@"_accessibilityPlayingIconString"];
    if (playing != nil) {
        if ([marks length] != 0) {
            [marks appendString:@", "];
        }
        [marks appendString:playing];
    }
    if ([marks length] == 0) {
        [marks release];
        return nil;
    }
    return [marks autorelease];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(MusicLibraryCellConfigurationAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(MusicLibraryCellConfigurationAccessibility, @"MusicLibraryCellConfiguration")

@implementation MusicLibraryCellConfigurationAccessibility (SafeCategory)

/* "Currently playing." while the row is the now-playing item. */
- (NSString *)_accessibilityPlayingIconString {
    id playing = [self safeValueForKey:@"isNowPlaying"];
    if (playing == nil || ![playing boolValue]) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@.", accessibilityLocalizedString(@"playing.icon")];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(DetailedSearchResultCellConfigurationAccessibility)

@implementation DetailedSearchResultCellConfigurationAccessibility (SafeCategory)

/* "<a>, <b>" (slots 0 and 1, empty when missing). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSString *first = strings[0];
    if (first == nil) {
        first = @"";
    }
    NSString *second = strings[1];
    if (second == nil) {
        second = @"";
    }
    return [NSString stringWithFormat:@"%@, %@", first, second];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(DetailedSearchResultCellConfigurationAccessibility, @"DetailedSearchResultCellConfiguration")

#pragma mark - Now playing

APPAX_DECLARE_SAFE_CATEGORY(NowPlayingPortraitInfoOverlayAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(NowPlayingPortraitInfoOverlayAccessibility, @"NowPlayingPortraitInfoOverlay")

@implementation NowPlayingPortraitInfoOverlayAccessibility (SafeCategory)

/* Loads MessageUI.framework (so its accessibility bundle can follow) before the podcast "mail link"
 * sheet comes up. */
- (void)controlsOverlay:(id)overlay didClickMailPodcastLinkButtonForItem:(id)item {
    NSString *path = [UISystemRootDirectory() stringByAppendingPathComponent:@"System/Library/Frameworks/MessageUI.framework"];
    NSBundle *messageUI = [NSBundle bundleWithPath:path];
    if (![messageUI isLoaded]) {
        [messageUI load];
    }
    [super controlsOverlay:overlay didClickMailPodcastLinkButtonForItem:item];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(NowPlayingPortraitViewControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(NowPlayingPortraitViewControllerAccessibility, @"NowPlayingPortraitViewController")

@implementation NowPlayingPortraitViewControllerAccessibility (SafeCategory)

- (void)animationDidStop:(id)animation finished:(BOOL)finished {
    [super animationDidStop:animation finished:finished];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

APPAX_DECLARE_SAFE_CATEGORY(NowPlayingAlbumFrontViewControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(NowPlayingAlbumFrontViewControllerAccessibility, @"NowPlayingAlbumFrontViewController")

@implementation NowPlayingAlbumFrontViewControllerAccessibility (SafeCategory)

/* The album artwork is a button whose hint says whether a tap shows or hides the extra controls. */
- (void)_removeOverlayView {
    [super _removeOverlayView];
    [[self safeValueForKey:@"_artworkView"] setAccessibilityHint:accessibilityLocalizedString(@"album.artwork.show.controls.hint")];
}

- (id)_overlayView {
    id overlay = [super _overlayView];
    [[self safeValueForKey:@"_artworkView"] setAccessibilityHint:accessibilityLocalizedString(@"album.artwork.hide.controls.hint")];
    return overlay;
}

- (void)loadView {
    [super loadView];
    id artwork = [self safeValueForKey:@"_artworkView"];
    [artwork setAccessibilityTraits:[artwork accessibilityTraits] | UIAccessibilityTraitButton];
    [artwork setAccessibilityHint:accessibilityLocalizedString(@"album.artwork.show.controls.hint")];
}

- (void)_handleSingleTap {
    [super _handleSingleTap];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

#pragma mark - Simple groups, Genius

APPAX_DECLARE_SAFE_CATEGORY(SimpleGroupCellConfigurationAccessibility)

@implementation SimpleGroupCellConfigurationAccessibility (SafeCategory)

/* "<a>. <b>." (slots 0 and 1, empty when missing). */
- (NSString *)accessibilityLabel {
    [self _accessibilityReloadMediaStrings];
    NSString *const *strings = AXMMPStrings(self);
    NSString *first = strings[0];
    if (first == nil) {
        first = @"";
    }
    NSString *second = strings[1];
    if (second == nil) {
        second = @"";
    }
    return [NSString stringWithFormat:@"%@. %@.", first, second];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(SimpleGroupCellConfigurationAccessibility, @"SimpleGroupCellConfiguration")

APPAX_DECLARE_SAFE_CATEGORY(GeniusGridViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(GeniusGridViewAccessibility, @"GeniusGridView")

@implementation GeniusGridViewAccessibility (SafeCategory)

/* The Genius grid's play image is a "Play" button. */
- (void)layoutSubviews {
    [super layoutSubviews];
    id play = [self safeValueForKey:@"_playImageView"];
    [play setIsAccessibilityElement:YES];
    [play setAccessibilityTraits:UIAccessibilityTraitButton];
    [play setAccessibilityLabel:accessibilityLocalizedString(@"play.button")];
}

@end
