#include "SBAXInternal.h"

/* Home screen paging dots, downloading and web-clip icons, Spotlight, App Store ratings, the lock
 * screen (clock, slider, dimming, relock), power-down, icon rearranging, the compass calibration
 * HUD, user-notification alerts, the activation screen, the passcode keypad, alert windows and
 * call state (3GS __text 0x9840-0xad68). */

SBAX_SAFE_CATEGORY_INTERFACE(SBIconListPageControlAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBDownloadingIconAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBSearchControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAppRatingsStarControlAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBBookmarkIconAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBTPLCDTextViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAwayViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAwayControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBPowerDownControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBIconControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBCompassRecalibrationControllerAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBCompassRecalibrationControllerWindowAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBUserNotificationAlertAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBActivationViewAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBDeviceLockKeypadAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBAlertWindowAccessibility)
SBAX_SAFE_CATEGORY_INTERFACE(SBTelephonyManagerAccessibility)

@interface NSObject (SBAXLockAndHomeMessages)
- (id)tableView:(id)tableView cellForRowAtIndexPath:(id)indexPath;
- (NSUInteger)section;
- (BOOL)_sectionIsApp:(int *)section appOffset:(int *)offset;
- (id)_groupForSection:(int)section;
- (void)_accessibilityUpdateStars:(int)stars;
- (void)setImage:(id)image;
- (void)sendActionsForControlEvents:(unsigned int)events;
- (BOOL)_AXIsTimeLabel;
- (void)showInfoButton;
- (void)lockBarUnlocked:(id)lockBar;
- (void)relockForButtonPress:(BOOL)buttonPress afterCall:(BOOL)afterCall;
- (void)frontLocked:(BOOL)locked animate:(BOOL)animate automatically:(BOOL)automatically;
- (void)undimScreen;
- (void)restartDimTimer:(float)interval;
- (void)activate;
- (void)deactivate;
- (void)scrollRight;
- (void)scrollLeft;
- (void)animateToNewState:(float)state domino:(BOOL)domino;
- (void)_accessibilityIconMovedToPosition;
- (void)setGrabbedIcon:(id)icon;
- (void)resetCurrentVisibleIconListImageVisibilityAndJitterState;
- (void)setFireDate:(NSDate *)date;
- (void)removeHUD;
- (void)showHUD;
- (void)_textFieldButtonPressed:(id)sender;
- (id)initWithFrame:(CGRect)frame mode:(int)mode;
- (void)setShowsDeleteIcon:(BOOL)shows;
- (NSString *)title;
- (BOOL)_accessibilityObscuresScreen;
- (void)disconnectIncomingCall;
- (void)disconnectCall;
- (void)updateSpringBoard;
@end

/* ---- Home screen page dots: "page 2 of 3" (the search page counts as page 0) ---- */

@implementation SBIconListPageControlAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBIconListPageControl");
}

@end

@implementation SBIconListPageControlAccessibility_super
@end

@implementation SBIconListPageControlAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    int page = [[self safeValueForKey:@"currentPage"] integerValue];
    if (page == 0) {
        return accessibilityLocalizedString(@"springboard.search.page");
    }
    int pages = [[self safeValueForKey:@"numberOfPages"] integerValue] - 1;
    return [NSString stringWithFormat:accessibilityLocalizedString(@"springboard.page.status"), page, pages < 0 ? 0 : pages];
}

@end

/* ---- An app being downloaded from iTunes: "<status>, <name>, 40 %" ---- */

@implementation SBDownloadingIconAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *title = [[self safeValueForKey:@"_download"] safeValueForKey:@"title"];
    NSString *name = [self safeValueForKey:@"displayName"];
    float progress = [[self safeValueForKey:@"_progress"] floatValue];
    if (progress != progress) {   /* NaN */
        progress = 0.0f;
    }
    NSMutableString *label = [NSMutableString string];
    if (title != nil && name != nil && ![title isEqualToString:name]) {
        [label appendFormat:@"%@, %@, %@", title, name, [NSString stringWithFormat:@"%.0f%%", (double)(progress * 100.0f)]];
        return label;
    }
    return title;
}

@end

@implementation SBDownloadingIconAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBDownloadingIcon");
}

@end

@implementation SBDownloadingIconAccessibility_super
@end

/* ---- Spotlight: result cells are identified by their app's name ---- */

@implementation SBSearchControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBSearchController");
}

@end

@implementation SBSearchControllerAccessibility_super
@end

@implementation SBSearchControllerAccessibility (SafeCategory)

- (id)tableView:(id)tableView cellForRowAtIndexPath:(id)indexPath {
    id cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    int section = (int)[indexPath section];
    int appOffset;
    if (![self _sectionIsApp:&section appOffset:&appOffset] &&
        [[[self safeValueForKey:@"_cursor"] safeValueForKey:@"title"] length] != 0) {
        id group = [self _groupForSection:section];
        id displayIdentifier;
        if ([[group safeValueForKey:@"domain"] integerValue] == 1) {
            displayIdentifier = @"com.apple.MobileAddressBook";
        } else {
            displayIdentifier = [group safeValueForKey:@"displayIdentifier"];
        }
        NSString *name = [[[NSClassFromString(@"SBIconModel") safeValueForKey:@"sharedInstance"]
            performSelector:@selector(iconForDisplayIdentifier:) withObject:displayIdentifier] safeValueForKey:@"displayName"];
        if ([name length] != 0) {
            [cell accessibilitySetIdentification:name];
        }
    }
    return cell;
}

@end

/* ---- App Store "rate this app" stars: an adjustable 1-5 control ---- */

@implementation SBAppRatingsStarControlAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitIncremental;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"starRating.label");
}

- (NSString *)accessibilityValue {
    int stars = [[self safeValueForKey:@"_currentIndex"] intValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(stars == 1 ? @"starRating.format.singular"
                                                                               : @"starRating.format.plural"), stars];
}

- (void)accessibilityDecrement {
    int stars = [[self safeValueForKey:@"_currentIndex"] intValue] - 1;
    if (stars < 1) {
        stars = 1;
    }
    [self _accessibilityUpdateStars:stars];
}

- (void)accessibilityIncrement {
    int stars = [[self safeValueForKey:@"_currentIndex"] intValue] + 1;
    if (stars > 4) {
        stars = 5;
    }
    [self _accessibilityUpdateStars:stars];
}

/* Draws the stars and stores the rating like a touch would, then fires value-changed (0x1000). */
- (void)_accessibilityUpdateStars:(int)stars {
    id starOn = [UIImage imageNamed:@"StarOn.png"];
    id starOff = [UIImage imageNamed:@"StarOff.png"];
    NSArray *starViews = [self safeValueForKey:@"_stars"];
    for (int i = 0; i != 5; i++) {
        [[starViews objectAtIndex:i] setImage:(i < stars ? starOn : starOff)];
    }
    @try {
        [self setValue:[NSNumber numberWithInt:stars] forKey:@"_currentIndex"];
    } @catch (NSException *exception) {
        NSLog(@"Missing _currentIndex");
    }
    [self sendActionsForControlEvents:0x1000];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation SBAppRatingsStarControlAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAppRatingsStarControl");
}

@end

@implementation SBAppRatingsStarControlAccessibility_super
@end

/* ---- Web clips: "Delete <name>" while jiggling ---- */

@implementation SBBookmarkIconAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBBookmarkIcon");
}

@end

@implementation SBBookmarkIconAccessibility_super
@end

@implementation SBBookmarkIconAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    id name = [self safeValueForKey:@"displayName"];
    if ([[self safeValueForKey:@"isShowingCloseBox"] boolValue]) {
        name = [NSMutableString stringWithFormat:accessibilityLocalizedString(@"delete.icon"), name];
    }
    return name;
}

@end

/* ---- TPLCDTextView: the lock screen's big clock reads as a time and updates frequently ---- */

@implementation SBTPLCDTextViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"TPLCDTextView");
}

@end

@implementation SBTPLCDTextViewAccessibility_super
@end

@implementation SBTPLCDTextViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([self _AXIsTimeLabel]) {
        traits |= UIAccessibilityTraitUpdatesFrequently;
    }
    return traits;
}

- (NSString *)accessibilityLabel {
    if (![self _AXIsTimeLabel]) {
        return [super accessibilityLabel];
    }
    AXAttributedString *label = [AXAttributedString axAttributedStringWithString:[self safeValueForKey:@"text"]];
    [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenClockTime];
    return label;
}

- (BOOL)_AXIsTimeLabel {
    id superview = [self safeValueForKey:@"superview"];
    BOOL isTime = [superview isKindOfClass:NSClassFromString(@"SBAwayDateView")];
    if (isTime) {
        isTime = ([superview safeValueForKey:@"_timeLabel"] == self) ? YES : NO;
    }
    return isTime;
}

@end

/* ---- The lock screen ---- */

@implementation SBAwayViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAwayView");
}

@end

@implementation SBAwayViewAccessibility_super
@end

@implementation SBAwayViewAccessibility (SafeCategory)

/* Unlocked by the slider: the home screen (or the app) is now showing. */
- (void)lockBarUnlocked:(id)lockBar {
    [super lockBarUnlocked:lockBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)showInfoButton {
    [super showInfoButton];
    [[self safeValueForKey:@"_infoButton"] setAccessibilityLabel:accessibilityLocalizedString(@"more.info.button")];
}

@end

@implementation SBAwayControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAwayController");
}

@end

@implementation SBAwayControllerAccessibility_super
@end

@implementation SBAwayControllerAccessibility (SafeCategory)

- (void)relockForButtonPress:(BOOL)buttonPress afterCall:(BOOL)afterCall {
    [super relockForButtonPress:buttonPress afterCall:afterCall];
    UIAccessibilityPostNotification(UIAccessibilityScreenLockedNotification, NULL);
}

/* With VoiceOver on, the lock screen dims three times later, and not at all during a call. */
- (void)restartDimTimer:(float)interval {
    if (_UIAccessibilityIsEnabled()) {
        if ([UIApp _accessibilityCurrentCallState] != 0) {
            return;
        }
        interval = interval * 3.0f;
    }
    [super restartDimTimer:interval];
}

- (void)frontLocked:(BOOL)locked animate:(BOOL)animate automatically:(BOOL)automatically {
    [super frontLocked:locked animate:animate automatically:automatically];
    UIAccessibilityPostNotification(UIAccessibilityScreenLockedNotification, NULL);
}

/* Waking the screen (Home or the lock button while dimmed) is a screen change. */
- (void)undimScreen {
    BOOL wasDimmed = [[self safeValueForKey:@"isDimmed"] boolValue];
    [super undimScreen];
    if (wasDimmed) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

@end

/* ---- "slide to power off" ---- */

@implementation SBPowerDownControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBPowerDownController");
}

@end

@implementation SBPowerDownControllerAccessibility_super
@end

@implementation SBPowerDownControllerAccessibility (SafeCategory)

- (void)deactivate {
    [super deactivate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)activate {
    [super activate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* ---- SBIconController: paging, rearranging icons ---- */

static NSTimer *MoveSpeakTimer = nil;
static id MovedIconLabel = nil;
static int MovedX = -1;
static int MovedY = -1;

@implementation SBIconControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBIconController");
}

@end

@implementation SBIconControllerAccessibility_super
@end

@implementation SBIconControllerAccessibility (SafeCategory)

/* Back on the home screen (no other app in front, not syncing): the screen changed. */
- (void)resetCurrentVisibleIconListImageVisibilityAndJitterState {
    [super resetCurrentVisibleIconListImageVisibilityAndJitterState];
    BOOL springBoardInFront = YES;
    for (id app in [UIApp safeValueForKey:@"_accessibilityRunningApplications"]) {
        if (([[app safeValueForKey:@"_displaySettings"] intValue] & 1) != 0 &&
            ![[app safeValueForKey:@"bundleIdentifier"] isEqualToString:@"com.apple.springboard"]) {
            springBoardInFront = NO;
        }
    }
    if (!springBoardInFront) {
        return;
    }
    if (![[[NSClassFromString(@"SBSyncController") safeValueForKey:@"sharedInstance"] safeValueForKey:@"isSyncing"] boolValue]) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

- (void)scrollRight {
    [super scrollRight];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification,
                                    [[self safeValueForKey:@"_scrollView"] safeValueForKey:@"_accessibilityScrollStatus"]);
}

- (void)scrollLeft {
    [super scrollLeft];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification,
                                    [[self safeValueForKey:@"_scrollView"] safeValueForKey:@"_accessibilityScrollStatus"]);
}

/* While an icon is dragged: the reorder sound, then "<app> moved to row r, column c" 0.65 s
 * after the last move. */
- (void)animateToNewState:(float)state domino:(BOOL)domino {
    [super animateToNewState:state domino:domino];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeReorderSound);
    if (MoveSpeakTimer == nil) {
        MoveSpeakTimer = [[NSTimer scheduledTimerWithTimeInterval:0.65 target:self
                                                         selector:@selector(_accessibilityIconMovedToPosition)
                                                         userInfo:nil repeats:NO] retain];
    } else {
        [MoveSpeakTimer setFireDate:[NSDate dateWithTimeIntervalSinceNow:0.65]];
    }
    id grabbed = [self safeValueForKey:@"grabbedIcon"];
    if (grabbed != nil) {
        MovedX = [[self safeValueForKey:@"_destinationX"] integerValue] + 1;
        MovedY = [[self safeValueForKey:@"_destinationY"] integerValue] + 1;
    }
    [MovedIconLabel release];
    MovedIconLabel = [[grabbed accessibilityLabel] retain];
}

- (void)_accessibilityIconMovedToPosition {
    if (MovedIconLabel != nil) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [NSString stringWithFormat:accessibilityLocalizedString(@"finished.moving.app"),
                                                                   MovedIconLabel, MovedY, MovedX]);
    }
    [MovedIconLabel release];
    MovedIconLabel = nil;
    [MoveSpeakTimer release];
    MoveSpeakTimer = nil;
}

- (void)setGrabbedIcon:(id)icon {
    [super setGrabbedIcon:icon];
    id grabbed;
    if ([[self safeValueForKey:@"isEditing"] boolValue] && (grabbed = [self safeValueForKey:@"grabbedIcon"]) != nil) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [NSString stringWithFormat:accessibilityLocalizedString(@"started.moving.app"),
                                                                   [grabbed accessibilityLabel]]);
    }
}

@end

/* ---- Compass calibration HUD ---- */

@implementation SBCompassRecalibrationControllerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBCompassRecalibrationController");
}

@end

@implementation SBCompassRecalibrationControllerAccessibility_super
@end

@implementation SBCompassRecalibrationControllerAccessibility (SafeCategory)

- (void)removeHUD {
    [super removeHUD];
    [[self safeValueForKey:@"_recalibrationWindow"] setEnabled:NO];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)showHUD {
    [super showHUD];
    id window = [self safeValueForKey:@"_recalibrationWindow"];
    if (window != nil) {
        [window setEnabled:YES];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

@end

@implementation SBCompassRecalibrationControllerWindowAccessibility (SafeCategory)

- (BOOL)_ignoresHitTest {
    return NO;
}

@end

@implementation SBCompassRecalibrationControllerWindowAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBCompassRecalibrationControllerWindow");
}

@end

@implementation SBCompassRecalibrationControllerWindowAccessibility_super
@end

/* ---- CFUserNotification alerts with a text field ---- */

@implementation SBUserNotificationAlertAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBUserNotificationAlert");
}

@end

@implementation SBUserNotificationAlertAccessibility_super
@end

@implementation SBUserNotificationAlertAccessibility (SafeCategory)

- (void)_textFieldButtonPressed:(id)sender {
    [super _textFieldButtonPressed:sender];
    UIAccessibilityPostNotification(UIAccessibilityAlertNotification, NULL);
}

@end

/* ---- The activation ("Connect to iTunes") screen ---- */

@implementation SBActivationViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)initWithFrame:(CGRect)frame mode:(int)mode {
    id view = [super initWithFrame:frame mode:mode];
    id background = [view safeValueForKey:@"_backgroundView"];
    NSString *label;
    if (![background isKindOfClass:NSClassFromString(@"SBAlertImageView")]) {
        [background setIsAccessibilityElement:YES];
        label = accessibilityLocalizedString(@"connect.itunes.image");
    } else {
        [background setIsAccessibilityElement:YES];
        label = [[background safeValueForKey:@"_labelView"] accessibilityLabel];
    }
    [background setAccessibilityLabel:label];
    return view;
}

@end

@implementation SBActivationViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBActivationView");
}

@end

@implementation SBActivationViewAccessibility_super
@end

/* ---- The passcode keypad (TPPhonePad; its keys come from TelephonyUIFramework.axbundle) ---- */

@implementation SBDeviceLockKeypadAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBDeviceLockKeypad");
}

@end

@implementation SBDeviceLockKeypadAccessibility_super
@end

@implementation SBDeviceLockKeypadAccessibility (SafeCategory)

/* The bottom-right key turns from "Emergency Call" into delete after the first digit (and back):
 * label it, drop the keypad's cached AX children, and tell vot the layout changed. */
- (void)setShowsDeleteIcon:(BOOL)shows {
    id deleteButton = [self safeValueForKey:@"_deleteButton"];
    if (!shows || [deleteButton title] != nil) {
        [super setShowsDeleteIcon:shows];
        [deleteButton setAccessibilityLabel:([deleteButton title] == nil ? accessibilityLocalizedString(@"delete.key") : nil)];
        UIAccessibilitySetObjectIvarForKey(NULL, self);
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    } else {
        [super setShowsDeleteIcon:shows];
    }
}

@end

/* ---- Alert windows hide what is behind them from VoiceOver ---- */

@implementation SBAlertWindowAccessibility (SafeCategory)

- (BOOL)_accessibilityObscuresScreen {
    return YES;
}

@end

@implementation SBAlertWindowAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAlertWindow");
}

@end

@implementation SBAlertWindowAccessibility_super
@end

/* ---- Call state: remember when a call ended (start/stop gesture guard), stop speech on a call ---- */

@implementation SBTelephonyManagerAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBTelephonyManager");
}

@end

@implementation SBTelephonyManagerAccessibility_super
@end

@implementation SBTelephonyManagerAccessibility (SafeCategory)

- (void)disconnectIncomingCall {
    [super disconnectIncomingCall];
    AXSBPhoneCallEnded();
}

- (void)disconnectCall {
    [super disconnectCall];
    AXSBPhoneCallEnded();
}

- (void)updateSpringBoard {
    BOOL wasInCall = [[[NSClassFromString(@"SBStatusBarController") safeValueForKey:@"sharedStatusBarController"]
                        safeValueForKey:@"isInCall"] boolValue];
    BOOL inCall = [[self safeValueForKey:@"inCall"] boolValue];
    if (wasInCall && !inCall) {
        AXSBPhoneCallEnded();
    } else if (inCall) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeStopSpeech);
    }
    [super updateSpringBoard];
}

@end
